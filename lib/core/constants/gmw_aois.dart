import 'package:flutter/foundation.dart';

/// Represents a coastal mangrove Area of Interest (AOI) or country focus.
@immutable
class AreaOfInterest {
  const AreaOfInterest({
    required this.id,
    required this.name,
    required this.category,
    required this.coordinatesLabel,
    required this.lon,
    required this.lat,
    this.minLon,
    this.minLat,
    this.maxLon,
    this.maxLat,
    this.mangroveMinLon,
    this.mangroveMinLat,
    this.mangroveMaxLon,
    this.mangroveMaxLat,
    required this.defaultZoom,
    required this.extentLabel,
    required this.extentDeltaLabel,
    required this.recentAlerts,
    required this.netChangeLabel,
    required this.gainLabel,
    required this.lossLabel,
    required this.gainRatio,
    required this.alertAgeBuckets,
    required this.biodiversitySubtitle,
    required this.speciesCount,
    required this.isCachedOffline,
    this.isCustom = false,
  });

  final String id;
  final String name;
  final String category;
  final String coordinatesLabel;
  final double lon;
  final double lat;
  final double? minLon;
  final double? minLat;
  final double? maxLon;
  final double? maxLat;
  final double? mangroveMinLon;
  final double? mangroveMinLat;
  final double? mangroveMaxLon;
  final double? mangroveMaxLat;
  final double defaultZoom;

  double get west => minLon ?? (lon - 0.25);
  double get south => minLat ?? (lat - 0.20);
  double get east => maxLon ?? (lon + 0.25);
  double get north => maxLat ?? (lat + 0.20);

  bool get hasMangroveBbox =>
      mangroveMinLon != null &&
      mangroveMinLat != null &&
      mangroveMaxLon != null &&
      mangroveMaxLat != null;

  /// Bounding box used for camera navigation: prefers the 2025 coastal
  /// mangrove extent bbox when available, falling back to full-country bounds.
  ({double west, double south, double east, double north}) get navigationBbox =>
      hasMangroveBbox
      ? (
          west: mangroveMinLon!,
          south: mangroveMinLat!,
          east: mangroveMaxLon!,
          north: mangroveMaxLat!,
        )
      : (west: west, south: south, east: east, north: north);

  /// Center of [navigationBbox], handling antimeridian-crossing bboxes
  /// where `west > east` (RFC 7946).
  ({double lon, double lat}) get navigationCenter {
    final b = navigationBbox;
    final double centerLon;
    if (b.west > b.east) {
      final raw = (b.west + (b.east + 360.0)) / 2.0;
      centerLon = raw > 180.0 ? raw - 360.0 : raw;
    } else {
      centerLon = (b.west + b.east) / 2.0;
    }
    return (lon: centerLon, lat: (b.south + b.north) / 2.0);
  }

  final String extentLabel;
  final String extentDeltaLabel;
  final int recentAlerts;
  final String netChangeLabel;
  final String gainLabel;
  final String lossLabel;
  final double gainRatio;

  /// Counts for: `>24m`, `12-24`, `6-12`, `3-6m`, `<3m`.
  final List<int> alertAgeBuckets;
  final String biodiversitySubtitle;
  final int speciesCount;
  final bool isCachedOffline;
  final bool isCustom;

