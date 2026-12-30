import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gmw_mobile/core/constants/gmw_aois.dart';
import 'package:gmw_mobile/core/models/geo_bbox.dart';
import 'package:gmw_mobile/features/custom_area/models/custom_area.dart';
import 'package:gmw_mobile/features/custom_area/services/alerts_pmtiles_analyzer.dart';
import 'package:gmw_mobile/features/custom_area/services/custom_area_storage.dart';
import 'package:gmw_mobile/features/custom_area/services/zarr_extent_analyzer.dart';
import 'package:gmw_mobile/features/map/models/map_layer_state.dart';
import 'package:gmw_mobile/features/map/providers/map_state_provider.dart';

/// Optional storage instance injected in `main.dart`.
final customAreaStorageProvider = Provider<CustomAreaStorage?>((ref) => null);

/// Saved custom areas preloaded before `runApp()`.
final initialCustomAreasProvider = Provider<List<CustomArea>>(
  (ref) => const [],
);

/// Manages persisted user-defined custom areas.
class CustomAreasNotifier extends Notifier<List<CustomArea>> {
  @override
  List<CustomArea> build() =>
      List<CustomArea>.from(ref.read(initialCustomAreasProvider));

  CustomArea? byId(String id) {
    for (final a in state) {
      if (a.id == id) return a;
    }
    return null;
  }

  Future<void> saveArea(CustomArea area) async {
    final next = [area, ...state.where((existing) => existing.id != area.id)];
    state = next;
    await ref.read(customAreaStorageProvider)?.saveAll(next);
  }

  Future<void> deleteArea(String id) async {
    final next = state.where((a) => a.id != id).toList();
    state = next;
    await ref.read(customAreaStorageProvider)?.saveAll(next);
  }

  Future<void> renameArea(String id, String newName) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty) return;
    final next = [
      for (final a in state)
        if (a.id == id) a.copyWith(name: trimmed) else a,
    ];
    state = next;
    await ref.read(customAreaStorageProvider)?.saveAll(next);
  }
}

final customAreasProvider =
    NotifierProvider<CustomAreasNotifier, List<CustomArea>>(
      CustomAreasNotifier.new,
    );

/// Interactive drawing mode on the MapLibre canvas.
enum CustomAreaDrawMode { none, polygon, bbox }

/// Transient state while the user draws a polygon or bounding box on the map.
@immutable
class CustomAreaDrawState {
  const CustomAreaDrawState({
    this.mode = CustomAreaDrawMode.none,
    this.vertices = const [],
    this.bboxCorner1,
    this.bboxCorner2,
  });

  final CustomAreaDrawMode mode;
  final List<LonLat> vertices;
  final LonLat? bboxCorner1;
  final LonLat? bboxCorner2;

  bool get isDrawing => mode != CustomAreaDrawMode.none;

  GeoMultiPolygon? buildGeometry() {
    switch (mode) {
      case CustomAreaDrawMode.none:
        return null;
      case CustomAreaDrawMode.polygon:
        if (vertices.length < 3) return null;
        return GeoMultiPolygon(polygons: [GeoPolygonRings(exterior: vertices)]);
      case CustomAreaDrawMode.bbox:
        final c1 = bboxCorner1;
        final c2 = bboxCorner2;
        if (c1 == null || c2 == null) return null;
        final west = math.min(c1.lon, c2.lon);
        final east = math.max(c1.lon, c2.lon);
        final south = math.min(c1.lat, c2.lat);
        final north = math.max(c1.lat, c2.lat);
        if ((east - west).abs() < 1e-6 || (north - south).abs() < 1e-6) {
          return null;
        }
        return GeoMultiPolygon.fromBbox(
          GeoBbox(west: west, south: south, east: east, north: north),
        );
    }
  }

  double get liveAreaKm2 => buildGeometry()?.areaKm2 ?? 0.0;

  CustomAreaSourceType get sourceType => mode == CustomAreaDrawMode.bbox
      ? CustomAreaSourceType.drawnBbox
      : CustomAreaSourceType.drawnPolygon;
}

class CustomAreaDrawNotifier extends Notifier<CustomAreaDrawState> {
  @override
  CustomAreaDrawState build() => const CustomAreaDrawState();

  void startPolygon() {
    state = const CustomAreaDrawState(mode: CustomAreaDrawMode.polygon);
  }

  void startBbox() {
    state = const CustomAreaDrawState(mode: CustomAreaDrawMode.bbox);
  }

  void addPolygonVertex(LonLat pt) {
    if (state.mode != CustomAreaDrawMode.polygon) return;
    state = CustomAreaDrawState(
      mode: CustomAreaDrawMode.polygon,
      vertices: [...state.vertices, pt],
    );
  }

  void undoLastVertex() {
    if (state.mode == CustomAreaDrawMode.polygon && state.vertices.isNotEmpty) {
      state = CustomAreaDrawState(
        mode: CustomAreaDrawMode.polygon,
        vertices: state.vertices.sublist(0, state.vertices.length - 1),
      );
    } else if (state.mode == CustomAreaDrawMode.bbox) {
      state = const CustomAreaDrawState(mode: CustomAreaDrawMode.bbox);
    }
  }

