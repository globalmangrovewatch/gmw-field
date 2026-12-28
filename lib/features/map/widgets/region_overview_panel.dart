import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gmw_mobile/core/config/basemap_config.dart';
import 'package:gmw_mobile/core/constants/gmw_aois.dart';
import 'package:gmw_mobile/core/theme/gmw_theme.dart';
import 'package:gmw_mobile/core/theme/gmw_tokens.dart';
import 'package:gmw_mobile/features/map/models/map_layer_state.dart';
import 'package:gmw_mobile/features/map/providers/change_animation_provider.dart';
import 'package:gmw_mobile/features/map/providers/map_state_provider.dart';
import 'package:gmw_mobile/features/map/widgets/period_selector.dart';
import 'package:gmw_mobile/features/stats/models/aoi_stats_snapshot.dart';
import 'package:gmw_mobile/features/stats/providers/stats_provider.dart';
import 'package:material_ui/material_ui.dart';

/// Rounds a positive value up tightly to the next clean decimal step so charts
/// fit their actual data bounds without excessive empty whitespace.
///
/// Examples: `57,588 -> 60,000`, `263,794 -> 270,000`, `4,034 -> 4,100`.
double _tightCeil(double value) {
  if (value <= 0) return 0.0;
  if (value < 10) {
    return value <= 1.0 ? (value * 10).ceil() / 10.0 : value.ceilToDouble();
  }
  final mag = math.pow(10, (math.log(value) / math.ln10).floor()).toDouble();
  final unit = (value / mag < 5.0) ? (mag / 10.0) : mag;
  return (value / unit).ceil() * unit;
}

/// Picks a clean human-readable gridline interval for [span].
double _niceGridStep(double span, {int targetDivisions = 4}) {
  if (span <= 0) return 5.0;
  final rawStep = span / targetDivisions;
  final mag = math.pow(10, (math.log(rawStep) / math.ln10).floor()).toDouble();
  final normalized = rawStep / mag;
  final double niceNorm;
  if (normalized <= 1.0) {
    niceNorm = 1.0;
  } else if (normalized <= 2.0) {
    niceNorm = 2.0;
  } else if (normalized <= 2.5) {
    niceNorm = 2.5;
  } else if (normalized <= 5.0) {
    niceNorm = 5.0;
  } else {
    niceNorm = 10.0;
  }
  return niceNorm * mag;
}

/// Tight asymmetric `[yMin, yMax]` bounds (anchored to include `0`) for the
/// Mangrove Net Change chart.
@visibleForTesting
({double yMin, double yMax}) computeTightNetChangeAxisBounds({
  required double rawMin,
  required double rawMax,
}) {
  final yMax = _tightCeil(math.max(0.0, rawMax));
  final yMin = -_tightCeil(math.max(0.0, -rawMin));
  if (yMax == 0.0 && yMin == 0.0) {
    return (yMin: -10.0, yMax: 10.0);
  }
  return (yMin: yMin, yMax: yMax);
}

/// Tight upper y-axis bound for the Mangrove Disturbance Alerts chart.
@visibleForTesting
double computeTightAlertsYMax(int maxCount) {
  if (maxCount <= 0) return 10.0;
  return _tightCeil(maxCount.toDouble());
}

/// Center gap matching [GmwPeriodRangeSelector]'s 16px arrow icon plus
/// `gutterXs` horizontal padding so all 2-column boxes align pixel-for-pixel.
const double _twoColumnGap = 16 + GmwSpacing.gutterXs * 2;

/// Region statistics panel backed by `gmw_stats.sqlite` (year/period-reactive)
/// and dynamically filtered & ordered by the active Layers state.
class RegionOverviewPanel extends ConsumerWidget {
  const RegionOverviewPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final aoi = ref.watch(mapStateProvider.select((s) => s.activeAoi));
    final layerOrder = ref.watch(mapStateProvider.select((s) => s.layerOrder));
    final layers = ref.watch(mapStateProvider.select((s) => s.layers));
    final statsSnapshot = ref.watch(activeAoiStatsProvider).asData?.value;

    final showMonthlyMosaics =
        !kIsWeb || const BasemapConfig.fromEnvironment().hasPlanetTfoApiKey;
    final displayedLayers = <MapLayerConfig>[
      if (statsSnapshot != null) ...[
        layers[GmwLayerId.mangroveExtent]!,
        layers[GmwLayerId.mangroveChange]!,
      ],
      for (final id in layerOrder)
        if (layers[id]!.enabled &&
            (showMonthlyMosaics || id != GmwLayerId.monthlyMosaics) &&
            (statsSnapshot == null ||
                (id != GmwLayerId.mangroveExtent &&
                    id != GmwLayerId.mangroveChange)))
          layers[id]!,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Analytics and reports',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: GmwSpacing.gutterXs),
        const _LiveCenterCoordsHeader(),
        const SizedBox(height: GmwSpacing.gutterSm),
        Divider(height: 1, color: scheme.outlineVariant),
        const SizedBox(height: GmwSpacing.gutterMd),
        if (displayedLayers.isEmpty)
          Container(
            padding: const EdgeInsets.all(GmwSpacing.gutterLg),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(GmwRadii.lg),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: Text(
              'Enable one or more layers in the Layers tab to view statistics for ${aoi.name}.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          )
        else
          for (var i = 0; i < displayedLayers.length; i++) ...[
            _LayerStatCard(
              aoi: aoi,
              config: displayedLayers[i],
              stats: statsSnapshot,
            ),
            if (i < displayedLayers.length - 1)
              const SizedBox(height: GmwSpacing.gutterMd),
          ],
      ],
    );
  }
}

/// Isolated live center coordinates header so 60 fps map panning only rebuilds
/// this single row rather than the entire [RegionOverviewPanel].
class _LiveCenterCoordsHeader extends ConsumerStatefulWidget {
  const _LiveCenterCoordsHeader();