  bool get isGlobal => id == 'GLOBAL';

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'category': category,
    'coordinatesLabel': coordinatesLabel,
    'lon': lon,
    'lat': lat,
    'minLon': minLon,
    'minLat': minLat,
    'maxLon': maxLon,
    'maxLat': maxLat,
    'mangroveMinLon': mangroveMinLon,
    'mangroveMinLat': mangroveMinLat,
    'mangroveMaxLon': mangroveMaxLon,
    'mangroveMaxLat': mangroveMaxLat,
    'defaultZoom': defaultZoom,
    'extentLabel': extentLabel,
    'extentDeltaLabel': extentDeltaLabel,
    'recentAlerts': recentAlerts,
    'netChangeLabel': netChangeLabel,
    'gainLabel': gainLabel,
    'lossLabel': lossLabel,
    'gainRatio': gainRatio,
    'alertAgeBuckets': alertAgeBuckets,
    'biodiversitySubtitle': biodiversitySubtitle,
    'speciesCount': speciesCount,
    'isCachedOffline': isCachedOffline,
    'isCustom': isCustom,
  };

  factory AreaOfInterest.fromJson(Map<String, Object?> json) {
    final rawBuckets = json['alertAgeBuckets'] as List<Object?>? ?? const [];
    final parsedBuckets = [for (final v in rawBuckets) (v! as num).toInt()];
    return AreaOfInterest(
      id: json['id'] as String? ?? gmwDefaultGlobalAoi.id,
      name: json['name'] as String? ?? gmwDefaultGlobalAoi.name,
      category: json['category'] as String? ?? 'Country',
      coordinatesLabel: json['coordinatesLabel'] as String? ?? '',
      lon: (json['lon'] as num?)?.toDouble() ?? gmwDefaultGlobalAoi.lon,
      lat: (json['lat'] as num?)?.toDouble() ?? gmwDefaultGlobalAoi.lat,
      minLon: (json['minLon'] as num?)?.toDouble(),
      minLat: (json['minLat'] as num?)?.toDouble(),
      maxLon: (json['maxLon'] as num?)?.toDouble(),
      maxLat: (json['maxLat'] as num?)?.toDouble(),
      mangroveMinLon: (json['mangroveMinLon'] as num?)?.toDouble(),
      mangroveMinLat: (json['mangroveMinLat'] as num?)?.toDouble(),
      mangroveMaxLon: (json['mangroveMaxLon'] as num?)?.toDouble(),
      mangroveMaxLat: (json['mangroveMaxLat'] as num?)?.toDouble(),
      defaultZoom:
          (json['defaultZoom'] as num?)?.toDouble() ??
          gmwDefaultGlobalAoi.defaultZoom,
      extentLabel: json['extentLabel'] as String? ?? '—',
      extentDeltaLabel: json['extentDeltaLabel'] as String? ?? '',
      recentAlerts: (json['recentAlerts'] as num?)?.toInt() ?? 0,
      netChangeLabel: json['netChangeLabel'] as String? ?? '—',
      gainLabel: json['gainLabel'] as String? ?? '—',
      lossLabel: json['lossLabel'] as String? ?? '—',
      gainRatio: (json['gainRatio'] as num?)?.toDouble() ?? 0.5,
      alertAgeBuckets: parsedBuckets.length == 5
          ? parsedBuckets
          : const [0, 0, 0, 0, 0],
      biodiversitySubtitle: json['biodiversitySubtitle'] as String? ?? '',
      speciesCount: (json['speciesCount'] as num?)?.toInt() ?? 0,
      isCachedOffline: json['isCachedOffline'] as bool? ?? false,
      isCustom: json['isCustom'] as bool? ?? false,
    );
  }
}

/// Default first-launch AOI (matches the `GLOBAL` row in `gmw_stats.sqlite`).
const AreaOfInterest gmwDefaultGlobalAoi = AreaOfInterest(
  id: 'GLOBAL',
  name: 'Global',
  category: 'Global',
  coordinatesLabel: '0.0000, 15.0000',
  lon: 15.0,
  lat: 0.0,
  minLon: -180.0,
  minLat: -39.0,
  maxLon: 180.0,
  maxLat: 35.0,
  defaultZoom: 2.0,
  extentLabel: '14,728,364 ha',
  extentDeltaLabel: '',
  recentAlerts: 1078582,
  netChangeLabel: '+47,719 ha',
  gainLabel: '+2,034,021 ha',
  lossLabel: '-1,986,302 ha',
  gainRatio: 0.506,
  alertAgeBuckets: [0, 0, 0, 0, 0],
  biodiversitySubtitle: 'Global Synthesis · GMW v4.1.12',
  speciesCount: 0,
  isCachedOffline: false,
);

/// Minimal fallback AOI list used before `gmw_stats.sqlite` finishes loading.
const List<AreaOfInterest> gmwSampleAois = [gmwDefaultGlobalAoi];
