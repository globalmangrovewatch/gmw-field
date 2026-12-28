import 'dart:math' as math;

import 'package:gmw_mobile/core/models/geo_bbox.dart';
import 'package:gmw_mobile/features/custom_area/models/custom_area.dart';
import 'package:gmw_mobile/features/custom_area/services/mvt_decoder.dart';
import 'package:gmw_mobile/features/custom_area/services/pmtiles_http_reader.dart';
import 'package:gmw_mobile/features/custom_area/services/zarr_extent_analyzer.dart';
import 'package:http/http.dart' as http;

/// 100% client-side analyzer for `gmw_disturbance_alerts.pmtiles`.
///
/// Uses [PmTilesHttpReader] + [MvtDecoder] (zero `dart:io`) at the archive's
/// `maxZoom` (`z = 14`), excluding buffer points so alerts are never
/// double-counted across adjacent tiles.
class AlertsPmTilesAnalyzer {
  AlertsPmTilesAnalyzer({
    this.pmTilesUrl = defaultAlertsPmTilesUrl,
    http.Client? httpClient,
  }) : _reader = PmTilesHttpReader(url: pmTilesUrl, httpClient: httpClient);

  static const String defaultAlertsPmTilesUrl =
      'https://gmw-portolan-sdi.s3.us-west-2.amazonaws.com/PortolanData/gmw-disturbance-alerts/gmw_disturbance_alerts.pmtiles';
  static const String layerName = 'gmw_disturbance_alerts';
  static const int _maxConcurrentFetches = 4;

  final String pmTilesUrl;
  final PmTilesHttpReader _reader;

  void dispose() => _reader.dispose();

  /// Fetches alerts tiles intersecting [geometry] and aggregates monthly counts
  /// using the exact `+2 hours` UTC adjustment matching `build_gmw_stats_db.py`.
  Future<List<CustomAreaAlertMonth>> analyze({
    required GeoMultiPolygon geometry,
    CancellationToken? cancelToken,
    AnalysisProgressCallback? onProgress,
  }) async {
    if (geometry.isEmpty) return const [];
    final header = await _reader.getHeader();
    final zoom = header.maxZoom;
    final coords = _bboxToTileCoordsAtZoom(geometry.bbox, zoom);

    onProgress?.call(0, coords.length, 'Checking disturbance alerts…');

    // Filter to existing tiles via cached PMTiles directory lookups.
    final existing = <({int z, int x, int y})>[];
    for (final c in coords) {
      if (cancelToken?.isCancelled ?? false) {
        throw const AnalysisCancelledException();
      }
      final loc = await _reader.lookupTile(c.z, c.x, c.y);
      if (loc != null && loc.length > 0) {
        existing.add(c);
      }
    }

    if (existing.isEmpty) return const [];

    final buckets = <(int, int), AlertMonthBucket>{};
    var done = 0;
    onProgress?.call(
      0,
      existing.length,
      'Analyzing disturbance alerts… 0/${existing.length}',
    );

    var index = 0;
    Future<void> worker() async {
      while (true) {
        if (cancelToken?.isCancelled ?? false) return;
        if (index >= existing.length) return;
        final c = existing[index++];
        final tileBytes = await _reader.fetchTileBytes(c.z, c.x, c.y);
        if (tileBytes != null && tileBytes.isNotEmpty) {
          final points = MvtDecoder.decodePointFeatures(
            bytes: tileBytes,
            z: c.z,
            x: c.x,
            y: c.y,
            layerName: layerName,
          );
          for (final pt in points) {
            if (!geometry.containsPoint(pt.lon, pt.lat)) continue;
            accumulateAlertFeature(pt.properties, buckets);
          }
        }
        done++;
        onProgress?.call(
          done,
          existing.length,
          'Analyzing disturbance alerts… $done/${existing.length}',
        );
      }
    }

    final workerCount = math.min(_maxConcurrentFetches, existing.length);
    await Future.wait([for (var i = 0; i < workerCount; i++) worker()]);

    if (cancelToken?.isCancelled ?? false) {
      throw const AnalysisCancelledException();
    }

    final keys = buckets.keys.toList()
      ..sort((a, b) {
        final yc = a.$1.compareTo(b.$1);
        return yc != 0 ? yc : a.$2.compareTo(b.$2);
      });

    return [
      for (final key in keys)
        CustomAreaAlertMonth(
          year: key.$1,
          month: key.$2,
          totalAlerts: buckets[key]!.total,
          ageGt24m: buckets[key]!.gt24,
          age12To24m: buckets[key]!.b12to24,
          age6To12m: buckets[key]!.b6to12,
          age3To6m: buckets[key]!.b3to6,
          ageLt3m: buckets[key]!.lt3,
        ),
    ];
  }