  void setBboxCorner1(LonLat pt) {
    if (state.mode != CustomAreaDrawMode.bbox) return;
    state = CustomAreaDrawState(
      mode: CustomAreaDrawMode.bbox,
      bboxCorner1: pt,
      bboxCorner2: null,
    );
  }

  void setBboxCorner2(LonLat pt) {
    if (state.mode != CustomAreaDrawMode.bbox || state.bboxCorner1 == null) {
      return;
    }
    state = CustomAreaDrawState(
      mode: CustomAreaDrawMode.bbox,
      bboxCorner1: state.bboxCorner1,
      bboxCorner2: pt,
    );
  }

  void cancel() {
    state = const CustomAreaDrawState();
  }
}

final customAreaDrawProvider =
    NotifierProvider<CustomAreaDrawNotifier, CustomAreaDrawState>(
      CustomAreaDrawNotifier.new,
    );

/// Normalized pipeline stages for monotonic overall progress reporting.
enum AnalysisStage {
  preparing,
  extentIndex,
  extentChunks,
  alertsLookup,
  alertsTiles,
}

/// Maps multi-stage analysis progress onto a smooth, strictly monotonic
/// `0.0..0.99` overall fraction (`null` while indeterminate in [AnalysisStage.preparing]).
double? computeWeightedAnalysisProgress({
  required AnalysisStage stage,
  required int completed,
  required int total,
  double previous = 0.0,
}) {
  if (stage == AnalysisStage.preparing) return null;
  final fraction = total > 0 ? (completed / total).clamp(0.0, 1.0) : 0.0;
  final (double start, double end) = switch (stage) {
    AnalysisStage.preparing => (0.0, 0.0),
    AnalysisStage.extentIndex => (0.00, 0.15),
    AnalysisStage.extentChunks => (0.15, 0.80),
    AnalysisStage.alertsLookup => (0.80, 0.85),
    AnalysisStage.alertsTiles => (0.85, 0.99),
  };
  final raw = start + (end - start) * fraction;
  return math.max(previous, raw).clamp(0.0, 0.99);
}

/// Progress state for an active client-side Zarr v3 + Alerts analysis.
@immutable
class CustomAreaAnalysisState {
  const CustomAreaAnalysisState({
    this.isRunning = false,
    this.phase = '',
    this.completed = 0,
    this.total = 0,
    this.overallProgress,
    this.detailLabel,
    this.errorMessage,
  });

  final bool isRunning;
  final String phase;
  final int completed;
  final int total;

  /// Normalized monotonic progress in `0.0..1.0`, or `null` when indeterminate.
  final double? overallProgress;

  /// Optional secondary step detail (e.g. `'Chunk 5 of 12'`).
  final String? detailLabel;

  final String? errorMessage;

  double? get progress => overallProgress;
}

class CustomAreaAnalysisNotifier extends Notifier<CustomAreaAnalysisState> {
  CancellationToken? _cancelToken;

  @override
  CustomAreaAnalysisState build() {
    ref.onDispose(() => _cancelToken?.cancel());
    return const CustomAreaAnalysisState();
  }

  void cancel() {
    _cancelToken?.cancel();
    state = const CustomAreaAnalysisState();
  }

  void clearError() {
    if (state.errorMessage != null) {
      state = const CustomAreaAnalysisState();
    }
  }

  /// Displays immediate indeterminate feedback while reading/decoding an
  /// uploaded vector file before launching [analyze].
  void beginFileParsing(String fileName) {
    if (state.isRunning) return;
    state = CustomAreaAnalysisState(
      isRunning: true,
      phase: 'Parsing $fileName…',
      overallProgress: null,
      detailLabel: 'Reading geometry',
    );
  }

  /// Clears the transient parsing state before guardrail dialogs or on error.
  void clearParsingState() {
    if (_cancelToken == null && state.isRunning) {
      state = const CustomAreaAnalysisState();
    }
  }

