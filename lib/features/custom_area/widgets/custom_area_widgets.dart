import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gmw_mobile/core/theme/gmw_tokens.dart';
import 'package:gmw_mobile/features/custom_area/models/custom_area.dart';
import 'package:gmw_mobile/features/custom_area/providers/custom_area_provider.dart';
import 'package:gmw_mobile/features/custom_area/services/custom_area_parser.dart';
import 'package:gmw_mobile/features/custom_area/services/zarr_extent_analyzer.dart';
import 'package:gmw_mobile/features/map/providers/change_animation_provider.dart';
import 'package:material_ui/material_ui.dart';

/// Opens a compact action sheet letting the user choose between drawing a
/// polygon, drawing a bounding box, or uploading a vector file.
Future<void> showCustomAreaActionSheet(
  BuildContext context,
  WidgetRef ref,
) async {
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) {
      final theme = Theme.of(sheetContext);
      final scheme = theme.colorScheme;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            GmwSpacing.sheetPadding,
            0,
            GmwSpacing.sheetPadding,
            GmwSpacing.sheetPadding,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Analyze Custom Area', style: theme.textTheme.titleMedium),
              const SizedBox(height: GmwSpacing.gutterXs),
              Text(
                'Analyze 1985–2025 mangrove extent, change & alerts on-device.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: GmwSpacing.gutterMd),
              ListTile(
                key: const Key('action_draw_polygon'),
                leading: Icon(Icons.polyline_outlined, color: scheme.primary),
                title: const Text('Draw Polygon'),
                subtitle: const Text('Tap the map to add vertices'),
                minVerticalPadding: 12,
                onTap: () => Navigator.of(sheetContext).pop('polygon'),
              ),
              ListTile(
                key: const Key('action_draw_bbox'),
                leading: Icon(Icons.crop_free_rounded, color: scheme.primary),
                title: const Text('Draw Bounding Box'),
                subtitle: const Text('Drag or tap two corners on the map'),
                minVerticalPadding: 12,
                onTap: () => Navigator.of(sheetContext).pop('bbox'),
              ),
              ListTile(
                key: const Key('action_upload_custom_file'),
                leading: Icon(
                  Icons.upload_file_outlined,
                  color: scheme.primary,
                ),
                title: const Text('Upload File'),
                subtitle: const Text(
                  'GeoJSON, KML, KMZ, GeoPackage (.gpkg), or zipped Shapefile',
                ),
                minVerticalPadding: 12,
                onTap: () => Navigator.of(sheetContext).pop('upload'),
              ),
            ],
          ),
        ),
      );
    },
  );

  if (choice == null || !context.mounted) return;
  switch (choice) {
    case 'polygon':
      ref.read(changeAnimationProvider.notifier).stopAnimation();
      ref.read(customAreaDrawProvider.notifier).startPolygon();
    case 'bbox':
      ref.read(changeAnimationProvider.notifier).stopAnimation();
      ref.read(customAreaDrawProvider.notifier).startBbox();
    case 'upload':
      await _pickAndAnalyzeFile(context, ref);
  }
}

Future<void> _pickAndAnalyzeFile(BuildContext context, WidgetRef ref) async {
  try {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['geojson', 'json', 'kml', 'kmz', 'gpkg', 'zip'],
    );
    if (files.isEmpty || !context.mounted) return;
    final picked = files.first;
    final analysisNotifier = ref.read(customAreaAnalysisProvider.notifier);
    analysisNotifier.beginFileParsing(picked.name);
    final ({
      GeoMultiPolygon geometry,
      String suggestedName,
      CustomAreaSourceType sourceType,
    })
    parsed;
    try {
      final bytes = await picked.readAsBytes();
      if (!context.mounted) return;
      if (bytes.isEmpty) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text('Could not read selected file bytes.'),
            ),
          );
        return;
      }

      parsed = await CustomAreaParser.parseBytes(
        bytes: bytes,
        fileName: picked.name,
      );
    } finally {
      analysisNotifier.clearParsingState();
    }
    if (!context.mounted) return;
    await confirmAndStartCustomAreaAnalysis(
      context: context,
      ref: ref,
      geometry: parsed.geometry,
      name: parsed.suggestedName,
      sourceType: parsed.sourceType,
    );
  } on CustomAreaFormatException catch (e) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(e.message)));
  } catch (e) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('Could not open file: $e')));
  }
}