  /// Parses an alert feature's properties using the `+2 hours` UTC offset
  /// matching `tool/build_gmw_stats_db.py` and increments its monthly bucket.
  static void accumulateAlertFeature(
    Map<String, Object?> properties,
    Map<(int, int), AlertMonthBucket> buckets,
  ) {
    final rawDate = properties['first_obs_date'] as String?;
    int? year;
    int? month;

    if (rawDate != null && rawDate.isNotEmpty) {
      final parsed = DateTime.tryParse(rawDate);
      if (parsed != null) {
        final adj = parsed.toUtc().add(const Duration(hours: 2));
        year = adj.year;
        month = adj.month;
      }
    }

    if (year == null || month == null) {
      final obsYear = (properties['first_obs_year'] as num?)?.toInt();
      if (obsYear == null) return;
      year = obsYear;
      month = 1;
    }

    final monthsSince =
        (properties['months_since_alert'] as num?)?.toInt() ?? 0;
    final bucket = buckets.putIfAbsent((year, month), AlertMonthBucket.new);
    bucket.total++;
    if (monthsSince >= 25) {
      bucket.gt24++;
    } else if (monthsSince >= 12) {
      bucket.b12to24++;
    } else if (monthsSince >= 6) {
      bucket.b6to12++;
    } else if (monthsSince >= 3) {
      bucket.b3to6++;
    } else {
      bucket.lt3++;
    }
  }

  /// Public helper for unit tests converting a list of properties directly.
  static List<CustomAreaAlertMonth> aggregateAlertProperties(
    Iterable<Map<String, Object?>> features,
  ) {
    final buckets = <(int, int), AlertMonthBucket>{};
    for (final props in features) {
      accumulateAlertFeature(props, buckets);
    }
    final keys = buckets.keys.toList()
      ..sort((a, b) {
        final yc = a.$1.compareTo(b.$1);
        return yc != 0 ? yc : a.$2.compareTo(b.$2);
      });
    return [
      for (final key in keys)
        CustomAreaAlertMonth(
          year: key.$1,
          month: key.$2,
          totalAlerts: buckets[key]!.total,
          ageGt24m: buckets[key]!.gt24,
          age12To24m: buckets[key]!.b12to24,
          age6To12m: buckets[key]!.b6to12,
          age3To6m: buckets[key]!.b3to6,
          ageLt3m: buckets[key]!.lt3,
        ),
    ];
  }

  static List<({int z, int x, int y})> _bboxToTileCoordsAtZoom(
    GeoBbox bbox,
    int z,
  ) {
    final clampedSouth = bbox.south.clamp(-85.05112878, 85.05112878);
    final clampedNorth = bbox.north.clamp(-85.05112878, 85.05112878);
    final n = 1 << z;
    final minX = ((bbox.west + 180.0) / 360.0 * n).floor().clamp(0, n - 1);
    final maxX = ((bbox.east + 180.0) / 360.0 * n).floor().clamp(0, n - 1);
    final minY = _latToTileY(clampedNorth, n);
    final maxY = _latToTileY(clampedSouth, n);

    return [
      for (var x = minX; x <= maxX; x++)
        for (var y = minY; y <= maxY; y++) (z: z, x: x, y: y),
    ];
  }

  static int _latToTileY(double lat, int n) {
    final latRad = lat * math.pi / 180.0;
    final raw =
        ((1.0 - math.log(math.tan(latRad) + 1.0 / math.cos(latRad)) / math.pi) /
                2.0 *
                n)
            .floor();
    return raw.clamp(0, n - 1);
  }
}

/// Mutable monthly alert accumulator bucket.
class AlertMonthBucket {
  int total = 0;
  int gt24 = 0;
  int b12to24 = 0;
  int b6to12 = 0;
  int b3to6 = 0;
  int lt3 = 0;
}
