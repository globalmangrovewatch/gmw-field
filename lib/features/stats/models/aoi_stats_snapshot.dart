import 'package:flutter/foundation.dart';
import 'package:gmw_mobile/core/constants/gmw_aois.dart';

/// Single monthly alert count data point for time-series visualization.
@immutable
class AlertMonthlyPoint {
  const AlertMonthlyPoint({
    required this.year,
    required this.month,
    required this.count,
    required this.monthsSinceSnapshot,
  });

  final int year;
  final int month;
  final int count;
  final int monthsSinceSnapshot;
}

/// Single annual mangrove net-change data point for diverging bar + net line chart.
@immutable
class NetChangeYearlyPoint {
  const NetChangeYearlyPoint({
    required this.year,
    required this.annualGainHa,
    required this.annualLossHa,
    required this.cumulativeNetHa,
  });

  final int year;

  /// Annual gross mangrove gain in hectares (>= 0) during `(year - 1) -> year`.
  final double annualGainHa;

  /// Annual gross mangrove loss in hectares (<= 0) during `(year - 1) -> year`.
  final double annualLossHa;

  /// Cumulative net change in hectares from `netChangeStartYear` to `year`.
  final double cumulativeNetHa;
}

/// Pre-computed AOI statistics snapshot queried from `gmw_stats.sqlite`.
@immutable
class AoiStatsSnapshot {
  const AoiStatsSnapshot({
    required this.aoi,
    required this.extentAreaHa,
    required this.extentDeltaPct,
    required this.extentYear,
    required this.netChangeHa,
    this.netChangePct,
    required this.gainHa,
    required this.lossHa,
    required this.netChangeStartYear,
    required this.netChangeEndYear,
    this.netChangeYearlySeries = const [],
    required this.totalAlerts,
    required this.alertAgeBuckets,
    this.alertMonthlySeries = const [],
    this.medianAgeYears,
    this.yearsSinceLossMedian,
    required this.dbUpdatedAt,
    this.extent2020AreaHa,
    this.extentLower95Ha,
    this.extentUpper95Ha,
  });

  final AreaOfInterest aoi;
  final double extentAreaHa;
  final double extentDeltaPct;
  final int extentYear;
  final double? extent2020AreaHa;
  final double? extentLower95Ha;
  final double? extentUpper95Ha;
  final double netChangeHa;
  final double? netChangePct;
  final double gainHa;
  final double lossHa;
  final int netChangeStartYear;
  final int netChangeEndYear;
  final List<NetChangeYearlyPoint> netChangeYearlySeries;
  final int totalAlerts;
  final List<int> alertAgeBuckets;
  final List<AlertMonthlyPoint> alertMonthlySeries;
  final double? medianAgeYears;
  final double? yearsSinceLossMedian;
  final String dbUpdatedAt;

  double get gainRatio {
    final total = gainHa.abs() + lossHa.abs();
    if (total <= 0) return 0.5;
    return (gainHa.abs() / total).clamp(0.05, 0.95);
  }

  String get formattedExtent =>
      '${_formatNumber(extentAreaHa, decimals: 0)} ha';

  String? get formattedExtentCi {
    if (extentLower95Ha == null || extentUpper95Ha == null) return null;
    return '95% CI: ${_formatNumber(extentLower95Ha!, decimals: 0)}–${_formatNumber(extentUpper95Ha!, decimals: 0)} ha';
  }

  String? get formattedExtentLower95 => extentLower95Ha != null
      ? '${_formatNumber(extentLower95Ha!, decimals: 0)} ha'
      : null;

  String? get formattedExtentUpper95 => extentUpper95Ha != null
      ? '${_formatNumber(extentUpper95Ha!, decimals: 0)} ha'
      : null;

  String get formattedExtentDeltaVs1985 {
    if (extentYear == 1985) return '1985 baseline';
    final sign = extentDeltaPct >= 0 ? '+' : '';
    return '$sign${extentDeltaPct.toStringAsFixed(2)}% vs 1985';
  }

  String get formattedExtent2020 => extent2020AreaHa != null
      ? '${_formatNumber(extent2020AreaHa!, decimals: 0)} ha'
      : '10m';

  String get formattedNetChange =>
      '${netChangeHa >= 0 ? '+' : ''}${_formatNumber(netChangeHa, decimals: 1)} ha';

  String get formattedNetChangePct {
    final pct = netChangePct;
    if (pct == null || !pct.isFinite) return '—';
    final rounded = double.parse(pct.toStringAsFixed(2));
    if (rounded == 0) return '0.00%';
    final sign = rounded > 0 ? '+' : '';
    return '$sign${rounded.toStringAsFixed(2)}%';
  }

  String get formattedGain => '+${_formatNumber(gainHa.abs(), decimals: 1)} ha';

  String get formattedLoss => '-${_formatNumber(lossHa.abs(), decimals: 1)} ha';

  String get formattedMedianAge => medianAgeYears != null
      ? '${medianAgeYears!.toStringAsFixed(1)} yrs'
      : '—';

  String get formattedYearsSinceLoss => yearsSinceLossMedian != null
      ? '${yearsSinceLossMedian!.toStringAsFixed(1)} yrs'
      : '—';

  static String _formatNumber(double value, {required int decimals}) {
    final negative = value < 0;
    final fixed = value.abs().toStringAsFixed(decimals);
    final parts = fixed.split('.');
    final intPart = parts[0];
    final buf = StringBuffer();
    for (var i = 0; i < intPart.length; i++) {
      if (i > 0 && (intPart.length - i) % 3 == 0) {
        buf.write(',');
      }
      buf.write(intPart[i]);
    }
    final formatted = decimals > 0 && parts.length > 1
        ? '${buf.toString()}.${parts[1]}'
        : buf.toString();
    return negative ? '-$formatted' : formatted;
  }
}