/// Applies the `2,500 km²` soft warning and `10,000 km²` hard-cap guardrails
/// before launching [CustomAreaAnalysisNotifier.analyze].
Future<void> confirmAndStartCustomAreaAnalysis({
  required BuildContext context,
  required WidgetRef ref,
  required GeoMultiPolygon geometry,
  required String name,
  required CustomAreaSourceType sourceType,
}) async {
  final areaKm2 = geometry.areaKm2;
  if (areaKm2 > CustomAreaParser.maxAreaKm2) {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Area Too Large'),
        content: Text(
          'This area is ${areaKm2.toStringAsFixed(0)} km², which exceeds the '
          '${CustomAreaParser.maxAreaKm2.toStringAsFixed(0)} km² on-device analysis limit.\n\n'
          'Please draw or upload a smaller polygon or bounding box.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    return;
  }

  if (areaKm2 > CustomAreaParser.warnAreaKm2) {
    final estChunks = ZarrExtentAnalyzer.estimateMaxChunks(geometry);
    final proceed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Large Custom Area'),
        content: Text(
          'This area is ${areaKm2.toStringAsFixed(0)} km² '
          '(up to ~$estChunks extent tiles). On-device analysis may take longer '
          'and use more mobile data.\n\nProceed anyway?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Analyze'),
          ),
        ],
      ),
    );
    if (proceed != true || !context.mounted) return;
  }

  unawaited(
    ref
        .read(customAreaAnalysisProvider.notifier)
        .analyze(geometry: geometry, name: name, sourceType: sourceType),
  );
}

/// Floating control bar shown while the user draws a polygon or bounding box.
class CustomAreaDrawBar extends ConsumerWidget {
  const CustomAreaDrawBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final drawState = ref.watch(customAreaDrawProvider);
    final isAnalyzing = ref.watch(
      customAreaAnalysisProvider.select((s) => s.isRunning),
    );
    final areas = ref.watch(customAreasProvider);
    final geom = drawState.buildGeometry();
    final areaKm2 = drawState.liveAreaKm2;
    final isTooLarge = areaKm2 > CustomAreaParser.maxAreaKm2;
    final isLargeWarn = areaKm2 > CustomAreaParser.warnAreaKm2 && !isTooLarge;

    final instruction = drawState.mode == CustomAreaDrawMode.bbox
        ? (drawState.bboxCorner1 == null
              ? 'Drag or tap two corners to draw a bbox'
              : (drawState.bboxCorner2 == null
                    ? 'Tap opposite corner to finish bbox'
                    : 'BBox ready · tap Analyze'))
        : (drawState.vertices.length < 3
              ? 'Tap map to add vertices (${drawState.vertices.length}/3 min)'
              : '${drawState.vertices.length} vertices · tap Analyze');

    final areaColor = isTooLarge
        ? scheme.error
        : isLargeWarn
        ? const Color(0xFFB45309)
        : scheme.primary;

