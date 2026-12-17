import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:gmw_mobile/core/constants/gmw_aois.dart';
import 'package:gmw_mobile/features/map/models/map_layer_state.dart';
import 'package:gmw_mobile/features/offline_packs/services/pmtiles_v3.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Persisted map camera position and visible bounding box.
@immutable
class SavedMapCamera {
  const SavedMapCamera({
    required this.lon,
    required this.lat,
    required this.zoom,
    this.bearing = 0.0,
    this.pitch = 0.0,
    this.visibleBbox,
  });

  final double lon;
  final double lat;
  final double zoom;
  final double bearing;
  final double pitch;
  final GeoBbox? visibleBbox;

  Map<String, Object?> toJson() => {
    'lon': lon,
    'lat': lat,
    'zoom': zoom,
    'bearing': bearing,
    'pitch': pitch,
    'visibleBbox': visibleBbox?.toJson(),
  };

  factory SavedMapCamera.fromJson(Map<String, Object?> json) {
    final rawBbox = json['visibleBbox'] as Map<String, Object?>?;
    return SavedMapCamera(
      lon: (json['lon']! as num).toDouble(),
      lat: (json['lat']! as num).toDouble(),
      zoom: (json['zoom']! as num).toDouble(),
      bearing: (json['bearing'] as num?)?.toDouble() ?? 0.0,
      pitch: (json['pitch'] as num?)?.toDouble() ?? 0.0,
      visibleBbox: rawBbox != null ? GeoBbox.fromJson(rawBbox) : null,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is SavedMapCamera &&
            other.lon == lon &&
            other.lat == lat &&
            other.zoom == zoom &&
            other.bearing == bearing &&
            other.pitch == pitch &&
            other.visibleBbox?.west == visibleBbox?.west &&
            other.visibleBbox?.south == visibleBbox?.south &&
            other.visibleBbox?.east == visibleBbox?.east &&
            other.visibleBbox?.north == visibleBbox?.north);
  }

  @override
  int get hashCode => Object.hash(
    lon,
    lat,
    zoom,
    bearing,
    pitch,
    visibleBbox?.west,
    visibleBbox?.south,
    visibleBbox?.east,
    visibleBbox?.north,
  );
}

/// Persisted toggle, opacity, and period selection for a single GMW map layer.
@immutable
class PersistedLayerState {
  const PersistedLayerState({
    required this.enabled,
    required this.opacity,
    this.primaryPeriodValue,
    this.secondaryPeriodValue,
  });

  final bool enabled;
  final double opacity;
  final String? primaryPeriodValue;
  final String? secondaryPeriodValue;

  Map<String, Object?> toJson() => {
    'enabled': enabled,
    'opacity': opacity,
    'primaryPeriodValue': primaryPeriodValue,
    'secondaryPeriodValue': secondaryPeriodValue,
  };

  factory PersistedLayerState.fromJson(Map<String, Object?> json) {
    return PersistedLayerState(
      enabled: json['enabled'] as bool? ?? false,
      opacity: ((json['opacity'] as num?)?.toDouble() ?? 1.0).clamp(0.0, 1.0),
      primaryPeriodValue: json['primaryPeriodValue'] as String?,
      secondaryPeriodValue: json['secondaryPeriodValue'] as String?,
    );
  }
}

/// Complete persisted app session snapshot saved to `gmw_session_state.json`.
@immutable
class PersistedAppSession {
  const PersistedAppSession({
    required this.activeAoi,
    required this.basemap,
    required this.activeSheetTab,
    required this.layerOrder,
    required this.layers,
    this.camera,
    this.expandedOfflinePackIds = const {},
  });

  final AreaOfInterest activeAoi;
  final BasemapMode basemap;
  final MapSheetTab activeSheetTab;
  final List<GmwLayerId> layerOrder;
  final Map<GmwLayerId, PersistedLayerState> layers;
  final SavedMapCamera? camera;
  final Set<String> expandedOfflinePackIds;

  Map<String, Object?> toJson() => {
    'version': 1,
    'activeAoi': activeAoi.toJson(),
    'basemap': basemap.name,
    'activeSheetTab': activeSheetTab.name,
    'layerOrder': [for (final id in layerOrder) id.name],
    'layers': {
      for (final entry in layers.entries) entry.key.name: entry.value.toJson(),
    },
    'camera': camera?.toJson(),
    'expandedOfflinePackIds': expandedOfflinePackIds.toList(),
  };

