import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gmw_mobile/core/constants/gmw_aois.dart';
import 'package:gmw_mobile/core/theme/gmw_theme.dart';
import 'package:gmw_mobile/core/theme/gmw_tokens.dart';
import 'package:gmw_mobile/features/map/models/map_layer_state.dart';
import 'package:gmw_mobile/features/map/providers/map_state_provider.dart';
import 'package:gmw_mobile/features/stats/models/aoi_stats_snapshot.dart';
import 'package:gmw_mobile/features/stats/providers/stats_provider.dart';
import 'package:material_ui/material_ui.dart';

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

    final displayedLayers = <MapLayerConfig>[
      if (statsSnapshot != null) ...[
        mapState.layer(GmwLayerId.mangroveExtent),
        mapState.layer(GmwLayerId.mangroveChange),
      ],
      for (final id in mapState.layerOrder)
        if (mapState.layer(id).enabled &&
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
                    'High-res 10m baseline',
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
      GmwLayerId.monthlyMosaics => Container(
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
                    'Monthly Satellite Mosaics',
                    style: theme.textTheme.titleMedium,
                  ),
                  Text(
                    'Planet-NICFI · ${config.primaryPeriodValue ?? 'Oct 2026'} → ${config.secondaryPeriodValue ?? 'Nov 2026'}',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: GmwSpacing.gutterSm),
            Text(
              '4.7m',
              style: GmwTheme.monoMd(
                scheme.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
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
                    'Median stand age (1–40+ yrs)',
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
                    'Years since mangrove loss (2025)',
                    style: theme.textTheme.titleMedium,
                  ),
                  Text(
                    'Median time since disturbance',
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
    };
  }
}

class _AlertsAgeCard extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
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
    final periodPrefix =
        config.primaryPeriodValue != null && config.secondaryPeriodValue != null
        ? '${config.primaryPeriodValue}–${config.secondaryPeriodValue} · '
        : '';

    return Container(
      padding: const EdgeInsets.all(GmwSpacing.gutterLg),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(GmwRadii.lg),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Alerts by Detection Age',
                      style: theme.textTheme.titleMedium,
                    ),
                    Text(
                      '${periodPrefix}Monthly detections',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: GmwSpacing.gutterSm),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Total',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: GmwSpacing.gutterXs),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: GmwSpacing.gutterSm,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.error,
                      borderRadius: BorderRadius.circular(GmwRadii.full),
                    ),
                    child: Text(
                      _formatInt(totalAlerts),
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: scheme.onError,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: GmwSpacing.gutterMd),
          _AlertsTimeSeriesChart(
            key: const Key('alerts_timeseries_chart'),
            series: series,
          ),
          const SizedBox(height: GmwSpacing.gutterSm),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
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
    final deltaColor = (stats?.extentDeltaPct ?? 0) >= 0
        ? scheme.primary
        : scheme.error;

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
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Mangrove Extent (${stats?.extentYear ?? currentYearValue.split(' ').first})',
                      style: theme.textTheme.titleMedium,
                    ),
                    Text(
                      stats != null
                          ? 'GMW v4.1.12 (30m) · ${stats!.formattedExtentDeltaVs1985}'
                          : '30m resolution',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: stats != null
                            ? deltaColor
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (periods.isNotEmpty) ...[
                const SizedBox(width: GmwSpacing.gutterSm),
                _CompactYearDropdown(
                  key: const Key('stats_extent_year_dropdown'),
                  value: periods.contains(currentYearValue)
                      ? currentYearValue
                      : periods.first,
                  items: periods,
                  onChanged: (next) {
                    if (next != null) {
                      notifier.setLayerPrimaryPeriod(
                        GmwLayerId.mangroveExtent,
                        next,
                      );
                    }
                  },
                ),
              ],
            ],
          ),
          const SizedBox(height: GmwSpacing.gutterSm),
          Text(
            stats?.formattedExtent ?? aoi.extentLabel,
            style: theme.textTheme.headlineLarge,
          ),
          if (stats?.formattedExtentCi != null) ...[
            const SizedBox(height: 2),
            Text(
              stats!.formattedExtentCi!,
              style: GmwTheme.monoMd(scheme.onSurfaceVariant),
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
    final periodLabel = stats != null
        ? '${stats!.netChangeStartYear}–${stats!.netChangeEndYear} habitat trajectory'
        : '1985–2025 habitat trajectory';
    final netLabel = stats?.formattedNetChange ?? aoi.netChangeLabel;
    final gainLabel = stats?.formattedGain ?? aoi.gainLabel;
    final lossLabel = stats?.formattedLoss ?? aoi.lossLabel;
    final gainRatio = stats?.gainRatio ?? aoi.gainRatio;
    final netIsPositive = (stats?.netChangeHa ?? 0) >= 0;

    final startPeriods = config.availablePrimaryPeriods;
    final endPeriods = config.availableSecondaryPeriods;
    final currentStart = config.primaryPeriodValue ?? '2015';
    final currentEnd = config.secondaryPeriodValue ?? '2025';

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
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Mangrove Net Change',
                      style: theme.textTheme.titleMedium,
                    ),
                    Text(
                      periodLabel,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                netLabel,
                style: theme.textTheme.titleLarge?.copyWith(
                  color: netIsPositive
                      ? GmwColors.mangroveGain
                      : GmwColors.alertRed,
                ),
              ),
            ],
          ),
          if (startPeriods.isNotEmpty && endPeriods.isNotEmpty) ...[
            const SizedBox(height: GmwSpacing.gutterSm),
            Row(
              children: [
                Text(
                  'Period:',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: GmwSpacing.gutterSm),
                _CompactYearDropdown(
                  key: const Key('stats_change_start_dropdown'),
                  value: startPeriods.contains(currentStart)
                      ? currentStart
                      : startPeriods.first,
                  items: startPeriods,
                  onChanged: (next) {
                    if (next == null) return;
                    final startInt = int.tryParse(next) ?? 2015;
                    final endInt = int.tryParse(currentEnd) ?? 2025;
                    notifier.setLayerPrimaryPeriod(
                      GmwLayerId.mangroveChange,
                      next,
                    );
                    if (startInt >= endInt) {
                      final adjustedEnd = (startInt + 1).clamp(1986, 2025);
                      notifier.setLayerSecondaryPeriod(
                        GmwLayerId.mangroveChange,
                        '$adjustedEnd',
                      );
                    }
                  },
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: GmwSpacing.gutterXs,
                  ),
                  child: Text(
                    '→',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                _CompactYearDropdown(
                  key: const Key('stats_change_end_dropdown'),
                  value: endPeriods.contains(currentEnd)
                      ? currentEnd
                      : endPeriods.first,
                  items: endPeriods,
                  onChanged: (next) {
                    if (next == null) return;
                    final endInt = int.tryParse(next) ?? 2025;
                    final startInt = int.tryParse(currentStart) ?? 2015;
                    notifier.setLayerSecondaryPeriod(
                      GmwLayerId.mangroveChange,
                      next,
                    );
                    if (endInt <= startInt) {
                      final adjustedStart = (endInt - 1).clamp(1985, 2024);
                      notifier.setLayerPrimaryPeriod(
                        GmwLayerId.mangroveChange,
                        '$adjustedStart',
                      );
                    }
                  },
                ),
              ],
            ),
          ],
          const SizedBox(height: GmwSpacing.gutterMd),
          Row(
            children: [
              Expanded(
                child: _MetricTile(
                  label: 'Gross Gain',
                  value: gainLabel,
                  valueColor: GmwColors.mangroveGain,
                ),
              ),
              const SizedBox(width: GmwSpacing.gutterMd),
              Expanded(
                child: _MetricTile(
                  label: 'Gross Loss',
                  value: lossLabel,
                  valueColor: GmwColors.alertRed,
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
                    child: Container(color: GmwColors.alertRed),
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

class _CompactYearDropdown extends StatelessWidget {
  const _CompactYearDropdown({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final String value;
  final List<String> items;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: GmwSpacing.gutterSm,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(GmwRadii.md),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          isDense: true,
          menuMaxHeight: 320,
          style: GmwTheme.monoMd(scheme.onSurface, fontWeight: FontWeight.w600),
          items: [
            for (final item in items)
              DropdownMenuItem<String>(
                value: item,
                child: Text(item.split(' ').first),
              ),
          ],
          onChanged: onChanged,
        ),
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.label,
    required this.value,
    required this.valueColor,
  });

  final String label;
  final String value;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(GmwSpacing.gutterSm),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(GmwRadii.md),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: theme.textTheme.titleMedium?.copyWith(color: valueColor),
          ),
        ],
      ),
    );
  }
}
