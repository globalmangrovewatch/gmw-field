import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:gmw_mobile/core/constants/gmw_aois.dart';
import 'package:gmw_mobile/core/models/geo_bbox.dart';
import 'package:gmw_mobile/features/map/utils/month_period.dart';
import 'package:gmw_mobile/features/stats/models/aoi_stats_snapshot.dart';

/// Geographic WGS84 coordinate pair (`lon`, `lat` in degrees).
typedef LonLat = ({double lon, double lat});

/// Source of a user-defined custom area.
enum CustomAreaSourceType {
  drawnPolygon('Drawn Polygon'),
  drawnBbox('Bounding Box'),
  geojson('GeoJSON'),
  kml('KML'),
  kmz('KMZ'),
  gpkg('GeoPackage'),
  shapefileZip('Shapefile');

  const CustomAreaSourceType(this.label);

  final String label;

  static CustomAreaSourceType fromName(String? value) {
    for (final t in CustomAreaSourceType.values) {
      if (t.name == value) return t;
    }
    return CustomAreaSourceType.geojson;
  }
}

/// Ensures a polygon ring has at least 4 vertices and closes back to index 0.
List<LonLat> normalizeClosedRing(List<LonLat> raw) {
  if (raw.isEmpty) return const [];
  final out = List<LonLat>.from(raw);
  final first = out.first;
  final last = out.last;
  if (first.lon != last.lon || first.lat != last.lat) {
    out.add(first);
  }
  return out;
}

/// Single polygon with one [exterior] ring and zero or more interior [holes].
@immutable
class GeoPolygonRings {
  GeoPolygonRings({
    required List<LonLat> exterior,
    List<List<LonLat>> holes = const [],
  }) : exterior = List.unmodifiable(normalizeClosedRing(exterior)),
       holes = List.unmodifiable([
         for (final h in holes)
           if (h.length >= 3) List<LonLat>.unmodifiable(normalizeClosedRing(h)),
       ]);

  final List<LonLat> exterior;
  final List<List<LonLat>> holes;

  bool get isValid => exterior.length >= 4;

  double get areaKm2 {
    if (!isValid) return 0.0;
    var area = _sphericalRingAreaKm2(exterior);
    for (final hole in holes) {
      area -= _sphericalRingAreaKm2(hole);
    }
    return math.max(0.0, area);
  }

  bool containsPoint(double lon, double lat) {
    if (!isValid) return false;
    if (!_pointInRing(lon, lat, exterior)) return false;
    for (final hole in holes) {
      if (_pointInRing(lon, lat, hole)) return false;
    }
    return true;
  }

  List<List<List<double>>> toGeoJsonCoordinates() => [
    [
      for (final pt in exterior) [pt.lon, pt.lat],
    ],
    for (final hole in holes)
      [
        for (final pt in hole) [pt.lon, pt.lat],
      ],
  ];

  Map<String, Object?> toJson() => {
    'exterior': [
      for (final pt in exterior) [pt.lon, pt.lat],
    ],
    'holes': [
      for (final hole in holes)
        [
          for (final pt in hole) [pt.lon, pt.lat],
        ],
    ],
  };

  factory GeoPolygonRings.fromJson(Map<String, Object?> json) {
    List<LonLat> parseRing(List<Object?> raw) => [
      for (final item in raw)
        if (item is List<Object?> && item.length >= 2)
          (
            lon: (item[0]! as num).toDouble(),
            lat: (item[1]! as num).toDouble(),
          ),
    ];

    final extRaw = json['exterior'] as List<Object?>? ?? const [];
    final holesRaw = json['holes'] as List<Object?>? ?? const [];
    return GeoPolygonRings(
      exterior: parseRing(extRaw),
      holes: [
        for (final h in holesRaw)
          if (h is List<Object?>) parseRing(h),
      ],
    );
  }
}

/// WGS84 MultiPolygon geometry used by Custom Area drawing, upload & analysis.
@immutable
class GeoMultiPolygon {
  GeoMultiPolygon({required List<GeoPolygonRings> polygons})
    : polygons = List.unmodifiable(polygons.where((p) => p.isValid));

