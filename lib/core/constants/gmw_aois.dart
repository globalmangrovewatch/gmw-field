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
      id: json['id'] as String? ?? gmwDefaultBangladeshAoi.id,
      name: json['name'] as String? ?? gmwDefaultBangladeshAoi.name,
      category: json['category'] as String? ?? 'Country',
      coordinatesLabel: json['coordinatesLabel'] as String? ?? '',
      lon: (json['lon'] as num?)?.toDouble() ?? gmwDefaultBangladeshAoi.lon,
      lat: (json['lat'] as num?)?.toDouble() ?? gmwDefaultBangladeshAoi.lat,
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
          gmwDefaultBangladeshAoi.defaultZoom,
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

/// Default startup country AOI (matches the `BGD` row in `gmw_stats.sqlite`).
const AreaOfInterest gmwDefaultBangladeshAoi = AreaOfInterest(
  id: 'BGD',
  name: 'Bangladesh',
  category: 'Country',
  coordinatesLabel: '22.10°N, 89.80°E',
  lon: 89.8,
  lat: 22.1,
  minLon: 88.8,
  minLat: 20.7,
  maxLon: 92.4,
  maxLat: 23.0,
  mangroveMinLon: 88.9873,
  mangroveMinLat: 20.5907,
  mangroveMaxLon: 92.3363,
  mangroveMaxLat: 22.8041,
  defaultZoom: 7.5,
  extentLabel: '428,101 ha',
  extentDeltaLabel: '',
  recentAlerts: 0,
  netChangeLabel: '—',
  gainLabel: '—',
  lossLabel: '—',
  gainRatio: 0.5,
  alertAgeBuckets: [0, 0, 0, 0, 0],
  biodiversitySubtitle: 'National Synthesis · GMW v4.1.12',
  speciesCount: 24,
  isCachedOffline: false,
);

/// Phase 1 sample Areas of Interest matching the Global Mangrove Watch Stitch designs.
const List<AreaOfInterest> gmwSampleAois = [
  gmwDefaultBangladeshAoi,
  AreaOfInterest(
    id: 'sundarbans',
    name: 'Sundarbans Delta',
    category: 'Protected Area',
    coordinatesLabel: '21.94°N, 89.18°E',
    lon: 89.18,
    lat: 21.94,
    defaultZoom: 10.5,
    extentLabel: '14,280 ha',
    extentDeltaLabel: '+1.2% vs 2020',
    recentAlerts: 14,
    netChangeLabel: '+168.4 ha',
    gainLabel: '+412.0 ha',
    lossLabel: '-243.6 ha',
    gainRatio: 0.63,
    alertAgeBuckets: [4, 3, 4, 2, 1],
    biodiversitySubtitle: 'UNESCO Protected · 4 threatened species',
    speciesCount: 24,
    isCachedOffline: true,
  ),
  AreaOfInterest(
    id: 'bhitarkanika',
    name: 'Bhitarkanika Estuary',
    category: 'Protected Area',
    coordinatesLabel: '20.71°N, 86.94°E',
    lon: 86.94,
    lat: 20.71,
    defaultZoom: 10.5,
    extentLabel: '19,840 ha',
    extentDeltaLabel: '+0.8% vs 2020',
    recentAlerts: 6,
    netChangeLabel: '+94.2 ha',
    gainLabel: '+188.5 ha',
    lossLabel: '-94.3 ha',
    gainRatio: 0.67,
    alertAgeBuckets: [2, 1, 2, 1, 0],
    biodiversitySubtitle: 'Ramsar Wetland · 3 threatened species',
    speciesCount: 21,
    isCachedOffline: true,
  ),
  AreaOfInterest(
    id: 'mekong',
    name: 'Mekong Delta — Ca Mau',
    category: 'Protected Area',
    coordinatesLabel: '8.68°N, 104.88°E',
    lon: 104.88,
    lat: 8.68,
    defaultZoom: 10.0,
    extentLabel: '63,420 ha',
    extentDeltaLabel: '-0.6% vs 2020',
    recentAlerts: 21,
    netChangeLabel: '-112.0 ha',
    gainLabel: '+210.0 ha',
    lossLabel: '-322.0 ha',
    gainRatio: 0.39,
    alertAgeBuckets: [6, 5, 5, 3, 2],
    biodiversitySubtitle: 'Biosphere Reserve · 5 threatened species',
    speciesCount: 28,
    isCachedOffline: true,
  ),
  AreaOfInterest(
    id: 'indonesia',
    name: 'Indonesia',
    category: 'Country',
    coordinatesLabel: '1.25°S, 113.92°E · National',
    lon: 113.92,
    lat: -1.25,
    defaultZoom: 5.0,
    extentLabel: '2,943,120 ha',
    extentDeltaLabel: '-1.4% vs 2020',
    recentAlerts: 312,
    netChangeLabel: '-4,210 ha',
    gainLabel: '+12,480 ha',
    lossLabel: '-16,690 ha',
    gainRatio: 0.43,
    alertAgeBuckets: [92, 74, 68, 49, 29],
    biodiversitySubtitle: 'National Synthesis · 48 mangrove species',
    speciesCount: 48,
    isCachedOffline: false,
  ),
  AreaOfInterest(
    id: 'myanmar',
    name: 'Myanmar',
    category: 'Country',
    coordinatesLabel: '16.84°N, 96.17°E · National',
    lon: 96.17,
    lat: 16.84,
    defaultZoom: 6.0,
    extentLabel: '492,650 ha',
    extentDeltaLabel: '-2.1% vs 2020',
    recentAlerts: 89,
    netChangeLabel: '-1,420 ha',
    gainLabel: '+2,810 ha',
    lossLabel: '-4,230 ha',
    gainRatio: 0.40,
    alertAgeBuckets: [28, 22, 19, 12, 8],
    biodiversitySubtitle: 'National Synthesis · 34 mangrove species',
    speciesCount: 34,
    isCachedOffline: false,
  ),
];
