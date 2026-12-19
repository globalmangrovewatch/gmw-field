import 'package:gmw_mobile/core/theme/gmw_theme.dart';
import 'package:gmw_mobile/core/theme/gmw_tokens.dart';
import 'package:gmw_mobile/features/map/models/map_layer_state.dart';
import 'package:gmw_mobile/features/map/utils/month_period.dart';
import 'package:material_ui/material_ui.dart';

/// Filters secondary (end) period options so users cannot select an end date or
/// year that precedes the currently selected primary (start) period.
List<String> filterSecondaryPeriods(MapLayerConfig config) {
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

/// Harmonized 48dp+ field-readable dropdown shared across Layers and Stats
/// bottom sheets for start date, end date, and year selection.
class GmwPeriodDropdown extends StatelessWidget {
  const GmwPeriodDropdown({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.isExpanded = false,
    this.minWidth,
  });

  final String value;
  final List<String> items;
  final ValueChanged<String> onChanged;
  final bool isExpanded;
  final double? minWidth;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final effectiveValue = items.contains(value)
        ? value
        : (items.isNotEmpty ? items.first : value);

    return Container(
      constraints: BoxConstraints(
        minHeight: GmwSpacing.touchTarget,
        minWidth: minWidth ?? 0,
      ),
      padding: const EdgeInsets.symmetric(horizontal: GmwSpacing.gutterMd),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(GmwRadii.md),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: effectiveValue,
          isExpanded: isExpanded,
          menuMaxHeight: 320,
          dropdownColor: scheme.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(GmwRadii.md),
          icon: Icon(
            Icons.keyboard_arrow_down_rounded,
            size: 20,
            color: scheme.onSurfaceVariant,
          ),
          style: GmwTheme.monoMd(scheme.onSurface, fontWeight: FontWeight.w600),
          items: [
            for (final item in items)
              DropdownMenuItem<String>(
                value: item,
                child: Text(item, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (next) {
            if (next != null) onChanged(next);
          },
        ),
      ),
    );
  }
}

/// Harmonized single-value selector row (e.g. Mangrove Extent Year) shared
/// across Layers and Stats bottom sheets.
class GmwSinglePeriodSelector extends StatelessWidget {
  const GmwSinglePeriodSelector({
    super.key,
    this.dropdownKey,
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
    this.stacked = false,
  });

  final Key? dropdownKey;
  final String label;
  final String value;
  final List<String> items;
  final ValueChanged<String> onChanged;
  final bool stacked;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final labelStyle = theme.textTheme.labelMedium?.copyWith(
      color: scheme.onSurfaceVariant,
    );

    if (stacked) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: labelStyle),
                const SizedBox(height: GmwSpacing.gutterXs),
                GmwPeriodDropdown(
                  key: dropdownKey,
                  value: value,
                  items: items,
                  isExpanded: true,
                  onChanged: onChanged,
                ),
              ],
            ),
          ),
          // Matches GmwPeriodRangeSelector's centered 16px arrow icon +
          // horizontal gutterXs padding so the dropdown width is identical.
          const SizedBox(width: 16 + GmwSpacing.gutterXs * 2),
          const Expanded(child: SizedBox.shrink()),
        ],
      );
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Flexible(child: Text(label, style: labelStyle)),
        const SizedBox(width: GmwSpacing.gutterSm),
        GmwPeriodDropdown(
          key: dropdownKey,
          value: value,
          items: items,
          minWidth: 148,
          onChanged: onChanged,
        ),
      ],
    );
  }
}

/// Harmonized start/end range selector (e.g. Start Date → End Date, Start Year
/// → End Year) shared across Layers and Stats bottom sheets.
class GmwPeriodRangeSelector extends StatelessWidget {
  const GmwPeriodRangeSelector({
    super.key,
    this.startDropdownKey,
    this.endDropdownKey,
    required this.startLabel,
    required this.endLabel,
    required this.startValue,
    required this.startItems,
    required this.endValue,
    required this.endItems,
    required this.onStartChanged,
    required this.onEndChanged,
  });

  final Key? startDropdownKey;
  final Key? endDropdownKey;
  final String startLabel;
  final String endLabel;
  final String startValue;
  final List<String> startItems;
  final String endValue;
  final List<String> endItems;
  final ValueChanged<String> onStartChanged;
  final ValueChanged<String> onEndChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final labelStyle = theme.textTheme.labelMedium?.copyWith(
      color: scheme.onSurfaceVariant,
    );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(startLabel, style: labelStyle),
              const SizedBox(height: GmwSpacing.gutterXs),
              GmwPeriodDropdown(
                key: startDropdownKey,
                value: startValue,
                items: startItems,
                isExpanded: true,
                onChanged: onStartChanged,
              ),
            ],
          ),
        ),
        SizedBox(
          height: GmwSpacing.touchTarget,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: GmwSpacing.gutterXs,
            ),
            child: Center(
              child: Icon(
                Icons.arrow_forward_rounded,
                size: 16,
                color: scheme.outline,
              ),
            ),
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(endLabel, style: labelStyle),
              const SizedBox(height: GmwSpacing.gutterXs),
              GmwPeriodDropdown(
                key: endDropdownKey,
                value: endValue,
                items: endItems,
                isExpanded: true,
                onChanged: onEndChanged,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
