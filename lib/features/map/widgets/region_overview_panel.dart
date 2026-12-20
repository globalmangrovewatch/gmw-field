import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gmw_mobile/core/config/basemap_config.dart';
import 'package:gmw_mobile/core/constants/gmw_aois.dart';
import 'package:gmw_mobile/core/theme/gmw_theme.dart';
import 'package:gmw_mobile/core/theme/gmw_tokens.dart';
import 'package:gmw_mobile/features/map/models/map_layer_state.dart';
import 'package:gmw_mobile/features/map/providers/map_state_provider.dart';
import 'package:gmw_mobile/features/map/widgets/period_selector.dart';
import 'package:gmw_mobile/features/stats/models/aoi_stats_snapshot.dart';
import 'package:gmw_mobile/features/stats/providers/stats_provider.dart';
import 'package:material_ui/material_ui.dart';

/// Center gap matching [GmwPeriodRangeSelector]'s 16px arrow icon plus
/// `gutterXs` horizontal padding so all 2-column boxes align pixel-for-pixel.
const double _twoColumnGap = 16 + GmwSpacing.gutterXs * 2;

/// Region statistics panel backed by `gmw_stats.sqlite` (year/period-reactive)
/// and dynamically filtered & ordered by the active Layers state.
class RegionOverviewPanel extends ConsumerStatefulWidget {
  const RegionOverviewPanel({super.key});

  @override
  ConsumerState<RegionOverviewPanel> createState() =>
      _RegionOverviewPanelState();
}

class _RegionOverviewPanelState extends ConsumerState<RegionOverviewPanel> {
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
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final mapState = ref.watch(mapStateProvider);
    final aoi = mapState.activeAoi;
    final statsSnapshot = ref.watch(activeAoiStatsProvider).asData?.value;