  /// Analyzes [geometry] against S3 Zarr v3 extent + Alerts PMTiles, saves
  /// the resulting [CustomArea], activates it, and switches to the Stats tab.
  Future<CustomArea?> analyze({
    required GeoMultiPolygon geometry,
    required String name,
    required CustomAreaSourceType sourceType,
  }) async {
    if (state.isRunning && _cancelToken != null) return null;
    final token = CancellationToken();
    _cancelToken = token;
    var maxProgress = 0.0;

    state = const CustomAreaAnalysisState(
      isRunning: true,
      phase: 'Preparing area…',
      overallProgress: null,
    );

    final zarrAnalyzer = ZarrExtentAnalyzer();
    final alertsAnalyzer = AlertsPmTilesAnalyzer();

    try {
      final zarrResult = await zarrAnalyzer.analyze(
        geometry: geometry,
        cancelToken: token,
        onProgress: (completed, total, phase) {
          if (token.isCancelled) return;
          final isIndex = phase.startsWith('Reading');
          final stage = isIndex
              ? AnalysisStage.extentIndex
              : AnalysisStage.extentChunks;
          final nextProgress = computeWeightedAnalysisProgress(
            stage: stage,
            completed: completed,
            total: total,
            previous: maxProgress,
          );
          if (nextProgress != null) maxProgress = nextProgress;
          state = CustomAreaAnalysisState(
            isRunning: true,
            phase: isIndex
                ? 'Reading extent index…'
                : 'Analyzing mangrove extent…',
            completed: completed,
            total: total,
            overallProgress: nextProgress,
            detailLabel: total > 0
                ? (isIndex
                      ? 'Shard $completed of $total'
                      : 'Chunk $completed of $total')
                : null,
          );
        },
      );

      if (token.isCancelled) {
        state = const CustomAreaAnalysisState();
        return null;
      }

      List<CustomAreaAlertMonth> monthlyAlerts = const [];
      try {
        monthlyAlerts = await alertsAnalyzer.analyze(
          geometry: geometry,
          cancelToken: token,
          onProgress: (completed, total, phase) {
            if (token.isCancelled) return;
            final isLookup = phase.startsWith('Checking');
            final stage = isLookup
                ? AnalysisStage.alertsLookup
                : AnalysisStage.alertsTiles;
            final nextProgress = computeWeightedAnalysisProgress(
              stage: stage,
              completed: completed,
              total: total,
              previous: maxProgress,
            );
            if (nextProgress != null) maxProgress = nextProgress;
            state = CustomAreaAnalysisState(
              isRunning: true,
              phase: isLookup
                  ? 'Checking disturbance alerts…'
                  : 'Analyzing disturbance alerts…',
              completed: completed,
              total: total,
              overallProgress: nextProgress,
              detailLabel: total > 0
                  ? (isLookup
                        ? 'Scanning $total tiles'
                        : 'Tile $completed of $total')
                  : null,
            );
          },
        );
      } catch (e) {
        if (e is AnalysisCancelledException) rethrow;
        // Alerts failure shouldn't discard a successful Zarr extent analysis.
        debugPrint('Custom area alerts analysis skipped: $e');
      }

      if (token.isCancelled) {
        state = const CustomAreaAnalysisState();
        return null;
      }

      final nowIso = DateTime.now().toUtc().toIso8601String();
      final slug = name
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
          .replaceAll(RegExp(r'^_+|_+$'), '');
      final id =
          'custom_${slug.isEmpty ? 'area' : slug}_${DateTime.now().millisecondsSinceEpoch}';

      final area = CustomArea(
        id: id,
        name: name.trim().isEmpty ? sourceType.label : name.trim(),
        sourceType: sourceType,
        geometry: geometry,
        createdAtIso: nowIso,
        analysis: CustomAreaAnalysisData(
          annualExtentHa: zarrResult.annualExtentHa,
          gainMatrixHa: zarrResult.gainMatrixHa,
          lossMatrixHa: zarrResult.lossMatrixHa,
          monthlyAlerts: monthlyAlerts,
          analyzedAtIso: nowIso,
        ),
      );

      await ref.read(customAreasProvider.notifier).saveArea(area);
      ref.read(customAreaDrawProvider.notifier).cancel();
      ref.read(mapStateProvider.notifier).selectAoi(area.toAreaOfInterest());
      ref
          .read(mapStateProvider.notifier)
          .setActiveSheetTab(MapSheetTab.overview);

      state = const CustomAreaAnalysisState();
      return area;
    } on AnalysisCancelledException {
      state = const CustomAreaAnalysisState();
      return null;
    } catch (error) {
      state = CustomAreaAnalysisState(
        isRunning: false,
        errorMessage: 'Custom area analysis failed: $error',
      );
      return null;
    } finally {
      zarrAnalyzer.dispose();
      alertsAnalyzer.dispose();
      if (identical(_cancelToken, token)) {
        _cancelToken = null;
      }
    }
  }
}

final customAreaAnalysisProvider =
    NotifierProvider<CustomAreaAnalysisNotifier, CustomAreaAnalysisState>(
      CustomAreaAnalysisNotifier.new,
    );

/// Generates a default unique display name for a newly drawn custom area.
String nextCustomAreaName(
  List<CustomArea> existing,
  CustomAreaSourceType sourceType,
) {
  final prefix = sourceType == CustomAreaSourceType.drawnBbox
      ? 'Custom BBox'
      : 'Custom Polygon';
  final count = existing.where((a) => a.name.startsWith(prefix)).length + 1;
  return '$prefix $count';
}

/// Convenience helper returning the active [CustomArea] if one is selected.
CustomArea? findActiveCustomArea(
  List<CustomArea> areas,
  AreaOfInterest activeAoi,
) {
  if (!activeAoi.isCustom) return null;
  for (final a in areas) {
    if (a.id == activeAoi.id) return a;
  }
  return null;
}
