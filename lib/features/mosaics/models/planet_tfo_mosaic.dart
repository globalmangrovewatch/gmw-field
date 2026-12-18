import 'package:flutter/foundation.dart';
import 'package:gmw_mobile/features/map/utils/month_period.dart';

/// Metadata for a single visual RGB mosaic published by the Planet Tropical
/// Forest Observatory (TFO) Basemaps API.
///
/// Never stores the Planet API key — tile URLs are constructed at runtime from
/// [BasemapConfig.planetMosaicTileUrl].
@immutable
class PlanetTfoMosaic {
  const PlanetTfoMosaic({
    required this.name,
    required this.label,
    required this.firstAcquired,
    required this.lastAcquired,
    this.maxZoom = 15,
    this.isMonthly = true,
  });

  final String name;
  final String label;
  final String firstAcquired;
  final String lastAcquired;
  final int maxZoom;
  final bool isMonthly;

  static final RegExp _monthlyPattern = RegExp(
    r'^planet_medres_visual_(\d{4})-(\d{2})_mosaic$',
  );
  static final RegExp _biannualPattern = RegExp(
    r'^planet_medres_visual_(\d{4})-(\d{2})_(\d{4})-(\d{2})_mosaic$',
  );

  /// Parses a Planet Basemaps API mosaic object, returning `null` for non-visual
  /// (e.g., `_normalized_analytic_`) or unrecognized entries.
  static PlanetTfoMosaic? tryParseFromApi(Map<String, Object?> json) {
    final name = (json['name'] as String?)?.trim();
    if (name == null || !name.contains('_visual_')) return null;

    final firstAcquired = (json['first_acquired'] as String?) ?? '';
    final lastAcquired = (json['last_acquired'] as String?) ?? firstAcquired;
    final maxZoom = (json['level'] as num?)?.toInt() ?? 15;

    final monthlyMatch = _monthlyPattern.firstMatch(name);
    if (monthlyMatch != null) {
      final year = int.parse(monthlyMatch.group(1)!);
      final month = int.parse(monthlyMatch.group(2)!);
      if (month < 1 || month > 12) return null;
      return PlanetTfoMosaic(
        name: name,
        label: MonthYear(year, month).format(),
        firstAcquired: firstAcquired,
        lastAcquired: lastAcquired,
        maxZoom: maxZoom,
        isMonthly: true,
      );
    }

    final biannualMatch = _biannualPattern.firstMatch(name);
    if (biannualMatch != null) {
      final y1 = int.parse(biannualMatch.group(1)!);
      final m1 = int.parse(biannualMatch.group(2)!);
      final y2 = int.parse(biannualMatch.group(3)!);
      final m2 = int.parse(biannualMatch.group(4)!);
      if (m1 < 1 || m1 > 12 || m2 < 1 || m2 > 12) return null;
      return PlanetTfoMosaic(
        name: name,
        label: '${MonthYear(y1, m1).format()}–${MonthYear(y2, m2).format()}',
        firstAcquired: firstAcquired,
        lastAcquired: lastAcquired,
        maxZoom: maxZoom,
        isMonthly: false,
      );
    }

    return null;
  }

  /// Fallback converter from a monthly label (e.g. `'Nov 2026'`) to the
  /// canonical Planet TFO visual mosaic name when the live list hasn't loaded.
  static String? mosaicNameFromLabel(String? label) {
    final my = MonthYear.tryParseLabel(label);
    if (my == null) return null;
    final mm = my.month.toString().padLeft(2, '0');
    return 'planet_medres_visual_${my.year}-${mm}_mosaic';
  }

  Map<String, Object?> toJson() => {
    'name': name,
    'label': label,
    'firstAcquired': firstAcquired,
    'lastAcquired': lastAcquired,
    'maxZoom': maxZoom,
    'isMonthly': isMonthly,
  };

  factory PlanetTfoMosaic.fromJson(Map<String, Object?> json) {
    return PlanetTfoMosaic(
      name: json['name']! as String,
      label: json['label']! as String,
      firstAcquired: json['firstAcquired'] as String? ?? '',
      lastAcquired: json['lastAcquired'] as String? ?? '',
      maxZoom: (json['maxZoom'] as num?)?.toInt() ?? 15,
      isMonthly: json['isMonthly'] as bool? ?? true,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is PlanetTfoMosaic &&
            other.name == name &&
            other.label == label &&
            other.maxZoom == maxZoom);
  }

  @override
  int get hashCode => Object.hash(name, label, maxZoom);
}