    final showMonthlyMosaics =
        !kIsWeb || const BasemapConfig.fromEnvironment().hasPlanetTfoApiKey;
    final displayedLayers = <MapLayerConfig>[
      if (statsSnapshot != null) ...[
        mapState.layer(GmwLayerId.mangroveExtent),
        mapState.layer(GmwLayerId.mangroveChange),
      ],
      for (final id in mapState.layerOrder)
        if (mapState.layer(id).enabled &&
            (showMonthlyMosaics || id != GmwLayerId.monthlyMosaics) &&
            (statsSnapshot == null ||
                (id != GmwLayerId.mangroveExtent &&
                    id != GmwLayerId.mangroveChange)))
          mapState.layer(id),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(aoi.name, style: theme.textTheme.headlineMedium),
        const SizedBox(height: 2),
        Row(
          children: [
            Text(
              aoi.coordinatesLabel,
              style: GmwTheme.monoMd(scheme.onSurfaceVariant),
            ),
            const SizedBox(width: GmwSpacing.gutterXs),
            IconButton(
              key: const Key('btn_copy_coords'),
              tooltip: 'Copy center coordinates (lat, long)',
              visualDensity: VisualDensity.compact,
              onPressed: () =>
                  unawaited(_copyCoordinates(aoi.coordinatesLabel)),
              icon: Icon(
                _copiedCoords ? Icons.check : Icons.content_copy,
                size: 18,
                color: _copiedCoords ? scheme.primary : scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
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
                    'GMW v4.0.23 (10m)',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Text(
              stats?.formattedExtent2020 ?? '10m',
              style: GmwTheme.monoMd(
                scheme.primary,
                fontWeight: FontWeight.w700,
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
      GmwLayerId.mangroveAge2025 => Container(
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
                    'Mangrove Age in 2025',
                    style: theme.textTheme.titleMedium,
                  ),
                  Text(
                    'GMW v4.1.12 1985 - 2025 (30m)',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Text(
              stats?.formattedMedianAge ?? '—',
              style: GmwTheme.monoMd(
                scheme.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
      GmwLayerId.yearsSinceLoss => Container(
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
                    'Years Since Mangrove Loss (2025)',
                    style: theme.textTheme.titleMedium,
                  ),
                  Text(
                    'GMW v4.1.12 1985 - 2025 (30m)',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Text(
              stats?.formattedYearsSinceLoss ?? '—',
              style: GmwTheme.monoMd(
                GmwColors.alertOrange,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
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
                    'Global Tidal Marshes (10m)',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Text(
              '10m',
              style: GmwTheme.monoMd(
                GmwColors.brandOcean,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    };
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
                'GMW Alerts (20m)',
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

  static double _niceYMax(int maxCount) {
    if (maxCount <= 0) return 10;
    const tickCount = 3;
    final rawStep = maxCount / tickCount;
    final magnitude = math.pow(10, (math.log(rawStep) / math.ln10).floor());
    final normalized = rawStep / magnitude;
    final double niceNormalized;
    if (normalized <= 1) {
      niceNormalized = 1;
    } else if (normalized <= 2) {
      niceNormalized = 2;
    } else if (normalized <= 2.5) {
      niceNormalized = 2.5;
    } else if (normalized <= 5) {
      niceNormalized = 5;
    } else {
      niceNormalized = 10;
    }
    return niceNormalized * magnitude * tickCount;
  }

  static String _formatYLabel(double value) {
    if (value == 0) return '0';
    if (value >= 1000) {
      final k = value / 1000;
      if ((k - k.roundToDouble()).abs() < 0.05) {
        return '${k.round()}k';
      }
      return '${k.toStringAsFixed(1)}k';
    }
    return value.round().toString();
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (series.isEmpty || size.width <= 0 || size.height <= 0) return;

    const leftPadding = 36.0;
    const rightPadding = 6.0;
    const topPadding = 6.0;
    const bottomPadding = 22.0;

    const chartLeft = leftPadding;
    final chartRight = size.width - rightPadding;
    const chartTop = topPadding;
    final chartBottom = size.height - bottomPadding;
    final chartWidth = chartRight - chartLeft;
    final chartHeight = chartBottom - chartTop;
    if (chartWidth <= 0 || chartHeight <= 0) return;

    var maxCount = 0;
    for (final p in series) {
      if (p.count > maxCount) maxCount = p.count;
    }
    final yMax = _niceYMax(maxCount);

    // 1. Horizontal gridlines & Y-axis labels (0, 1/3, 2/3, max)
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1.0;

    const tickDivisions = 3;
    for (var i = 0; i <= tickDivisions; i++) {
      final fraction = i / tickDivisions;
      final y = chartBottom - fraction * chartHeight;
      canvas.drawLine(Offset(chartLeft, y), Offset(chartRight, y), gridPaint);

      final labelText = _formatYLabel(yMax * fraction);
      final tp = TextPainter(
        text: TextSpan(text: labelText, style: axisLabelStyle),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(chartLeft - tp.width - 6, y - tp.height / 2));
    }

    // 2. Compute screen coordinates for each monthly point
    double xForIndex(int index) {
      if (series.length == 1) return chartLeft + chartWidth / 2;
      return chartLeft + (index / (series.length - 1)) * chartWidth;
    }

    double yForCount(int count) {
      final ratio = (count / yMax).clamp(0.0, 1.0);
      return chartBottom - ratio * chartHeight;
    }

    final points = <Offset>[
      for (var i = 0; i < series.length; i++)
        Offset(xForIndex(i), yForCount(series[i].count)),
    ];

    // 3. Draw translucent area fill & colored line segments
    if (points.length == 1) {
      final color = _colorForAge(series.first.monthsSinceSnapshot);
      canvas.drawCircle(points.first, 4.0, Paint()..color = color);
    } else {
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
        canvas.drawPath(
          areaPath,
          Paint()
            ..color = segColor.withValues(alpha: 0.14)
            ..style = PaintingStyle.fill,
        );

        final linePaint = Paint()
          ..color = segColor
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..style = PaintingStyle.stroke;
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
                            color: GmwColors.mangroveExtent,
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
    final netIsPositive = (stats?.netChangeHa ?? 0) >= 0;
    final netColor = netIsPositive
        ? GmwColors.mangroveGain
        : GmwColors.mangroveLoss;

    final startPeriods = config.availablePrimaryPeriods;
    final endPeriods = filterSecondaryPeriods(config);
    final currentStart = startPeriods.contains(config.primaryPeriodValue)
        ? config.primaryPeriodValue!
        : (startPeriods.isNotEmpty ? startPeriods.first : '2015');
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
        ],
      ),
    );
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