  factory PersistedAppSession.fromJson(Map<String, Object?> json) {
    GmwLayerId? parseLayerId(String name) {
      for (final value in GmwLayerId.values) {
        if (value.name == name) return value;
      }
      return null;
    }

    BasemapMode parseBasemap(String? name) {
      for (final value in BasemapMode.values) {
        if (value.name == name) return value;
      }
      return BasemapMode.satellite;
    }

    MapSheetTab parseTab(String? name) {
      for (final value in MapSheetTab.values) {
        if (value.name == name) return value;
      }
      return MapSheetTab.layers;
    }

    final rawAoi = json['activeAoi'] as Map<String, Object?>?;
    final rawOrder = json['layerOrder'] as List<Object?>? ?? const [];
    final parsedOrder = <GmwLayerId>[];
    for (final item in rawOrder) {
      if (item is String) {
        final id = parseLayerId(item);
        if (id != null && !parsedOrder.contains(id)) {
          parsedOrder.add(id);
        }
      }
    }

    final rawLayers = json['layers'] as Map<String, Object?>? ?? const {};
    final parsedLayers = <GmwLayerId, PersistedLayerState>{};
    for (final entry in rawLayers.entries) {
      final id = parseLayerId(entry.key);
      if (id != null && entry.value is Map<String, Object?>) {
        parsedLayers[id] = PersistedLayerState.fromJson(
          entry.value! as Map<String, Object?>,
        );
      }
    }

    SavedMapCamera? parsedCamera;
    final rawCamera = json['camera'] as Map<String, Object?>?;
    if (rawCamera != null) {
      try {
        parsedCamera = SavedMapCamera.fromJson(rawCamera);
      } catch (_) {
        parsedCamera = null;
      }
    }

    final rawExpanded =
        json['expandedOfflinePackIds'] as List<Object?>? ?? const [];
    final expandedIds = <String>{
      for (final id in rawExpanded)
        if (id is String && id.isNotEmpty) id,
    };

    return PersistedAppSession(
      activeAoi: rawAoi != null
          ? AreaOfInterest.fromJson(rawAoi)
          : gmwDefaultBangladeshAoi,
      basemap: parseBasemap(json['basemap'] as String?),
      activeSheetTab: parseTab(json['activeSheetTab'] as String?),
      layerOrder: parsedOrder,
      layers: parsedLayers,
      camera: parsedCamera,
      expandedOfflinePackIds: expandedIds,
    );
  }
}

/// Atomic local JSON persistence for [PersistedAppSession].
class MapSessionStorage {
  MapSessionStorage({Future<Directory> Function()? documentsDirectoryProvider})
    : _documentsDirectoryProvider =
          documentsDirectoryProvider ?? getApplicationDocumentsDirectory;

  static const String fileName = 'gmw_session_state.json';

  final Future<Directory> Function() _documentsDirectoryProvider;

  Future<File> _sessionFile() async {
    final docsDir = await _documentsDirectoryProvider();
    return File(p.join(docsDir.path, fileName));
  }

  /// Loads the previously saved session, or returns `null` if absent/corrupt.
  Future<PersistedAppSession?> load() async {
    try {
      final file = await _sessionFile();
      if (!await file.exists()) return null;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, Object?>) return null;
      return PersistedAppSession.fromJson(decoded);
    } catch (_) {
      return null;
    }
  }

  /// Atomically persists [session] to disk.
  Future<void> save(PersistedAppSession session) async {
    try {
      final file = await _sessionFile();
      final parent = file.parent;
      if (!await parent.exists()) {
        await parent.create(recursive: true);
      }
      final payload = jsonEncode(session.toJson());
      final tmpFile = File('${file.path}.tmp');
      await tmpFile.writeAsString(payload, flush: true);
      try {
        await tmpFile.rename(file.path);
      } catch (_) {
        await file.writeAsString(payload, flush: true);
        if (await tmpFile.exists()) {
          await tmpFile.delete();
        }
      }
    } catch (_) {
      // Never crash the UI if storage is temporarily unavailable.
    }
  }

  /// Deletes the saved session file if present.
  Future<void> clear() async {
    try {
      final file = await _sessionFile();
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      // Ignore cleanup errors.
    }
  }
}
