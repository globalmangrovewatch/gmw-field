import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gmw_mobile/core/theme/gmw_theme.dart';
import 'package:gmw_mobile/core/theme/gmw_tokens.dart';
import 'package:gmw_mobile/features/map/models/map_layer_state.dart';
import 'package:gmw_mobile/features/map/providers/map_state_provider.dart';
import 'package:gmw_mobile/features/map/utils/month_period.dart';
import 'package:material_ui/material_ui.dart';

/// Layers panel inside the draggable bottom sheet matching `.stitch/layers_bottom_sheet/code.html`.
class LayersPanel extends ConsumerWidget {
  const LayersPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final mapState = ref.watch(mapStateProvider);
    final notifier = ref.read(mapStateProvider.notifier);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Map Layers', style: theme.textTheme.headlineLarge),
        const SizedBox(height: GmwSpacing.gutterXs),
        Text(
          'Toggle datasets and adjust overlay opacity',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: GmwSpacing.gutterLg),
        Text(
          'Basemap',
          style: theme.textTheme.labelLarge?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: GmwSpacing.gutterSm),
        Row(
          children: [
            Expanded(
              child: _BasemapCard(
                key: const Key('basemap_satellite'),
                label: 'Satellite',
                icon: Icons.satellite_alt,
                selected: mapState.basemap == BasemapMode.satellite,
                onTap: () => notifier.setBasemap(BasemapMode.satellite),
              ),
            ),
            const SizedBox(width: GmwSpacing.gutterSm),
            Expanded(
              child: _BasemapCard(
                key: const Key('basemap_light'),
                label: 'Light',
                icon: Icons.light_mode_outlined,
                selected: mapState.basemap == BasemapMode.light,
                onTap: () => notifier.setBasemap(BasemapMode.light),
              ),
            ),
            const SizedBox(width: GmwSpacing.gutterSm),
            Expanded(
              child: _BasemapCard(
                key: const Key('basemap_dark'),
                label: 'Dark',
                icon: Icons.dark_mode_outlined,
                selected: mapState.basemap == BasemapMode.dark,
                onTap: () => notifier.setBasemap(BasemapMode.dark),
              ),
            ),
          ],
        ),
        const SizedBox(height: GmwSpacing.gutterLg),
        ReorderableListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          itemCount: mapState.layerOrder.length,
          onReorderStart: (_) => unawaited(HapticFeedback.mediumImpact()),
          onReorderItem: notifier.reorderLayer,
          proxyDecorator: (child, index, animation) {
            return AnimatedBuilder(
              animation: animation,
              builder: (context, child) {
                return Material(
                  elevation: 6,
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(GmwRadii.lg),
                  child: child,
                );
              },
              child: child,
            );
          },
          itemBuilder: (context, index) {
            final layerId = mapState.layerOrder[index];
            return Padding(
              key: ValueKey(layerId),
              padding: EdgeInsets.only(
                bottom: index < mapState.layerOrder.length - 1
                    ? GmwSpacing.gutterMd
                    : 0,
              ),
              child: _LayerCard(config: mapState.layer(layerId), index: index),
            );
          },
        ),
      ],
    );
  }
}