    return Container(
      key: const Key('custom_area_draw_bar'),
      padding: const EdgeInsets.all(GmwSpacing.gutterMd),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(GmwRadii.lg),
        border: Border.all(color: scheme.outlineVariant),
        boxShadow: const [GmwShadows.floatingControl],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                drawState.mode == CustomAreaDrawMode.bbox
                    ? Icons.crop_free_rounded
                    : Icons.polyline_outlined,
                size: 18,
                color: scheme.primary,
              ),
              const SizedBox(width: GmwSpacing.gutterSm),
              Expanded(
                child: Text(
                  instruction,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge,
                ),
              ),
              if (geom != null) ...[
                const SizedBox(width: GmwSpacing.gutterSm),
                Text(
                  '${areaKm2.toStringAsFixed(areaKm2 >= 100 ? 0 : 1)} km²',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: areaColor,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: GmwSpacing.gutterSm),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: GmwSpacing.gutterXs,
            runSpacing: GmwSpacing.gutterXs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (drawState.mode == CustomAreaDrawMode.polygon)
                TextButton.icon(
                  key: const Key('btn_draw_undo'),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, GmwSpacing.touchTarget),
                    padding: const EdgeInsets.symmetric(
                      horizontal: GmwSpacing.gutterSm,
                    ),
                  ),
                  onPressed: drawState.vertices.isEmpty
                      ? null
                      : () => ref
                            .read(customAreaDrawProvider.notifier)
                            .undoLastVertex(),
                  icon: const Icon(Icons.undo, size: 18),
                  label: const Text('Undo'),
                ),
              TextButton(
                key: const Key('btn_draw_cancel'),
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, GmwSpacing.touchTarget),
                  padding: const EdgeInsets.symmetric(
                    horizontal: GmwSpacing.gutterSm,
                  ),
                ),
                onPressed: () =>
                    ref.read(customAreaDrawProvider.notifier).cancel(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                key: const Key('btn_draw_analyze'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, GmwSpacing.touchTarget),
                  padding: const EdgeInsets.symmetric(
                    horizontal: GmwSpacing.gutterMd,
                  ),
                ),
                onPressed: geom == null || isAnalyzing
                    ? null
                    : () => unawaited(
                        confirmAndStartCustomAreaAnalysis(
                          context: context,
                          ref: ref,
                          geometry: geom,
                          name: nextCustomAreaName(areas, drawState.sourceType),
                          sourceType: drawState.sourceType,
                        ),
                      ),
                child: const Text('Analyze'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Non-blocking floating progress banner shown during Zarr v3 + Alerts analysis.
class CustomAreaProgressBanner extends ConsumerWidget {
  const CustomAreaProgressBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final state = ref.watch(customAreaAnalysisProvider);
    final pct = state.overallProgress != null
        ? (state.overallProgress! * 100).round().clamp(0, 100)
        : null;
    final detailText =
        state.detailLabel != null && state.detailLabel!.isNotEmpty
        ? '${state.detailLabel} · Cancel anytime'
        : 'Cancel anytime';

    return Container(
      key: const Key('custom_area_progress_banner'),
      padding: const EdgeInsets.fromLTRB(
        GmwSpacing.gutterMd,
        GmwSpacing.gutterSm,
        GmwSpacing.gutterXs,
        GmwSpacing.gutterSm,
      ),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(GmwRadii.lg),
        border: Border.all(color: scheme.outlineVariant),
        boxShadow: const [GmwShadows.floatingControl],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2.2,
              color: scheme.primary,
            ),
          ),
          const SizedBox(width: GmwSpacing.gutterMd),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        state.phase.isEmpty
                            ? 'Analyzing custom area…'
                            : state.phase,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: scheme.onSurface,
                        ),
                      ),
                    ),
                    if (pct != null) ...[
                      const SizedBox(width: GmwSpacing.gutterXs),
                      Text(
                        '$pct%',
                        key: const Key('custom_area_progress_pct'),
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: scheme.primary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: GmwSpacing.gutterXs),
                ClipRRect(
                  borderRadius: BorderRadius.circular(GmwRadii.full),
                  child: LinearProgressIndicator(
                    value: state.overallProgress,
                    minHeight: 6,
                    color: scheme.primary,
                    backgroundColor: scheme.surfaceContainerHighest,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  detailText,
                  key: const Key('custom_area_progress_detail'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: GmwSpacing.gutterXs),
          IconButton(
            key: const Key('btn_cancel_custom_analysis'),
            tooltip: 'Cancel analysis',
            constraints: const BoxConstraints(
              minWidth: GmwSpacing.touchTarget,
              minHeight: GmwSpacing.touchTarget,
            ),
            onPressed: () =>
                ref.read(customAreaAnalysisProvider.notifier).cancel(),
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
    );
  }
}