  factory GeoMultiPolygon.fromBbox(GeoBbox bbox) {
    return GeoMultiPolygon(
      polygons: [
        GeoPolygonRings(
          exterior: [
            (lon: bbox.west, lat: bbox.south),
            (lon: bbox.east, lat: bbox.south),
            (lon: bbox.east, lat: bbox.north),
            (lon: bbox.west, lat: bbox.north),
            (lon: bbox.west, lat: bbox.south),
          ],
        ),
      ],
    );
  }

  static const double gmwMinLon = -180.0;
  static const double gmwMaxLon = 180.0;
  static const double gmwMinLat = -39.0;
  static const double gmwMaxLat = 35.0;

  final List<GeoPolygonRings> polygons;

  bool get isEmpty => polygons.isEmpty;
  bool get isNotEmpty => polygons.isNotEmpty;

  GeoBbox get bbox {
    assert(polygons.isNotEmpty, 'Cannot compute bbox of empty GeoMultiPolygon');
    var minLon = double.infinity;
    var minLat = double.infinity;
    var maxLon = double.negativeInfinity;
    var maxLat = double.negativeInfinity;
    for (final poly in polygons) {
      for (final pt in poly.exterior) {
        if (pt.lon < minLon) minLon = pt.lon;
        if (pt.lat < minLat) minLat = pt.lat;
        if (pt.lon > maxLon) maxLon = pt.lon;
        if (pt.lat > maxLat) maxLat = pt.lat;
      }
    }
    return GeoBbox(west: minLon, south: minLat, east: maxLon, north: maxLat);
  }

  double get areaKm2 {
    var total = 0.0;
    for (final poly in polygons) {
      total += poly.areaKm2;
    }
    return total;
  }

  bool overlapsGmwLatRange() {
    if (isEmpty) return false;
    final b = bbox;
    return b.north >= gmwMinLat &&
        b.south <= gmwMaxLat &&
        b.east >= gmwMinLon &&
        b.west <= gmwMaxLon;
  }

  bool containsPoint(double lon, double lat) {
    if (isEmpty) return false;
    final b = bbox;
    if (lon < b.west || lon > b.east || lat < b.south || lat > b.north) {
      return false;
    }
    for (final poly in polygons) {
      if (poly.containsPoint(lon, lat)) return true;
    }
    return false;
  }

  Map<String, Object?> toFeatureCollection({String? name}) => {
    'type': 'FeatureCollection',
    'features': [
      if (isNotEmpty)
        {
          'type': 'Feature',
          'properties': {'name': ?name},
          'geometry': {
            'type': 'MultiPolygon',
            'coordinates': [
              for (final poly in polygons) poly.toGeoJsonCoordinates(),
            ],
          },
        },
    ],
  };

  Map<String, Object?> toJson() => {
    'polygons': [for (final poly in polygons) poly.toJson()],
  };

  factory GeoMultiPolygon.fromJson(Map<String, Object?> json) {
    final rawPolys = json['polygons'] as List<Object?>? ?? const [];
    return GeoMultiPolygon(
      polygons: [
        for (final p in rawPolys)
          if (p is Map<String, Object?>) GeoPolygonRings.fromJson(p),
      ],
    );
  }
}

/// Monthly aggregated disturbance alerts inside a custom area.
@immutable
class CustomAreaAlertMonth {
  const CustomAreaAlertMonth({
    required this.year,
    required this.month,
    required this.totalAlerts,
    required this.ageGt24m,
    required this.age12To24m,
    required this.age6To12m,
    required this.age3To6m,
    required this.ageLt3m,
  });

  final int year;
  final int month;
  final int totalAlerts;
  final int ageGt24m;
  final int age12To24m;
  final int age6To12m;
  final int age3To6m;
  final int ageLt3m;

  Map<String, Object?> toJson() => {
    'y': year,
    'm': month,
    't': totalAlerts,
    'a0': ageGt24m,
    'a1': age12To24m,
    'a2': age6To12m,
    'a3': age3To6m,
    'a4': ageLt3m,
  };

