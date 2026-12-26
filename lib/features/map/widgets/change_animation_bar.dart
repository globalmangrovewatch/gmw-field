import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gmw_mobile/core/theme/gmw_theme.dart';
import 'package:gmw_mobile/core/theme/gmw_tokens.dart';
import 'package:gmw_mobile/features/map/providers/change_animation_provider.dart';
import 'package:gmw_mobile/features/map/services/change_animation_exporter.dart';
import 'package:material_ui/material_ui.dart';

/// Floating "Change since `<startYear>`" timeline playback bar docked over the
/// map canvas (bottom-center on desktop, above the collapsed sheet on mobile).
class ChangeAnimationBar extends ConsumerStatefulWidget {
  const ChangeAnimationBar({super.key});

  @override
  ConsumerState<ChangeAnimationBar> createState() => _ChangeAnimationBarState();
}

class _ChangeAnimationBarState extends ConsumerState<ChangeAnimationBar> {
  final GlobalKey _barBoundaryKey = GlobalKey();
  final GlobalKey _exportBtnKey = GlobalKey();

  Rect? _exportButtonRect() {
    final renderObject = _exportBtnKey.currentContext?.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) return null;
    final origin = renderObject.localToGlobal(Offset.zero);
    return origin & renderObject.size;
  }

  String _formatBytes(int bytes) {
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    final kb = math.max(1, (bytes / 1024).round());
    return '$kb KB';
  }

  Future<void> _handleExportGif() async {
    final result = await ref
        .read(changeAnimationExportProvider.notifier)
        .exportGif(
          barBoundaryKey: _barBoundaryKey,
          sharePositionOrigin: _exportButtonRect(),
        );
    if (!mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    if (result.succeeded) {
      final sizeLabel = result.byteLength != null
          ? ' (${_formatBytes(result.byteLength!)})'
          : '';
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Exported ${result.fileName ?? 'animation.gif'}$sizeLabel',
          ),
        ),
      );
    } else if (result.cancelled) {
      messenger.showSnackBar(
        const SnackBar(content: Text('GIF export cancelled')),
      );
    } else {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'GIF export failed: ${result.errorMessage ?? 'Unknown error'}',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final anim = ref.watch(changeAnimationProvider);
    final notifier = ref.read(changeAnimationProvider.notifier);
    final exportState = ref.watch(changeAnimationExportProvider);
    final isExporting = exportState.isExporting;

    final speedLabel = anim.speedMultiplier == 1.0 ? '1×' : '2×';
    final yearDivisions = math.max(1, anim.endYear - anim.startYear);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isExporting) ...[
          Align(
            alignment: Alignment.centerRight,
            child: _ExportProgressPill(
              exportState: exportState,
              onCancel: () => ref
                  .read(changeAnimationExportProvider.notifier)
                  .cancelExport(),
            ),
          ),
          const SizedBox(height: GmwSpacing.gutterXs),
        ],
        RepaintBoundary(
          key: _barBoundaryKey,
          child: IgnorePointer(
            ignoring: isExporting,
            child: Container(
              key: const Key('change_animation_bar'),
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(GmwRadii.xl),
                border: Border.all(color: scheme.outlineVariant),
                boxShadow: const [GmwShadows.floatingControl],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Tooltip(
                        message: anim.isPlaying
                            ? 'Pause animation'
                            : 'Play animation',
                        child: Material(
                          color: scheme.primary,
                          borderRadius: BorderRadius.circular(GmwRadii.md),
                          child: InkWell(
                            key: const Key('btn_anim_play_pause'),
                            borderRadius: BorderRadius.circular(GmwRadii.md),
                            onTap: isExporting
                                ? null
                                : notifier.togglePlayPause,
                            child: SizedBox(
                              width: GmwSpacing.touchTarget,
                              height: GmwSpacing.touchTarget,
                              child: Icon(
                                (anim.isPlaying || isExporting)
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                color: scheme.onPrimary,
                                size: 26,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: GmwSpacing.gutterSm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Change since ${anim.startYear}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Container(
                              key: const Key('anim_current_year_badge'),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.secondaryContainer,
                                borderRadius: BorderRadius.circular(
                                  GmwRadii.sm,
                                ),
                              ),
                              child: Text(
                                '${anim.currentYear}',
                                style: GmwTheme.monoMd(
                                  scheme.onSecondaryContainer,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: GmwSpacing.gutterXs),
                      Tooltip(
                        message: 'Toggle playback speed ($speedLabel)',
                        child: InkWell(
                          key: const Key('btn_anim_speed'),
                          borderRadius: BorderRadius.circular(GmwRadii.md),
                          onTap: isExporting ? null : notifier.cycleSpeed,
                          child: Container(
                            constraints: const BoxConstraints(
                              minWidth: GmwSpacing.touchTarget,
                              minHeight: GmwSpacing.touchTarget,
                            ),
                            alignment: Alignment.center,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainerLow,
                              borderRadius: BorderRadius.circular(GmwRadii.md),
                              border: Border.all(color: scheme.outlineVariant),
                            ),
                            child: Text(
                              speedLabel,
                              style: GmwTheme.monoMd(
                                scheme.onSurface,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: GmwSpacing.gutterXs),
                      Opacity(
                        opacity: isExporting ? 0.0 : 1.0,
                        child: IconButton(
                          key: const Key('btn_anim_close'),
                          tooltip: 'Close animation',
                          constraints: const BoxConstraints(
                            minWidth: GmwSpacing.touchTarget,
                            minHeight: GmwSpacing.touchTarget,
                          ),
                          onPressed: isExporting
                              ? null
                              : notifier.stopAnimation,
                          icon: Icon(
                            Icons.close_rounded,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: GmwSpacing.gutterXs),
                  Row(
                    children: [
                      Text(
                        '${anim.startYear}',
                        style: GmwTheme.monoMd(scheme.onSurfaceVariant)
                            .copyWith(fontSize: 11.5),
                      ),
                      Expanded(
                        child: Slider(
                          key: const Key('anim_year_slider'),
                          value: anim.currentYear
                              .clamp(anim.startYear, anim.endYear)
                              .toDouble(),
                          min: anim.startYear.toDouble(),
                          max: anim.endYear.toDouble(),
                          divisions: yearDivisions,
                          label: '${anim.currentYear}',
                          // IgnorePointer above prevents interaction during
                          // export while keeping active teal slider styling.
                          onChanged: (value) =>
                              notifier.seekYear(value.round()),
                        ),
                      ),
                      Text(
                        '${anim.endYear}',
                        key: const Key('anim_end_year_label'),
                        style: GmwTheme.monoMd(scheme.onSurfaceVariant)
                            .copyWith(fontSize: 11.5),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Wrap(
                          spacing: 12,
                          runSpacing: 6,
                          children: [
                            _LegendRamp(
                              colors: const [
                                Color(0xFF006A65),
                                Color(0xFF00C5BD),
                                Color(0xFF99F6EE),
                              ],
                              leftLabel: 'Since ${anim.startYear}',
                              rightLabel: 'Recent gain',
                            ),
                            const _LegendRamp(
                              colors: [
                                Color(0xFFDC2626),
                                Color(0xFFF59E0B),
                                Color(0xFFFEF08A),
                              ],
                              leftLabel: 'Recent loss',
                              rightLabel: 'Older loss',
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: GmwSpacing.gutterXs),
                      Opacity(
                        opacity: isExporting ? 0.0 : 1.0,
                        child: IconButton(
                          key: const Key('btn_anim_export_gif'),
                          tooltip: 'Export animation as GIF',
                          constraints: const BoxConstraints(
                            minWidth: GmwSpacing.touchTarget,
                            minHeight: GmwSpacing.touchTarget,
                          ),
                          onPressed: isExporting
                              ? null
                              : () => unawaited(_handleExportGif()),
                          icon: Container(
                            key: _exportBtnKey,
                            child: Icon(
                              Icons.download_rounded,
                              color: scheme.primary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ExportProgressPill extends StatelessWidget {
  const _ExportProgressPill({
    required this.exportState,
    required this.onCancel,
  });

  final ChangeAnimationExportState exportState;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final label = switch (exportState.phase) {
      ChangeAnimationExportPhase.capturing =>
        'Capturing ${exportState.currentStep}/${exportState.totalSteps}…',
      ChangeAnimationExportPhase.encoding =>
        exportState.currentStep > 0
            ? 'Encoding ${exportState.currentStep}/${exportState.totalSteps}…'
            : 'Encoding GIF…',
      ChangeAnimationExportPhase.saving => 'Saving GIF…',
      ChangeAnimationExportPhase.idle => '',
    };

    return Container(
      key: const Key('anim_export_progress_pill'),
      padding: const EdgeInsets.only(left: 12, right: 2),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(GmwRadii.full),
        border: Border.all(color: scheme.outlineVariant),
        boxShadow: const [GmwShadows.floatingControl],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: scheme.primary,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: scheme.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
          IconButton(
            key: const Key('btn_anim_export_cancel'),
            tooltip: 'Cancel GIF export',
            constraints: const BoxConstraints(
              minWidth: GmwSpacing.touchTarget,
              minHeight: GmwSpacing.touchTarget,
            ),
            onPressed: onCancel,
            icon: Icon(
              Icons.close_rounded,
              size: 18,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _LegendRamp extends StatelessWidget {
  const _LegendRamp({
    required this.colors,
    required this.leftLabel,
    required this.rightLabel,
  });

  final List<Color> colors;
  final String leftLabel;
  final String rightLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final labelStyle = theme.textTheme.labelSmall?.copyWith(
      color: scheme.onSurfaceVariant,
      fontSize: 10.5,
    );

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            leftLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: labelStyle,
          ),
        ),
        const SizedBox(width: 4),
        Container(
          width: 32,
          height: 8,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(GmwRadii.full),
            border: Border.all(
              color: scheme.outlineVariant.withValues(alpha: 0.45),
            ),
            gradient: LinearGradient(colors: colors),
          ),
        ),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            rightLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: labelStyle,
          ),
        ),
      ],
    );
  }
}
