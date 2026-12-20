import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gmw_mobile/core/theme/gmw_theme.dart';
import 'package:gmw_mobile/core/theme/gmw_tokens.dart';
import 'package:gmw_mobile/features/map/providers/change_animation_provider.dart';
import 'package:material_ui/material_ui.dart';

/// Floating "Change since `<startYear>`" timeline playback bar docked over the
/// map canvas (bottom-center on desktop, above the collapsed sheet on mobile).
class ChangeAnimationBar extends ConsumerWidget {
  const ChangeAnimationBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final anim = ref.watch(changeAnimationProvider);
    final notifier = ref.read(changeAnimationProvider.notifier);

    final speedLabel = anim.speedMultiplier == 1.0 ? '1×' : '2×';
    final yearDivisions = math.max(1, anim.endYear - anim.startYear);

    return Container(
      key: const Key('change_animation_bar'),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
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
                message: anim.isPlaying ? 'Pause animation' : 'Play animation',
                child: Material(
                  color: scheme.primary,
                  borderRadius: BorderRadius.circular(GmwRadii.md),
                  child: InkWell(
                    key: const Key('btn_anim_play_pause'),
                    borderRadius: BorderRadius.circular(GmwRadii.md),
                    onTap: notifier.togglePlayPause,
                    child: SizedBox(
                      width: GmwSpacing.touchTarget,
                      height: GmwSpacing.touchTarget,
                      child: Icon(
                        anim.isPlaying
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
                        borderRadius: BorderRadius.circular(GmwRadii.sm),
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
                  onTap: notifier.cycleSpeed,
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
              IconButton(
                key: const Key('btn_anim_close'),
                tooltip: 'Close animation',
                constraints: const BoxConstraints(
                  minWidth: GmwSpacing.touchTarget,
                  minHeight: GmwSpacing.touchTarget,
                ),
                onPressed: notifier.stopAnimation,
                icon: Icon(Icons.close_rounded, color: scheme.onSurfaceVariant),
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
                  onChanged: (value) => notifier.seekYear(value.round()),
                ),
              ),
              Text(
                '${anim.endYear}',
                style: GmwTheme.monoMd(scheme.onSurfaceVariant)
                    .copyWith(fontSize: 11.5),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Wrap(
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
        Text(leftLabel, style: labelStyle),
        const SizedBox(width: 5),
        Container(
          width: 48,
          height: 8,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(GmwRadii.full),
            border: Border.all(
              color: scheme.outlineVariant.withValues(alpha: 0.45),
            ),
            gradient: LinearGradient(colors: colors),
          ),
        ),
        const SizedBox(width: 5),
        Text(rightLabel, style: labelStyle),
      ],
    );
  }
}