  factory CustomAreaAlertMonth.fromJson(Map<String, Object?> json) {
    return CustomAreaAlertMonth(
      year: (json['y']! as num).toInt(),
      month: (json['m']! as num).toInt(),
      totalAlerts: (json['t']! as num).toInt(),
      ageGt24m: (json['a0'] as num?)?.toInt() ?? 0,
      age12To24m: (json['a1'] as num?)?.toInt() ?? 0,
      age6To12m: (json['a2'] as num?)?.toInt() ?? 0,
      age3To6m: (json['a3'] as num?)?.toInt() ?? 0,
      ageLt3m: (json['a4'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Precomputed client-side Zarr v3 + Alerts analysis payload stored with each
/// saved [CustomArea] so changing Start/End Year is instant with zero re-fetch.
@immutable
class CustomAreaAnalysisData {
  CustomAreaAnalysisData({
    required List<double> annualExtentHa,
    required List<double> gainMatrixHa,
    required List<double> lossMatrixHa,
    required List<CustomAreaAlertMonth> monthlyAlerts,
    required this.analyzedAtIso,
  }) : assert(annualExtentHa.length == numYears),
       assert(gainMatrixHa.length == numYears * numYears),
       assert(lossMatrixHa.length == numYears * numYears),
       annualExtentHa = List.unmodifiable(annualExtentHa),
       gainMatrixHa = List.unmodifiable(gainMatrixHa),
       lossMatrixHa = List.unmodifiable(lossMatrixHa),
       monthlyAlerts = List.unmodifiable(monthlyAlerts);

  static const int baseYear = 1985;
  static const int endYear = 2025;
  static const int numYears = 41;

  /// Length 41 (`annualExtentHa[year - 1985]`).
  final List<double> annualExtentHa;

  /// Flattened `41 x 41` gross gain matrix in ha (`>= 0`).
  final List<double> gainMatrixHa;

  /// Flattened `41 x 41` gross loss matrix in ha (`<= 0`).
  final List<double> lossMatrixHa;

  final List<CustomAreaAlertMonth> monthlyAlerts;
  final String analyzedAtIso;

  /// Builds an [AoiStatsSnapshot] for the requested interactive periods.
  AoiStatsSnapshot toStatsSnapshot({
    required AreaOfInterest aoi,
    required int extentYear,
    required int netChangeStartYear,
    required int netChangeEndYear,
    required String alertRefMonth,
    required String alertTargetMonth,
  }) {
    final safeExtentYear = extentYear.clamp(baseYear, endYear);
    final extentHa = annualExtentHa[safeExtentYear - baseYear];
    final extent1985 = annualExtentHa[0];
    final deltaPct = extent1985 > 0
        ? ((extentHa - extent1985) / extent1985) * 100.0
        : 0.0;

    final startY = netChangeStartYear.clamp(baseYear, endYear - 1);
    final endY = netChangeEndYear.clamp(startY + 1, endYear);
    final sIdx = startY - baseYear;
    final eIdx = endY - baseYear;

    final gainHa = gainMatrixHa[sIdx * numYears + eIdx];
    final lossHa = lossMatrixHa[sIdx * numYears + eIdx];
    final netChangeHa = gainHa + lossHa;
    final startExtent = annualExtentHa[sIdx];
    final netChangePct = startExtent > 0
        ? (netChangeHa / startExtent) * 100.0
        : null;

    final yearlySeries = <NetChangeYearlyPoint>[
      NetChangeYearlyPoint(
        year: startY,
        annualGainHa: 0.0,
        annualLossHa: 0.0,
        cumulativeNetHa: 0.0,
      ),
    ];
    for (var y = startY + 1; y <= endY; y++) {
      final prevIdx = (y - 1) - baseYear;
      final currIdx = y - baseYear;
      final annualGain = gainMatrixHa[prevIdx * numYears + currIdx];
      final annualLoss = lossMatrixHa[prevIdx * numYears + currIdx];
      final cumulativeNet =
          gainMatrixHa[sIdx * numYears + currIdx] +
          lossMatrixHa[sIdx * numYears + currIdx];
      yearlySeries.add(
        NetChangeYearlyPoint(
          year: y,
          annualGainHa: annualGain,
          annualLossHa: annualLoss,
          cumulativeNetHa: cumulativeNet,
        ),
      );
    }

    final startMonth =
        MonthYear.tryParseLabel(alertRefMonth) ?? const MonthYear(2019, 1);
    final endMonth =
        MonthYear.tryParseLabel(alertTargetMonth) ?? const MonthYear(2026, 10);

    var totalAlerts = 0;
    var gt24 = 0;
    var b12to24 = 0;
    var b6to12 = 0;
    var b3to6 = 0;
    var lt3 = 0;
    final monthlySeries = <AlertMonthlyPoint>[];

    for (final m in monthlyAlerts) {
      final my = MonthYear(m.year, m.month);
      if (my.compareTo(startMonth) < 0 || my.compareTo(endMonth) > 0) continue;
      totalAlerts += m.totalAlerts;
      gt24 += m.ageGt24m;
      b12to24 += m.age12To24m;
      b6to12 += m.age6To12m;
      b3to6 += m.age3To6m;
      lt3 += m.ageLt3m;
      monthlySeries.add(
        AlertMonthlyPoint(
          year: m.year,
          month: m.month,
          count: m.totalAlerts,
          monthsSinceSnapshot: math.max(0, endMonth.monthsBetween(my)),
        ),
      );
    }

    return AoiStatsSnapshot(
      aoi: aoi,
      extentAreaHa: extentHa,
      extentDeltaPct: deltaPct,
      extentYear: safeExtentYear,
      netChangeHa: netChangeHa,
      netChangePct: netChangePct,
      gainHa: gainHa,
      lossHa: lossHa,
      netChangeStartYear: startY,
      netChangeEndYear: endY,
      netChangeYearlySeries: yearlySeries,
      totalAlerts: totalAlerts,
      alertAgeBuckets: [gt24, b12to24, b6to12, b3to6, lt3],
      alertMonthlySeries: monthlySeries,
      dbUpdatedAt: analyzedAtIso,
      extentLower95Ha: null,
      extentUpper95Ha: null,
    );
  }

  Map<String, Object?> toJson() => {
    'annualExtentHa': annualExtentHa,
    'gainMatrixHa': gainMatrixHa,
    'lossMatrixHa': lossMatrixHa,
    'monthlyAlerts': [for (final m in monthlyAlerts) m.toJson()],
    'analyzedAtIso': analyzedAtIso,
  };

  factory CustomAreaAnalysisData.fromJson(Map<String, Object?> json) {
    List<double> readDoubles(String key, int expectedLen) {
      final raw = json[key] as List<Object?>? ?? const [];
      if (raw.length != expectedLen) {
        return List<double>.filled(expectedLen, 0.0);
      }
      return [for (final v in raw) (v as num?)?.toDouble() ?? 0.0];
    }

    final rawAlerts = json['monthlyAlerts'] as List<Object?>? ?? const [];
    return CustomAreaAnalysisData(
      annualExtentHa: readDoubles('annualExtentHa', numYears),
      gainMatrixHa: readDoubles('gainMatrixHa', numYears * numYears),
      lossMatrixHa: readDoubles('lossMatrixHa', numYears * numYears),
      monthlyAlerts: [
        for (final a in rawAlerts)
          if (a is Map<String, Object?>) CustomAreaAlertMonth.fromJson(a),
      ],
      analyzedAtIso: json['analyzedAtIso'] as String? ?? '',
    );
  }
}

/// Saved user-defined custom area with cached Zarr v3 + Alerts statistics.
@immutable
class CustomArea {
  const CustomArea({
    required this.id,
    required this.name,
    required this.sourceType,
    required this.geometry,
    required this.createdAtIso,
    required this.analysis,
  });

  final String id;
  final String name;
  final CustomAreaSourceType sourceType;
  final GeoMultiPolygon geometry;
  final String createdAtIso;
  final CustomAreaAnalysisData analysis;

  double get areaKm2 => geometry.areaKm2;

  GeoBbox get bbox => geometry.bbox;

  CustomArea copyWith({String? name, CustomAreaAnalysisData? analysis}) {
    return CustomArea(
      id: id,
      name: name ?? this.name,
      sourceType: sourceType,
      geometry: geometry,
      createdAtIso: createdAtIso,
      analysis: analysis ?? this.analysis,
    );
  }

  AreaOfInterest toAreaOfInterest() {
    final b = bbox;
    final centerLon = (b.west + b.east) / 2.0;
    final centerLat = (b.south + b.north) / 2.0;
    final extent2025 = analysis.annualExtentHa[40];
    final extentLabel = '${_formatIntHa(extent2025)} ha';
    final safeLat = centerLat.abs() < 0.00005 ? 0.0 : centerLat;
    final safeLon = centerLon.abs() < 0.00005 ? 0.0 : centerLon;

    return AreaOfInterest(
      id: id,
      name: name,
      category: 'Custom Area',
      coordinatesLabel:
          '${safeLat.toStringAsFixed(4)}, ${safeLon.toStringAsFixed(4)}',
      lon: centerLon,
      lat: centerLat,
      minLon: b.west,
      minLat: b.south,
      maxLon: b.east,
      maxLat: b.north,
      mangroveMinLon: b.west,
      mangroveMinLat: b.south,
      mangroveMaxLon: b.east,
      mangroveMaxLat: b.north,
      defaultZoom: 11.0,
      extentLabel: extentLabel,
      extentDeltaLabel: '',
      recentAlerts: analysis.monthlyAlerts.fold<int>(
        0,
        (sum, m) => sum + m.totalAlerts,
      ),
      netChangeLabel: '—',
      gainLabel: '—',
      lossLabel: '—',
      gainRatio: 0.5,
      alertAgeBuckets: const [0, 0, 0, 0, 0],
      biodiversitySubtitle:
          '${sourceType.label} · ${areaKm2.toStringAsFixed(1)} km²',
      speciesCount: 0,
      isCachedOffline: true,
      isCustom: true,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'sourceType': sourceType.name,
    'geometry': geometry.toJson(),
    'createdAtIso': createdAtIso,
    'analysis': analysis.toJson(),
  };

  factory CustomArea.fromJson(Map<String, Object?> json) {
    final geomJson = json['geometry'] as Map<String, Object?>?;
    final analysisJson = json['analysis'] as Map<String, Object?>?;
    if (geomJson == null || analysisJson == null) {
      throw const FormatException('CustomArea missing geometry or analysis');
    }
    return CustomArea(
      id: json['id']! as String,
      name: json['name'] as String? ?? 'Custom Area',
      sourceType: CustomAreaSourceType.fromName(json['sourceType'] as String?),
      geometry: GeoMultiPolygon.fromJson(geomJson),
      createdAtIso: json['createdAtIso'] as String? ?? '',
      analysis: CustomAreaAnalysisData.fromJson(analysisJson),
    );
  }
}

/// Formats a numeric area in hectares with comma thousands separators.
String _formatIntHa(double value) {
  final rounded = value.round().abs();
  final s = rounded.toString();
  final buf = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
    buf.write(s[i]);
  }
  return value.round() < 0 ? '-${buf.toString()}' : buf.toString();
}

/// Spherical polygon area via Chamberlain–Duquette excess formula in km².
double _sphericalRingAreaKm2(List<LonLat> ring) {
  if (ring.length < 4) return 0.0;
  const earthRadiusKm = 6371.0088;
  const degToRad = math.pi / 180.0;
  final n = ring.length - 1;
  var total = 0.0;
  for (var i = 0; i < n; i++) {
    final p1 = ring[i];
    final p2 = ring[(i + 1) % n];
    final p3 = ring[(i + 2) % n];
    total += (p3.lon - p1.lon) * degToRad * math.sin(p2.lat * degToRad);
  }
  return (total.abs() * earthRadiusKm * earthRadiusKm) / 2.0;
}

/// Ray-casting even-odd point-in-ring test.
bool _pointInRing(double lon, double lat, List<LonLat> ring) {
  var inside = false;
  for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    final xi = ring[i].lon;
    final yi = ring[i].lat;
    final xj = ring[j].lon;
    final yj = ring[j].lat;
    final intersects =
        ((yi > lat) != (yj > lat)) &&
        (lon < (xj - xi) * (lat - yi) / (yj - yi) + xi);
    if (intersects) inside = !inside;
  }
  return inside;
}