class _BasemapCard extends StatelessWidget {
  const _BasemapCard({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(GmwRadii.md),
        child: AnimatedContainer(
          duration: GmwMotion.stateChangeDuration,
          curve: GmwMotion.stateChangeCurve,
          constraints: const BoxConstraints(minHeight: GmwSpacing.touchTarget),
          padding: const EdgeInsets.symmetric(
            horizontal: GmwSpacing.gutterSm,
            vertical: GmwSpacing.gutterMd,
          ),
          decoration: BoxDecoration(
            color: selected
                ? scheme.secondaryContainer
                : scheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(GmwRadii.md),
            border: Border.all(
              color: selected ? scheme.primary : scheme.outlineVariant,
              width: selected ? 2 : 1,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 18,
                color: selected
                    ? scheme.onSecondaryContainer
                    : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: GmwSpacing.gutterXs),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: selected
                        ? scheme.onSecondaryContainer
                        : scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LayerCard extends ConsumerWidget {
  const _LayerCard({required this.config, required this.index});

  final MapLayerConfig config;
  final int index;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final notifier = ref.read(mapStateProvider.notifier);

    return Container(
      padding: const EdgeInsets.all(GmwSpacing.gutterMd),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(GmwRadii.lg),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ReorderableDragStartListener(
                key: Key('layer_drag_handle_${config.id.name}'),
                index: index,
                child: Semantics(
                  label: 'Hold and drag to reorder ${config.title}',
                  child: Tooltip(
                    message: 'Drag to reorder ${config.title}',
                    child: SizedBox(
                      width: GmwSpacing.touchTarget,
                      height: GmwSpacing.touchTarget,
                      child: Center(
                        child: Icon(
                          Icons.drag_indicator,
                          size: 24,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: GmwSpacing.gutterXs),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(config.title, style: theme.textTheme.titleMedium),
                    Text(
                      config.subtitle,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Switch(
                key: Key('layer_toggle_${config.id.name}'),
                value: config.enabled,
                onChanged: (_) => notifier.toggleLayer(config.id),
              ),
            ],
          ),
          const SizedBox(height: GmwSpacing.gutterXs),
          Row(
            children: [
              Text(
                'Opacity',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              Expanded(
                child: Opacity(
                  opacity: config.enabled ? 1.0 : 0.55,
                  child: Slider(
                    key: Key('layer_opacity_${config.id.name}'),
                    value: config.opacity,
                    divisions: 20,
                    onChanged: (value) =>
                        notifier.setLayerOpacity(config.id, value),
                  ),
                ),
              ),
              SizedBox(
                width: 44,
                child: Text(
                  '${config.opacityPercent}%',
                  textAlign: TextAlign.right,
                  style: GmwTheme.monoMd(
                    config.enabled ? scheme.primary : scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          if (config.hasPeriodSelectors) ...[
            Divider(height: 1, color: scheme.outlineVariant),
            const SizedBox(height: GmwSpacing.gutterSm),
            if (config.secondaryPeriodTitle == null)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    config.primaryPeriodTitle!,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  _PeriodDropdown(
                    key: Key('layer_primary_period_${config.id.name}'),
                    value: config.primaryPeriodValue!,
                    items: config.availablePrimaryPeriods,
                    onChanged: (v) =>
                        notifier.setLayerPrimaryPeriod(config.id, v),
                  ),
                ],
              )
            else
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          config.primaryPeriodTitle!,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: GmwSpacing.gutterXs),
                        _PeriodDropdown(
                          key: Key('layer_primary_period_${config.id.name}'),
                          value: config.primaryPeriodValue!,
                          items: config.availablePrimaryPeriods,
                          isExpanded: true,
                          onChanged: (v) =>
                              notifier.setLayerPrimaryPeriod(config.id, v),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: GmwSpacing.gutterSm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          config.secondaryPeriodTitle!,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: GmwSpacing.gutterXs),
                        Builder(
                          builder: (_) {
                            final filteredSecondary = _filterSecondaryPeriods(
                              config,
                            );
                            final currentValue =
                                filteredSecondary.contains(
                                  config.secondaryPeriodValue,
                                )
                                ? config.secondaryPeriodValue!
                                : filteredSecondary.first;
                            return _PeriodDropdown(
                              key: Key(
                                'layer_secondary_period_${config.id.name}',
                              ),
                              value: currentValue,
                              items: filteredSecondary,
                              isExpanded: true,
                              onChanged: (v) => notifier
                                  .setLayerSecondaryPeriod(config.id, v),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
          ],
          const SizedBox(height: GmwSpacing.gutterSm),
          Divider(height: 1, color: scheme.outlineVariant),
          const SizedBox(height: GmwSpacing.gutterSm),
          _LayerLegend(id: config.id),
        ],
      ),
    );
  }

  List<String> _filterSecondaryPeriods(MapLayerConfig config) {
    final all = config.availableSecondaryPeriods;
    if (all.isEmpty) return all;

    if (config.id == GmwLayerId.deforestationAlerts) {
      final startMonth = MonthYear.tryParseLabel(config.primaryPeriodValue);
      if (startMonth == null) return all;
      final filtered = [
        for (final item in all)
          if ((MonthYear.tryParseLabel(item)?.compareTo(startMonth) ?? 0) >= 0)
            item,
      ];
      return filtered.isNotEmpty ? filtered : all;
    }

    if (config.id == GmwLayerId.mangroveChange) {
      final startYear = int.tryParse(config.primaryPeriodValue ?? '');
      if (startYear == null) return all;
      final filtered = [
        for (final item in all)
          if ((int.tryParse(item) ?? 9999) > startYear) item,
      ];
      return filtered.isNotEmpty ? filtered : all;
    }

    return all;
  }
}

class _LayerLegend extends StatelessWidget {
  const _LayerLegend({required this.id});

  final GmwLayerId id;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final labelStyle = theme.textTheme.labelSmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );

    return switch (id) {
      GmwLayerId.mangroveExtent => Row(
        children: [
          _pillSwatch(
            color: GmwColors.mangroveExtent,
            borderColor: scheme.outlineVariant.withValues(alpha: 0.4),
          ),
          const SizedBox(width: GmwSpacing.gutterSm),
          Text('Mangrove habitat (30m)', style: labelStyle),
        ],
      ),
      GmwLayerId.mangroveExtent2020 => Row(
        children: [
          _pillSwatch(
            color: GmwColors.mangroveExtent,
            borderColor: scheme.primary,
          ),
          const SizedBox(width: GmwSpacing.gutterSm),
          Text('High-res 10m habitat (2020)', style: labelStyle),
        ],
      ),
      GmwLayerId.mangroveChange => Row(
        children: [
          _pillSwatch(
            color: GmwColors.mangroveGain,
            borderColor: scheme.outlineVariant.withValues(alpha: 0.4),
          ),
          const SizedBox(width: GmwSpacing.gutterXs),
          Text('Gain', style: labelStyle),
          const SizedBox(width: GmwSpacing.gutterLg),
          _pillSwatch(
            color: GmwColors.alertRed,
            borderColor: scheme.outlineVariant.withValues(alpha: 0.4),
          ),
          const SizedBox(width: GmwSpacing.gutterXs),
          Text('Loss', style: labelStyle),
        ],
      ),
      GmwLayerId.mangroveAge2025 => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 10,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(GmwRadii.full),
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.4),
              ),
              gradient: LinearGradient(
                colors: [
                  scheme.primary,
                  GmwColors.mangroveGain,
                  GmwColors.brandLime,
                ],
              ),
            ),
          ),
          const SizedBox(height: GmwSpacing.gutterXs),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('>40 years', style: labelStyle),
              Text('20 yrs', style: labelStyle),
              Text('1 year', style: labelStyle),
            ],
          ),
        ],
      ),
      GmwLayerId.yearsSinceLoss => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 10,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(GmwRadii.full),
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.4),
              ),
              gradient: LinearGradient(
                colors: [
                  GmwColors.alertRed,
                  GmwColors.alertYellow,
                  GmwColors.alertYellow.withValues(alpha: 0.25),
                ],
              ),
            ),
          ),
          const SizedBox(height: GmwSpacing.gutterXs),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('1 year', style: labelStyle),
              Text('20 yrs', style: labelStyle),
              Text('40 years', style: labelStyle),
            ],
          ),
        ],
      ),
      GmwLayerId.deforestationAlerts => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(GmwRadii.full),
            child: const SizedBox(
              height: 10,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: ColoredBox(color: GmwColors.alertYellow)),
                  Expanded(child: ColoredBox(color: GmwColors.alertAmber)),
                  Expanded(child: ColoredBox(color: GmwColors.alertOrange)),
                  Expanded(child: ColoredBox(color: GmwColors.alertRed)),
                  Expanded(child: ColoredBox(color: GmwColors.alertMagenta)),
                ],
              ),
            ),
          ),
          const SizedBox(height: GmwSpacing.gutterXs),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('>24m', style: labelStyle),
              Text('12–24m', style: labelStyle),
              Text('6–12m', style: labelStyle),
              Text('3–6m', style: labelStyle),
              Text('<3m', style: labelStyle),
            ],
          ),
        ],
      ),
      GmwLayerId.monthlyMosaics => Row(
        children: [
          Container(
            width: 20,
            height: 10,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(GmwRadii.full),
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.4),
              ),
              gradient: LinearGradient(
                colors: [scheme.primary, GmwColors.mangroveGain],
              ),
            ),
          ),
          const SizedBox(width: GmwSpacing.gutterSm),
          Text('4.7m tropical optical mosaic', style: labelStyle),
        ],
      ),
    };
  }

  Widget _pillSwatch({required Color color, required Color borderColor}) {
    return Container(
      width: 20,
      height: 10,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(GmwRadii.full),
        border: Border.all(color: borderColor),
      ),
    );
  }
}

class _PeriodDropdown extends StatelessWidget {
  const _PeriodDropdown({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.isExpanded = false,
  });

  final String value;
  final List<String> items;
  final ValueChanged<String> onChanged;
  final bool isExpanded;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      constraints: const BoxConstraints(minHeight: GmwSpacing.touchTarget),
      padding: const EdgeInsets.symmetric(horizontal: GmwSpacing.gutterSm),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(GmwRadii.md),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          isExpanded: isExpanded,
          menuMaxHeight: 320,
          style: GmwTheme.monoMd(scheme.onSurface),
          items: [
            for (final item in items)
              DropdownMenuItem(value: item, child: Text(item)),
          ],
          onChanged: (next) {
            if (next != null) onChanged(next);
          },
        ),
      ),
    );
  }
}