  @override
  ConsumerState<_LiveCenterCoordsHeader> createState() =>
      _LiveCenterCoordsHeaderState();
}

class _LiveCenterCoordsHeaderState
    extends ConsumerState<_LiveCenterCoordsHeader> {
  bool _copiedCoords = false;
  Timer? _copiedResetTimer;

  @override
  void dispose() {
    _copiedResetTimer?.cancel();
    super.dispose();
  }

  Future<void> _copyCoordinates(String coords) async {
    await Clipboard.setData(ClipboardData(text: coords));
    if (!mounted) return;
    setState(() => _copiedCoords = true);
    _copiedResetTimer?.cancel();
    _copiedResetTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) {
        setState(() => _copiedCoords = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fallbackCoords = ref.watch(
      mapStateProvider.select((s) => s.activeAoi.coordinatesLabel),
    );
    final liveCenter = ref.watch(mapCenterProvider);
    final coordsLabel = liveCenter != null
        ? formatCoordinatesLabel(lat: liveCenter.lat, lon: liveCenter.lon)
        : fallbackCoords;

    return Row(
      children: [
        Text(
          coordsLabel,
          key: const Key('stats_center_coords'),
          style: GmwTheme.monoMd(scheme.onSurfaceVariant),
        ),
        const SizedBox(width: GmwSpacing.gutterXs),
        IconButton(
          key: const Key('btn_copy_coords'),
          tooltip: 'Copy center coordinates (lat, long)',
          visualDensity: VisualDensity.compact,
          onPressed: () => unawaited(_copyCoordinates(coordsLabel)),
          icon: Icon(
            _copiedCoords ? Icons.check : Icons.content_copy,
            size: 18,
            color: _copiedCoords ? scheme.primary : scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _LayerStatCard extends ConsumerWidget {
  const _LayerStatCard({
    required this.aoi,
    required this.config,
    required this.stats,
  });

  final AreaOfInterest aoi;
  final MapLayerConfig config;
  final AoiStatsSnapshot? stats;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return switch (config.id) {
      GmwLayerId.mangroveExtent => _ExtentStatCard(
        aoi: aoi,
        config: config,
        stats: stats,
      ),
      GmwLayerId.mangroveExtent2020 => Container(
        padding: const EdgeInsets.all(GmwSpacing.gutterLg),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(GmwRadii.lg),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Mangrove Extent 2020',
                    style: theme.textTheme.titleMedium,
                  ),
                  Text(
                    'GMW v4.0.23 2020 (10m)',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: GmwSpacing.gutterSm),
            Container(
              key: const Key('stats_legend_extent_2020'),
              width: 24,
              height: 12,
              decoration: BoxDecoration(
                color: GmwColors.mangroveExtent2020,
                borderRadius: BorderRadius.circular(GmwRadii.full),
                border: Border.all(
                  color: scheme.outlineVariant.withValues(alpha: 0.4),
                ),
              ),
            ),
          ],
        ),
      ),
      GmwLayerId.deforestationAlerts => _AlertsAgeCard(
        aoi: aoi,
        config: config,
        stats: stats,
      ),
      GmwLayerId.monthlyMosaics => _MonthlyMosaicsStatCard(config: config),
      GmwLayerId.mangroveChange => _NetChangeCard(
        aoi: aoi,
        config: config,
        stats: stats,
      ),
      GmwLayerId.tidalMarshes => Container(
        padding: const EdgeInsets.all(GmwSpacing.gutterLg),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(GmwRadii.lg),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Tidal Marshes', style: theme.textTheme.titleMedium),
                  Text(
                    'Global Tidal Marshes 2020 (10m)',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: GmwSpacing.gutterSm),
            Container(
              key: const Key('stats_legend_tidal_marshes'),
              width: 24,
              height: 12,
              decoration: BoxDecoration(
                color: GmwColors.tidalMarsh,
                borderRadius: BorderRadius.circular(GmwRadii.full),
                border: Border.all(
                  color: scheme.outlineVariant.withValues(alpha: 0.4),
                ),
              ),
            ),
          ],
        ),
      ),
      GmwLayerId.sentinel2Cloudless => _Sentinel2CloudlessStatCard(
        config: config,
      ),
    };
  }
}

class _Sentinel2CloudlessStatCard extends ConsumerWidget {
  const _Sentinel2CloudlessStatCard({required this.config});

  final MapLayerConfig config;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final notifier = ref.read(mapStateProvider.notifier);
    final periods = config.availablePrimaryPeriods;
    final currentPeriod = periods.contains(config.primaryPeriodValue)
        ? config.primaryPeriodValue!
        : (periods.isNotEmpty ? periods.first : '');

    return Container(
      padding: const EdgeInsets.all(GmwSpacing.gutterLg),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(GmwRadii.lg),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Column(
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
          if (periods.isNotEmpty) ...[
            const SizedBox(height: GmwSpacing.gutterMd),
            GmwSinglePeriodSelector(
              dropdownKey: const Key('stats_s2_cloudless_year_dropdown'),
              label: config.primaryPeriodTitle ?? 'Mosaic Year',
              value: currentPeriod,
              items: periods,
              stacked: true,
              onChanged: (next) => notifier.setLayerPrimaryPeriod(
                GmwLayerId.sentinel2Cloudless,
                next,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MonthlyMosaicsStatCard extends ConsumerWidget {
  const _MonthlyMosaicsStatCard({required this.config});

  final MapLayerConfig config;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final notifier = ref.read(mapStateProvider.notifier);
    final periods = config.availablePrimaryPeriods;
    final currentPeriod = periods.contains(config.primaryPeriodValue)
        ? config.primaryPeriodValue!
        : (periods.isNotEmpty ? periods.first : '');

    return Container(
      padding: const EdgeInsets.all(GmwSpacing.gutterLg),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(GmwRadii.lg),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Monthly Satellite Mosaics',
                style: theme.textTheme.titleMedium,
              ),
              Text(
                'Planet TFO (4.77m) · © Planet Labs PBC',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          if (periods.isNotEmpty) ...[
            const SizedBox(height: GmwSpacing.gutterMd),
            GmwSinglePeriodSelector(
              dropdownKey: const Key('stats_mosaics_month_dropdown'),
              label: config.primaryPeriodTitle ?? 'Mosaic Month',
              value: currentPeriod,
              items: periods,
              stacked: true,
              onChanged: (next) => notifier.setLayerPrimaryPeriod(
                GmwLayerId.monthlyMosaics,
                next,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _AlertsAgeCard extends ConsumerWidget {
  const _AlertsAgeCard({
    required this.aoi,
    required this.config,
    required this.stats,
  });

  final AreaOfInterest aoi;
  final MapLayerConfig config;
  final AoiStatsSnapshot? stats;

  static String _formatInt(int value) {
    final s = value.toString();
    final buf = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
      buf.write(s[i]);
    }
    return buf.toString();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final notifier = ref.read(mapStateProvider.notifier);
    const ageLabels = ['>24m', '12-24', '6-12', '3-6m', '<3m'];
    const ageColors = [
      GmwColors.alertYellow,
      GmwColors.alertAmber,
      GmwColors.alertOrange,
      GmwColors.alertRed,
      GmwColors.alertMagenta,
    ];
    final totalAlerts = stats?.totalAlerts ?? aoi.recentAlerts;
    final series = stats?.alertMonthlySeries ?? const <AlertMonthlyPoint>[];
    final startPeriods = config.availablePrimaryPeriods;
    final endPeriods = filterSecondaryPeriods(config);
    final currentStart = startPeriods.contains(config.primaryPeriodValue)
        ? config.primaryPeriodValue!
        : (startPeriods.isNotEmpty ? startPeriods.last : '');
    final currentEnd = endPeriods.contains(config.secondaryPeriodValue)
        ? config.secondaryPeriodValue!
        : (endPeriods.isNotEmpty ? endPeriods.first : '');

    return Container(
      padding: const EdgeInsets.all(GmwSpacing.gutterLg),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(GmwRadii.lg),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Mangrove Disturbance Alerts',
                style: theme.textTheme.titleMedium,
              ),
              Text(
                config.subtitle,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          if (startPeriods.isNotEmpty && endPeriods.isNotEmpty) ...[
            const SizedBox(height: GmwSpacing.gutterMd),
            GmwPeriodRangeSelector(
              startDropdownKey: const Key('stats_alerts_start_dropdown'),
              endDropdownKey: const Key('stats_alerts_end_dropdown'),
              startLabel: config.primaryPeriodTitle ?? 'Start Date',
              endLabel: config.secondaryPeriodTitle ?? 'End Date',
              startValue: currentStart,
              startItems: startPeriods,
              endValue: currentEnd,
              endItems: endPeriods,
              onStartChanged: (next) => notifier.setLayerPrimaryPeriod(
                GmwLayerId.deforestationAlerts,
                next,
              ),
              onEndChanged: (next) => notifier.setLayerSecondaryPeriod(
                GmwLayerId.deforestationAlerts,
                next,
              ),
            ),
          ],
          const SizedBox(height: GmwSpacing.gutterMd),
          Text(
            'Number of Alerts',
            style: theme.textTheme.labelMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: GmwSpacing.gutterXs),
          Container(
            key: const Key('stats_alerts_count_box'),
            // Matches GmwPeriodDropdown's 48dp inner height + 2px border.
            constraints: const BoxConstraints(
              minHeight: GmwSpacing.touchTarget + 2,
            ),
            padding: const EdgeInsets.symmetric(
              horizontal: GmwSpacing.gutterMd,
              vertical: GmwSpacing.gutterSm,
            ),
            alignment: Alignment.centerLeft,
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(GmwRadii.md),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                _formatInt(totalAlerts),
                maxLines: 1,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: GmwColors.alertRed,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
          const SizedBox(height: GmwSpacing.gutterMd),
          _AlertsTimeSeriesChart(
            key: const Key('alerts_timeseries_chart'),
            series: series,
          ),
          const SizedBox(height: GmwSpacing.gutterSm),
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: GmwSpacing.gutterXs,
              runSpacing: GmwSpacing.gutterXs,
              children: [
                for (var i = 0; i < ageLabels.length; i++)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: ageColors[i],
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        ageLabels[i],
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AlertsTimeSeriesChart extends StatelessWidget {
  const _AlertsTimeSeriesChart({super.key, required this.series});

  final List<AlertMonthlyPoint> series;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    if (series.isEmpty) {
      return Container(
        height: 120,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(GmwRadii.md),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Text(
          'No monthly alert data in selected range',
          style: theme.textTheme.bodySmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
      );
    }

    return Container(
      height: 164,
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(8, 12, 12, 8),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(GmwRadii.md),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _AlertsTimeSeriesPainter(
            series: series,
            gridColor: scheme.outlineVariant.withValues(alpha: 0.6),
            axisLabelStyle:
                theme.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontSize: 10,
                ) ??
                TextStyle(color: scheme.onSurfaceVariant, fontSize: 10),
          ),
        ),
      ),
    );
  }
}

class _AlertsTimeSeriesPainter extends CustomPainter {
  _AlertsTimeSeriesPainter({
    required this.series,
    required this.gridColor,
    required this.axisLabelStyle,
  });

  final List<AlertMonthlyPoint> series;
  final Color gridColor;
  final TextStyle axisLabelStyle;

  static const _monthNames = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  static Color _colorForAge(int monthsSinceSnapshot) {
    if (monthsSinceSnapshot >= 25) return GmwColors.alertYellow;
    if (monthsSinceSnapshot >= 12) return GmwColors.alertAmber;
    if (monthsSinceSnapshot >= 6) return GmwColors.alertOrange;
    if (monthsSinceSnapshot >= 3) return GmwColors.alertRed;
    return GmwColors.alertMagenta;
  }

  static String _formatYLabel(double value) {
    if (value.abs() < 1e-9) return '0';
    if (value >= 1000) {
      final k = value / 1000;
      if ((k - k.roundToDouble()).abs() < 0.01) {
        return '${k.round()}k';
      }
      return '${k.toStringAsFixed(1)}k';
    }
    return value.round().toString();
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (series.isEmpty || size.width <= 0 || size.height <= 0) return;

    var maxCount = 0;
    for (final p in series) {
      if (p.count > maxCount) maxCount = p.count;
    }
    final yMax = computeTightAlertsYMax(maxCount);

    const rightPadding = 6.0;
    const topPadding = 6.0;
    const bottomPadding = 22.0;
    const chartTop = topPadding;
    final chartBottom = size.height - bottomPadding;
    final chartHeight = chartBottom - chartTop;
    if (chartHeight <= 0) return;

    double yForValue(double value) {
      final ratio = (value / yMax).clamp(0.0, 1.0);
      return chartBottom - ratio * chartHeight;
    }

    // Build tight, non-overlapping y-axis ticks: always 0 and yMax, plus
    // clean round intermediate multiples that have >= 18px vertical clearance.
    const minLabelGap = 18.0;
    final yTicks = <double>[0.0, yMax];
    final gridStep = _niceGridStep(yMax, targetDivisions: 4);
    if (gridStep > 0) {
      for (var tick = gridStep; tick < yMax; tick += gridStep) {
        final y = yForValue(tick);
        final tooClose = yTicks.any(
          (existing) => (yForValue(existing) - y).abs() < minLabelGap,
        );
        if (!tooClose) {
          yTicks.add(tick);
        }
      }
    }
    yTicks.sort();

    final yPainters = <TextPainter>[];
    var maxYLabelWidth = 0.0;
    for (final tick in yTicks) {
      final tp = TextPainter(
        text: TextSpan(text: _formatYLabel(tick), style: axisLabelStyle),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      yPainters.add(tp);
      if (tp.width > maxYLabelWidth) {
        maxYLabelWidth = tp.width;
      }
    }

    final chartLeft = math.max(32.0, maxYLabelWidth + 8.0);
    final chartRight = size.width - rightPadding;
    final chartWidth = chartRight - chartLeft;
    if (chartWidth <= 0) return;

    // 1. Horizontal gridlines & Y-axis labels
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1.0;

    for (var i = 0; i < yTicks.length; i++) {
      final y = yForValue(yTicks[i]);
      canvas.drawLine(Offset(chartLeft, y), Offset(chartRight, y), gridPaint);
      final tp = yPainters[i];
      tp.paint(canvas, Offset(chartLeft - tp.width - 6, y - tp.height / 2));
    }

    // 2. Compute screen coordinates for each monthly point
    double xForIndex(int index) {
      if (series.length == 1) return chartLeft + chartWidth / 2;
      return chartLeft + (index / (series.length - 1)) * chartWidth;
    }

    double yForCount(int count) => yForValue(count.toDouble());

    final points = <Offset>[
      for (var i = 0; i < series.length; i++)
        Offset(xForIndex(i), yForCount(series[i].count)),
    ];

    // 3. Draw translucent area fill & colored line segments
    if (points.length == 1) {
      final color = _colorForAge(series.first.monthsSinceSnapshot);
      canvas.drawCircle(points.first, 4.0, Paint()..color = color);
    } else {
      final areaPaint = Paint()..style = PaintingStyle.fill;
      final linePaint = Paint()
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;
      for (var i = 0; i < points.length - 1; i++) {
        final p1 = points[i];
        final p2 = points[i + 1];
        final segColor = _colorForAge(series[i + 1].monthsSinceSnapshot);

        final areaPath = Path()
          ..moveTo(p1.dx, chartBottom)
          ..lineTo(p1.dx, p1.dy)
          ..lineTo(p2.dx, p2.dy)
          ..lineTo(p2.dx, chartBottom)
          ..close();
        areaPaint.color = segColor.withValues(alpha: 0.14);
        canvas.drawPath(areaPath, areaPaint);

        linePaint.color = segColor;
        canvas.drawLine(p1, p2, linePaint);
      }
    }

    // 4. Dynamic X-axis ticks (annual at January when span >= 12m, else start/mid/end)
    final tickPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1.0;

    final xTicks = <(int index, String label)>[];
    if (series.length >= 12) {
      for (var i = 0; i < series.length; i++) {
        if (series[i].month == 1) {
          xTicks.add((i, '${series[i].year}'));
        }
      }
      if (xTicks.isEmpty) {
        xTicks.add((0, '${series.first.year}'));
        if (series.length > 1) {
          xTicks.add((series.length - 1, '${series.last.year}'));
        }
      }
    } else if (series.length == 1) {
      final p = series.first;
      xTicks.add((0, '${_monthNames[p.month - 1]} ${p.year}'));
    } else {
      final first = series.first;
      final last = series.last;
      xTicks.add((0, '${_monthNames[first.month - 1]} ${first.year % 100}'));
      if (series.length >= 4) {
        final midIdx = series.length ~/ 2;
        final mid = series[midIdx];
        xTicks.add((midIdx, _monthNames[mid.month - 1]));
      }
      xTicks.add((
        series.length - 1,
        '${_monthNames[last.month - 1]} ${last.year % 100}',
      ));
    }

    double? lastLabelRight;
    for (final (index, label) in xTicks) {
      final x = xForIndex(index);
      canvas.drawLine(
        Offset(x, chartBottom),
        Offset(x, chartBottom + 4),
        tickPaint,
      );

      final tp = TextPainter(
        text: TextSpan(text: label, style: axisLabelStyle),
        textDirection: TextDirection.ltr,
      )..layout();
      final labelLeft = (x - tp.width / 2).clamp(
        chartLeft - 10,
        chartRight - tp.width + 6,
      );
      if (lastLabelRight != null && labelLeft < lastLabelRight + 2) {
        continue;
      }
      tp.paint(canvas, Offset(labelLeft, chartBottom + 6));
      lastLabelRight = labelLeft + tp.width;
    }
  }

  @override
  bool shouldRepaint(covariant _AlertsTimeSeriesPainter oldDelegate) {
    return oldDelegate.series != series ||
        oldDelegate.gridColor != gridColor ||
        oldDelegate.axisLabelStyle != axisLabelStyle;
  }
}

class _ExtentStatCard extends ConsumerWidget {
  const _ExtentStatCard({
    required this.aoi,
    required this.config,
    required this.stats,
  });

  final AreaOfInterest aoi;
  final MapLayerConfig config;
  final AoiStatsSnapshot? stats;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final notifier = ref.read(mapStateProvider.notifier);
    final currentYearValue = config.primaryPeriodValue ?? '2025 (Latest)';
    final periods = config.availablePrimaryPeriods;
    final extentValue = stats?.formattedExtent ?? aoi.extentLabel;

    return Container(
      padding: const EdgeInsets.all(GmwSpacing.gutterLg),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(GmwRadii.lg),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Mangrove Extent', style: theme.textTheme.titleMedium),
              Text(
                'GMW v4.1.12 1985 - 2025 (30m)',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: GmwSpacing.gutterMd),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (periods.isNotEmpty) ...[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Year',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: GmwSpacing.gutterXs),
                      GmwPeriodDropdown(
                        key: const Key('stats_extent_year_dropdown'),
                        value: periods.contains(currentYearValue)
                            ? currentYearValue
                            : periods.first,
                        items: periods,
                        isExpanded: true,
                        onChanged: (next) => notifier.setLayerPrimaryPeriod(
                          GmwLayerId.mangroveExtent,
                          next,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: _twoColumnGap),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Mangrove Extent',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: GmwSpacing.gutterXs),
                    Container(
                      key: const Key('stats_extent_value_box'),
                      // Matches GmwPeriodDropdown's 48dp inner height + 2px border.
                      constraints: const BoxConstraints(
                        minHeight: GmwSpacing.touchTarget + 2,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: GmwSpacing.gutterMd,
                        vertical: GmwSpacing.gutterSm,
                      ),
                      alignment: Alignment.centerLeft,
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(GmwRadii.md),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          extentValue,
                          maxLines: 1,
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: theme.brightness == Brightness.dark
                                ? scheme.primary
                                : GmwColors.mangroveExtent,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (stats?.formattedExtentLower95 != null &&
              stats?.formattedExtentUpper95 != null) ...[
            const SizedBox(height: GmwSpacing.gutterMd),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: _MetricTile(
                    key: const Key('stats_extent_ci_lower_box'),
                    label: '95% CI min',
                    value: stats!.formattedExtentLower95!,
                    valueColor: scheme.onSurfaceVariant,
                    backgroundColor: scheme.surfaceContainer,
                    padding: const EdgeInsets.symmetric(
                      horizontal: GmwSpacing.gutterSm,
                      vertical: 6,
                    ),
                    labelStyle: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant.withValues(alpha: 0.8),
                    ),
                    valueStyle: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w500,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                SizedBox(
                  width: _twoColumnGap,
                  child: Center(
                    child: Text(
                      '–',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.outlineVariant,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: _MetricTile(
                    key: const Key('stats_extent_ci_upper_box'),
                    label: '95% CI max',
                    value: stats!.formattedExtentUpper95!,
                    valueColor: scheme.onSurfaceVariant,
                    backgroundColor: scheme.surfaceContainer,
                    padding: const EdgeInsets.symmetric(
                      horizontal: GmwSpacing.gutterSm,
                      vertical: 6,
                    ),
                    labelStyle: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant.withValues(alpha: 0.8),
                    ),
                    valueStyle: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w500,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _NetChangeCard extends ConsumerWidget {
  const _NetChangeCard({
    required this.aoi,
    required this.config,
    required this.stats,
  });

  final AreaOfInterest aoi;
  final MapLayerConfig config;
  final AoiStatsSnapshot? stats;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final notifier = ref.read(mapStateProvider.notifier);
    final netLabel = stats?.formattedNetChange ?? aoi.netChangeLabel;
    final netPctLabel = stats?.formattedNetChangePct ?? '—';
    final gainLabel = stats?.formattedGain ?? aoi.gainLabel;
    final lossLabel = stats?.formattedLoss ?? aoi.lossLabel;
    final gainRatio = stats?.gainRatio ?? aoi.gainRatio;
    final changeSeries =
        stats?.netChangeYearlySeries ?? const <NetChangeYearlyPoint>[];
    final netIsPositive = (stats?.netChangeHa ?? 0) >= 0;
    final netColor = netIsPositive
        ? GmwColors.mangroveGain
        : GmwColors.mangroveLoss;

    final startPeriods = config.availablePrimaryPeriods;
    final endPeriods = filterSecondaryPeriods(config);
    final currentStart = startPeriods.contains(config.primaryPeriodValue)
        ? config.primaryPeriodValue!
        : (startPeriods.isNotEmpty ? startPeriods.first : '1985');
    final currentEnd = endPeriods.contains(config.secondaryPeriodValue)
        ? config.secondaryPeriodValue!
        : (endPeriods.isNotEmpty ? endPeriods.first : '2025');

    return Container(
      padding: const EdgeInsets.all(GmwSpacing.gutterLg),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(GmwRadii.lg),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Mangrove Net Change', style: theme.textTheme.titleMedium),
              Text(
                'GMW v4.1.12 1985 - 2025 (30m)',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          if (startPeriods.isNotEmpty && endPeriods.isNotEmpty) ...[
            const SizedBox(height: GmwSpacing.gutterMd),
            GmwPeriodRangeSelector(
              startDropdownKey: const Key('stats_change_start_dropdown'),
              endDropdownKey: const Key('stats_change_end_dropdown'),
              startLabel: config.primaryPeriodTitle ?? 'Start Year',
              endLabel: config.secondaryPeriodTitle ?? 'End Year',
              startValue: currentStart,
              startItems: startPeriods,
              endValue: currentEnd,
              endItems: endPeriods,
              onStartChanged: (next) => notifier.setLayerPrimaryPeriod(
                GmwLayerId.mangroveChange,
                next,
              ),
              onEndChanged: (next) => notifier.setLayerSecondaryPeriod(
                GmwLayerId.mangroveChange,
                next,
              ),
            ),
          ],
          const SizedBox(height: GmwSpacing.gutterMd),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Net Change',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: GmwSpacing.gutterXs),
                    Container(
                      key: const Key('stats_change_net_value_box'),
                      // Matches GmwPeriodDropdown's 48dp inner height + 2px border.
                      constraints: const BoxConstraints(
                        minHeight: GmwSpacing.touchTarget + 2,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: GmwSpacing.gutterMd,
                        vertical: GmwSpacing.gutterSm,
                      ),
                      alignment: Alignment.centerLeft,
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(GmwRadii.md),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          netLabel,
                          maxLines: 1,
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: netColor,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: _twoColumnGap),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Net Change %',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: GmwSpacing.gutterXs),
                    Container(
                      key: const Key('stats_change_net_pct_box'),
                      // Matches GmwPeriodDropdown's 48dp inner height + 2px border.
                      constraints: const BoxConstraints(
                        minHeight: GmwSpacing.touchTarget + 2,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: GmwSpacing.gutterMd,
                        vertical: GmwSpacing.gutterSm,
                      ),
                      alignment: Alignment.centerLeft,
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(GmwRadii.md),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          netPctLabel,
                          maxLines: 1,
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: netColor,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: GmwSpacing.gutterMd),
          Row(
            children: [
              Expanded(
                child: _MetricTile(
                  key: const Key('stats_change_gain_box'),
                  label: 'Gross Gain',
                  value: gainLabel,
                  valueColor: GmwColors.mangroveGain,
                  backgroundColor: scheme.surfaceContainer,
                  padding: const EdgeInsets.symmetric(
                    horizontal: GmwSpacing.gutterSm,
                    vertical: 6,
                  ),
                  labelStyle: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant.withValues(alpha: 0.8),
                  ),
                  valueStyle: theme.textTheme.bodyMedium?.copyWith(
                    color: GmwColors.mangroveGain,
                    fontWeight: FontWeight.w500,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(width: _twoColumnGap),
              Expanded(
                child: _MetricTile(
                  key: const Key('stats_change_loss_box'),
                  label: 'Gross Loss',
                  value: lossLabel,
                  valueColor: GmwColors.mangroveLoss,
                  backgroundColor: scheme.surfaceContainer,
                  padding: const EdgeInsets.symmetric(
                    horizontal: GmwSpacing.gutterSm,
                    vertical: 6,
                  ),
                  labelStyle: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant.withValues(alpha: 0.8),
                  ),
                  valueStyle: theme.textTheme.bodyMedium?.copyWith(
                    color: GmwColors.mangroveLoss,
                    fontWeight: FontWeight.w500,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: GmwSpacing.gutterMd),
          if (changeSeries.length >= 2) ...[
            _NetChangeTimeSeriesChart(
              key: const Key('net_change_timeseries_chart'),
              series: changeSeries,
            ),
            const SizedBox(height: GmwSpacing.gutterSm),
            Wrap(
              key: const Key('net_change_chart_legend'),
              spacing: 16,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _NetChangeLegendItem(
                  marker: Container(
                    width: 5,
                    height: 13,
                    decoration: BoxDecoration(
                      color: GmwColors.mangroveGain,
                      borderRadius: BorderRadius.circular(GmwRadii.full),
                    ),
                  ),
                  label: 'Gain',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                _NetChangeLegendItem(
                  marker: Container(
                    width: 5,
                    height: 13,
                    decoration: BoxDecoration(
                      color: GmwColors.mangroveLoss,
                      borderRadius: BorderRadius.circular(GmwRadii.full),
                    ),
                  ),
                  label: 'Loss',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                _NetChangeLegendItem(
                  marker: Container(
                    width: 1.8,
                    height: 13,
                    color: _NetChangeTimeSeriesChart._netLineColor,
                  ),
                  label: 'Net result',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ] else
            ClipRRect(
              borderRadius: BorderRadius.circular(GmwRadii.full),
              child: SizedBox(
                height: 10,
                child: Row(
                  children: [
                    Flexible(
                      flex: (gainRatio * 100).round(),
                      child: Container(color: GmwColors.mangroveGain),
                    ),
                    Flexible(
                      flex: ((1 - gainRatio) * 100).round(),
                      child: Container(color: GmwColors.mangroveLoss),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: GmwSpacing.gutterMd),
          SizedBox(
            width: double.infinity,
            child: FilledButton.tonalIcon(
              key: const Key('btn_animate_change_stats'),
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, GmwSpacing.touchTarget),
              ),
              onPressed: () {
                final s = int.tryParse(currentStart) ?? 1985;
                final e = int.tryParse(currentEnd) ?? 2025;
                ref
                    .read(changeAnimationProvider.notifier)
                    .startAnimation(startYear: s, endYear: e);
              },
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('Animate Change'),
            ),
          ),
        ],
      ),
    );
  }
}

/// Diverging bar (annual Gain / Loss) + cumulative Net result line chart in ha.
class _NetChangeTimeSeriesChart extends StatelessWidget {
  const _NetChangeTimeSeriesChart({super.key, required this.series});

  final List<NetChangeYearlyPoint> series;

  static const Color _netLineColor = Color(0xFF2B2D2F);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final axisLabelStyle = theme.textTheme.labelSmall?.copyWith(
      color: scheme.onSurfaceVariant,
      fontSize: 10.5,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(GmwRadii.md),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: Text(
              'ha',
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 2),
          SizedBox(
            height: 168,
            width: double.infinity,
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _NetChangeTimeSeriesPainter(
                  series: series,
                  gridColor: scheme.outlineVariant.withValues(alpha: 0.7),
                  zeroGridColor: scheme.outlineVariant,
                  labelStyle:
                      axisLabelStyle ??
                      TextStyle(color: scheme.onSurfaceVariant, fontSize: 10.5),
                  netLineColor: _netLineColor,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NetChangeLegendItem extends StatelessWidget {
  const _NetChangeLegendItem({
    required this.marker,
    required this.label,
    required this.style,
  });

  final Widget marker;
  final String label;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        marker,
        const SizedBox(width: 5),
        Text(label, style: style),
      ],
    );
  }
}

class _NetChangeTimeSeriesPainter extends CustomPainter {
  const _NetChangeTimeSeriesPainter({
    required this.series,
    required this.gridColor,
    required this.zeroGridColor,
    required this.labelStyle,
    required this.netLineColor,
  });

  final List<NetChangeYearlyPoint> series;
  final Color gridColor;
  final Color zeroGridColor;
  final TextStyle labelStyle;
  final Color netLineColor;

  static String _formatHaTick(double value, {required bool useCompactK}) {
    if (value.abs() < 1e-9) return '0';
    final neg = value < 0;
    final absVal = value.abs();
    final String body;
    if (useCompactK) {
      final k = absVal / 1000.0;
      if ((k - k.roundToDouble()).abs() < 0.01) {
        body = '${_formatIntWithCommas(k.round())}k';
      } else {
        body = '${k.toStringAsFixed(1)}k';
      }
    } else if (absVal >= 10) {
      body = _formatIntWithCommas(absVal.round());
    } else {
      body = absVal == absVal.roundToDouble()
          ? absVal.toInt().toString()
          : absVal.toStringAsFixed(1);
    }
    return neg ? '-$body' : body;
  }

  static String _formatIntWithCommas(int value) {
    final s = value.toString();
    final buf = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) {
        buf.write(',');
      }
      buf.write(s[i]);
    }
    return buf.toString();
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (series.length < 2 || size.width <= 0 || size.height <= 0) return;

    var rawMax = 0.0;
    var rawMin = 0.0;
    for (final p in series) {
      rawMax = math.max(rawMax, p.annualGainHa);
      rawMax = math.max(rawMax, p.cumulativeNetHa);
      rawMin = math.min(rawMin, p.annualLossHa);
      rawMin = math.min(rawMin, p.cumulativeNetHa);
    }

    final bounds = computeTightNetChangeAxisBounds(
      rawMin: rawMin,
      rawMax: rawMax,
    );
    final yMax = bounds.yMax;
    final yMin = bounds.yMin;
    final ySpan = yMax - yMin;
    if (ySpan <= 0) return;

    const plotLeft = 2.0;
    const plotTop = 8.0;
    const xAxisHeight = 20.0;
    final plotBottom = size.height - xAxisHeight;
    final plotHeight = plotBottom - plotTop;
    if (plotHeight <= 0) return;

    double yFor(double value) {
      final normalized = (yMax - value) / ySpan;
      return plotTop + normalized.clamp(0.0, 1.0) * plotHeight;
    }

    // Build tight, non-overlapping y-axis ticks: always keep yMax, 0, yMin,
    // plus clean round intermediate multiples with >= 18px vertical clearance.
    const minLabelGap = 18.0;
    final yTicks = <double>[if (yMax > 0) yMax, 0.0, if (yMin < 0) yMin];
    final gridStep = _niceGridStep(ySpan, targetDivisions: 4);
    if (gridStep > 0) {
      final minK = (yMin / gridStep).ceil();
      final maxK = (yMax / gridStep).floor();
      for (var k = maxK; k >= minK; k--) {
        if (k == 0) continue;
        final tick = k * gridStep;
        if (tick <= yMin || tick >= yMax) continue;
        final y = yFor(tick);
        final tooClose = yTicks.any(
          (existing) => (yFor(existing) - y).abs() < minLabelGap,
        );
        if (!tooClose) {
          yTicks.add(tick);
        }
      }
    }
    yTicks.sort((a, b) => b.compareTo(a));

    final useCompactK = math.max(yMax.abs(), yMin.abs()) >= 100000;

    // Measure right-side y-axis labels so large numbers never clip.
    final yPainters = <TextPainter>[];
    var maxYLabelWidth = 0.0;
    for (final tick in yTicks) {
      final tp = TextPainter(
        text: TextSpan(
          text: _formatHaTick(tick, useCompactK: useCompactK),
          style: labelStyle,
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      yPainters.add(tp);
      if (tp.width > maxYLabelWidth) {
        maxYLabelWidth = tp.width;
      }
    }

    const rightAxisGap = 8.0;
    final plotRight = (size.width - maxYLabelWidth - rightAxisGap).clamp(
      plotLeft + 24.0,
      size.width,
    );
    final plotWidth = plotRight - plotLeft;
    if (plotWidth <= 0) return;

    final zeroY = yFor(0.0);

    // 1. Dashed horizontal gridlines & right-aligned y-axis ticks.
    for (var i = 0; i < yTicks.length; i++) {
      final tick = yTicks[i];
      final y = yFor(tick);
      final isZero = tick == 0.0;
      final dashPaint = Paint()
        ..color = isZero ? zeroGridColor : gridColor
        ..strokeWidth = isZero ? 1.1 : 1.0;

      const dashWidth = 3.5;
      const dashGap = 5.0;
      var x = plotLeft;
      while (x < plotRight) {
        final endX = math.min(x + dashWidth, plotRight);
        canvas.drawLine(Offset(x, y), Offset(endX, y), dashPaint);
        x += dashWidth + dashGap;
      }

      final tp = yPainters[i];
      tp.paint(canvas, Offset(size.width - tp.width, y - tp.height / 2.0));
    }

    // 2. Diverging annual bars (green Gain above 0, orange-red Loss below 0).
    final n = series.length;
    final slotWidth = plotWidth / n;
    final barWidth = (slotWidth * 0.92).clamp(2.0, 22.0);
    final halfBar = barWidth / 2.0;
    double xFor(int index) {
      if (n <= 1) return plotLeft + plotWidth / 2.0;
      final usableWidth = math.max(1.0, plotWidth - barWidth);
      return plotLeft + halfBar + (index / (n - 1)) * usableWidth;
    }

    final gainPaint = Paint()
      ..color = GmwColors.mangroveGain
      ..style = PaintingStyle.fill;
    final lossPaint = Paint()
      ..color = GmwColors.mangroveLoss
      ..style = PaintingStyle.fill;

    for (var i = 1; i < n; i++) {
      final p = series[i];
      final cx = xFor(i);
      if (p.annualGainHa > 0) {
        final topY = yFor(p.annualGainHa);
        canvas.drawRect(
          Rect.fromLTRB(cx - halfBar, topY, cx + halfBar, zeroY),
          gainPaint,
        );
      }
      if (p.annualLossHa < 0) {
        final bottomY = yFor(p.annualLossHa);
        canvas.drawRect(
          Rect.fromLTRB(cx - halfBar, zeroY, cx + halfBar, bottomY),
          lossPaint,
        );
      }
    }

    // 3. Cumulative Net result polyline.
    final netPath = Path();
    for (var i = 0; i < n; i++) {
      final pt = Offset(xFor(i), yFor(series[i].cumulativeNetHa));
      if (i == 0) {
        netPath.moveTo(pt.dx, pt.dy);
      } else {
        netPath.lineTo(pt.dx, pt.dy);
      }
    }
    final netPaint = Paint()
      ..color = netLineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(netPath, netPaint);

    // 4. Dynamic non-overlapping x-axis year labels.
    final startYear = series.first.year;
    final endYear = series.last.year;
    final span = endYear - startYear;
    final int step;
    if (span <= 4) {
      step = 1;
    } else if (span <= 10) {
      step = 2;
    } else if (span <= 24) {
      step = 5;
    } else {
      step = 10;
    }

    final labelY = plotBottom + 5.0;
    final endTp = TextPainter(
      text: TextSpan(text: '$endYear', style: labelStyle),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final endLeft = (xFor(n - 1) - endTp.width / 2.0)
        .clamp(plotLeft, math.max(plotLeft, plotRight - endTp.width))
        .toDouble();

    var lastPaintedRight = double.negativeInfinity;
    for (var i = 0; i < n - 1; i++) {
      final year = series[i].year;
      final isTick = i == 0 || (year - startYear) % step == 0;
      if (!isTick) continue;

      final tp = TextPainter(
        text: TextSpan(text: '$year', style: labelStyle),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      final left = i == 0
          ? plotLeft
          : (xFor(i) - tp.width / 2.0)
                .clamp(plotLeft, math.max(plotLeft, plotRight - tp.width))
                .toDouble();
      final right = left + tp.width;
      const minGap = 8.0;
      if (left >= lastPaintedRight + minGap && right + minGap <= endLeft) {
        tp.paint(canvas, Offset(left, labelY));
        lastPaintedRight = right;
      }
    }

    // Always paint endYear cleanly at the right edge of the plot.
    if (endLeft >= lastPaintedRight + 6.0 || n == 2) {
      endTp.paint(canvas, Offset(endLeft, labelY));
    }
  }

  @override
  bool shouldRepaint(covariant _NetChangeTimeSeriesPainter oldDelegate) {
    return oldDelegate.series != series ||
        oldDelegate.gridColor != gridColor ||
        oldDelegate.zeroGridColor != zeroGridColor ||
        oldDelegate.labelStyle != labelStyle ||
        oldDelegate.netLineColor != netLineColor;
  }
}

/// Soft tonal, borderless rounded container for read-only statistics so
/// display values are visually distinct from white bordered interactive
/// dropdowns.
class _MetricTile extends StatelessWidget {
  const _MetricTile({
    super.key,
    required this.label,
    required this.value,
    required this.valueColor,
    this.backgroundColor,
    this.labelStyle,
    this.valueStyle,
    this.padding,
  });

  final String label;
  final String value;
  final Color valueColor;
  final Color? backgroundColor;
  final TextStyle? labelStyle;
  final TextStyle? valueStyle;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final effectiveLabelStyle =
        labelStyle ??
        theme.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant);
    final effectiveValueStyle =
        valueStyle ??
        theme.textTheme.titleMedium?.copyWith(
          color: valueColor,
          fontFeatures: const [FontFeature.tabularFigures()],
        );
    return Container(
      padding: padding ?? const EdgeInsets.all(GmwSpacing.gutterSm),
      decoration: BoxDecoration(
        color: backgroundColor ?? scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(GmwRadii.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: effectiveLabelStyle),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, maxLines: 1, style: effectiveValueStyle),
          ),
        ],
      ),
    );
  }
}
