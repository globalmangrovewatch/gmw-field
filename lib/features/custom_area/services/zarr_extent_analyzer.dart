import 'dart:math' as math;
import 'dart:typed_data';

import 'package:gmw_mobile/core/models/geo_bbox.dart';
import 'package:gmw_mobile/features/custom_area/models/custom_area.dart';
import 'package:gmw_mobile/features/custom_area/services/zstd_decoder.dart';
import 'package:http/http.dart' as http;

/// Cooperative cancellation token shared across async chunk/tile fetches.
class CancellationToken {
  bool _cancelled = false;

  bool get isCancelled => _cancelled;

  void cancel() {
    _cancelled = true;
  }
}

/// Result returned by [ZarrExtentAnalyzer.analyze].
class ZarrAnalysisResult {
  const ZarrAnalysisResult({
    required this.annualExtentHa,
    required this.gainMatrixHa,
    required this.lossMatrixHa,
    required this.chunksProcessed,
  });

  final List<double> annualExtentHa;
  final List<double> gainMatrixHa;
  final List<double> lossMatrixHa;
  final int chunksProcessed;
}

/// Callback reporting analysis progress (`completed`, `total`, `phase`).
typedef AnalysisProgressCallback = void Function(
  int completed,
  int total,
  String phase,
);

/// 100% client-side HTTP Range analyzer for the verified S3 Zarr v3 sharded
/// GMW v4.1.12 annual mangrove extent datacube (`1985–2025`, 41 years).
///
/// Uses Web-safe `Uint32` pairs for all 64-bit shard index values (no
/// `ByteData.getUint64`, which is unsupported on `dart2js`).
class ZarrExtentAnalyzer {
  ZarrExtentAnalyzer({
    this.rootUrl = defaultZarrRootUrl,
    http.Client? httpClient,
    ZstdDecompressFn? zstdDecompress,
  }) : _httpClient = httpClient ?? http.Client(),
       _ownsClient = httpClient == null,
       _zstdDecompress = zstdDecompress ?? defaultZstdDecompress;

  static const String defaultZarrRootUrl =
      'https://gmw-portolan-sdi.s3.us-west-2.amazonaws.com/PortolanData/gmw-v4112-raster/gmw_v4112_ext.zarr';

  static const int numYears = 41;
  static const int totalHeight = 274614;
  static const int totalWidth = 1335960;
  static const int shardSize = 4096;
  static const int innerSize = 512;
  static const int innerPerShard = 8; // 4096 / 512
  static const int innerPixels = innerSize * innerSize; // 262,144
  static const int expectedChunkBytes = numYears * innerPixels; // 10,747,904
  static const int shardIndexBytes =
      innerPerShard * innerPerShard * 16 + 4; // 1028
  static const double originLon = -180.0;
  static const double originLat = 35.0;
  static const double pixelSizeDeg = 0.00026946914578280785;
  static const double earthRadiusMeters = 6371008.8;
  static const int _maxConcurrentFetches = 4;

  final String rootUrl;
  final http.Client _httpClient;
  final bool _ownsClient;
  final ZstdDecompressFn _zstdDecompress;

  void dispose() {
    if (_ownsClient) {
      _httpClient.close();
    }
  }

  /// Computes row-wise pixel area in hectares at [latDeg] using spherical
  /// latitude scaling (`cos(lat)`).
  static double pixelAreaHaAtLat(double latDeg) {
    const degToRad = math.pi / 180.0;
    const dLatRad = pixelSizeDeg * degToRad;
    const dLonRad = pixelSizeDeg * degToRad;
    const heightM = earthRadiusMeters * dLatRad;
    final widthM = earthRadiusMeters * math.cos(latDeg * degToRad) * dLonRad;
    return (heightM * widthM) / 10000.0;
  }

  /// Estimates the upper-bound number of `(41, 512, 512)` inner chunks whose
  /// geographic extent intersects [geometry]'s bbox.
  static int estimateMaxChunks(GeoMultiPolygon geometry) {
    if (geometry.isEmpty) return 0;
    final range = _bboxToPixelRange(geometry.bbox);
    if (range == null) return 0;
    final ixMin = range.x0 ~/ innerSize;
    final ixMax = range.x1 ~/ innerSize;
    final iyMin = range.y0 ~/ innerSize;
    final iyMax = range.y1 ~/ innerSize;
    return (ixMax - ixMin + 1) * (iyMax - iyMin + 1);
  }

  /// Computes all outer `(sy, sx)` shard indices intersecting [bbox].
  static List<({int sy, int sx})> computeIntersectingShards(GeoBbox bbox) {
    final range = _bboxToPixelRange(bbox);
    if (range == null) return const [];
    final sxMin = range.x0 ~/ shardSize;
    final sxMax = range.x1 ~/ shardSize;
    final syMin = range.y0 ~/ shardSize;
    final syMax = range.y1 ~/ shardSize;
    return [
      for (var sy = syMin; sy <= syMax; sy++)
        for (var sx = sxMin; sx <= sxMax; sx++) (sy: sy, sx: sx),
    ];
  }

  /// Parses the 1028-byte tail shard index of a Zarr v3 `sharding_indexed`
  /// shard (`64` little-endian `(uint64 offset, uint64 nbytes)` pairs + 4-byte
  /// CRC32C) using Web-safe `Uint32` pairs.
  static List<({int iy, int ix, int offset, int nbytes})> parseShardIndex(
    Uint8List indexBytes,
  ) {
    if (indexBytes.length < shardIndexBytes) {
      throw FormatException(
        'Zarr shard index shorter than $shardIndexBytes bytes (${indexBytes.length}).',
      );
    }
    final start = indexBytes.length - shardIndexBytes;
    final view = ByteData.sublistView(
      indexBytes,
      start,
      start + shardIndexBytes,
    );
    final entries = <({int iy, int ix, int offset, int nbytes})>[];

    for (var iy = 0; iy < innerPerShard; iy++) {
      for (var ix = 0; ix < innerPerShard; ix++) {
        final base = (iy * innerPerShard + ix) * 16;
        final offLo = view.getUint32(base, Endian.little);
        final offHi = view.getUint32(base + 4, Endian.little);
        final lenLo = view.getUint32(base + 8, Endian.little);
        final lenHi = view.getUint32(base + 12, Endian.little);

        if ((offLo == 0xFFFFFFFF && offHi == 0xFFFFFFFF) ||
            (lenLo == 0xFFFFFFFF && lenHi == 0xFFFFFFFF)) {
          continue;
        }
        final offset = offLo + offHi * 4294967296;
        final nbytes = lenLo + lenHi * 4294967296;
        if (nbytes > 0) {
          entries.add((iy: iy, ix: ix, offset: offset, nbytes: nbytes));
        }
      }
    }
    return entries;
  }

  /// Rasterizes [geometry] (with holes via even-odd scanline rule) onto a
  /// `chunkSize x chunkSize` binary mask (`1` = inside polygon, `0` = outside)
  /// evaluated at pixel centers.
  static Uint8List rasterizeChunkMask({
    required GeoMultiPolygon geometry,
    required int chunkGlobalY0,
    required int chunkGlobalX0,
    int chunkSize = innerSize,
  }) {
    final mask = Uint8List(chunkSize * chunkSize);
    if (geometry.isEmpty) return mask;

    final chunkWest = originLon + chunkGlobalX0 * pixelSizeDeg;
    final chunkEast = originLon + (chunkGlobalX0 + chunkSize) * pixelSizeDeg;
    final chunkNorth = originLat - chunkGlobalY0 * pixelSizeDeg;
    final chunkSouth = originLat - (chunkGlobalY0 + chunkSize) * pixelSizeDeg;

    final polyBbox = geometry.bbox;
    if (polyBbox.east < chunkWest ||
        polyBbox.west > chunkEast ||
        polyBbox.north < chunkSouth ||
        polyBbox.south > chunkNorth) {
      return mask;
    }

    final xs = <double>[];
    for (var py = 0; py < chunkSize; py++) {
      final lat = originLat - (chunkGlobalY0 + py + 0.5) * pixelSizeDeg;
      if (lat < polyBbox.south || lat > polyBbox.north) continue;
      final rowOffset = py * chunkSize;

      for (final poly in geometry.polygons) {
        xs.clear();
        _collectScanlineIntersections(poly.exterior, lat, xs);
        for (final hole in poly.holes) {
          _collectScanlineIntersections(hole, lat, xs);
        }
        if (xs.length < 2) continue;
        xs.sort();

        for (var k = 0; k + 1 < xs.length; k += 2) {
          final lonStart = xs[k];
          final lonEnd = xs[k + 1];
          if (lonEnd < chunkWest || lonStart > chunkEast) continue;

          // First pixel center >= lonStart
          var px0 =
              ((lonStart - originLon) / pixelSizeDeg - 0.5 - chunkGlobalX0)
                  .ceil();
          // Last pixel center <= lonEnd
          var px1 = ((lonEnd - originLon) / pixelSizeDeg - 0.5 - chunkGlobalX0)
              .floor();
          if (px0 < 0) px0 = 0;
          if (px1 >= chunkSize) px1 = chunkSize - 1;
          for (var px = px0; px <= px1; px++) {
            mask[rowOffset + px] = 1;
          }
        }
      }
    }

    return mask;
  }

  static void _collectScanlineIntersections(
    List<LonLat> ring,
    double lat,
    List<double> outXs,
  ) {
    for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
      final yi = ring[i].lat;
      final yj = ring[j].lat;
      if ((yi > lat) != (yj > lat)) {
        final xi = ring[i].lon;
        final xj = ring[j].lon;
        final x = xi + (lat - yi) * (xj - xi) / (yj - yi);
        outXs.add(x);
      }
    }
  }

  /// Accumulates a single decompressed `(41, chunkSize, chunkSize)` chunk
  /// (layout `t * chunkSize^2 + y * chunkSize + x`) into [annualExtentHa],
  /// [gainMatrixHa] (`>= 0`), and [lossMatrixHa] (`<= 0`).
  ///
  /// Packs each pixel's 41 binary years into Web-safe `(lo31, hi10)` bitmask
  /// pairs so the `41 x 41` transition matrix update runs over only the small
  /// set of unique temporal histories present in the chunk.
  static void accumulateChunk({
    required Uint8List decompressedChunk,
    required Uint8List mask,
    required int chunkGlobalY0,
    required Float64List annualExtentHa,
    required Float64List gainMatrixHa,
    required Float64List lossMatrixHa,
    int chunkSize = innerSize,
  }) {
    final planePixels = chunkSize * chunkSize;
    if (decompressedChunk.length < numYears * planePixels) {
      throw FormatException(
        'Decompressed Zarr chunk too small: ${decompressedChunk.length} bytes.',
      );
    }

    final rowAreaHa = Float64List(chunkSize);
    for (var py = 0; py < chunkSize; py++) {
      final lat = originLat - (chunkGlobalY0 + py + 0.5) * pixelSizeDeg;
      rowAreaHa[py] = pixelAreaHaAtLat(lat);
    }

    // Group masked mangrove pixels by identical 41-year bitmask (lo31, hi10).
    // Web-safe integer keys: Dart JS ints represent 53-bit exact integers, so
    // splitting 41 bits into lo (30 bits) + hi (11 bits) is exact on all platforms.
    final historyAreas = <(int, int), double>{};

    for (var py = 0; py < chunkSize; py++) {
      final rowOffset = py * chunkSize;
      final area = rowAreaHa[py];
      for (var px = 0; px < chunkSize; px++) {
        final pixelIdx = rowOffset + px;
        if (mask[pixelIdx] == 0) continue;

        var lo = 0;
        var hi = 0;
        for (var t = 0; t < 30; t++) {
          if (decompressedChunk[t * planePixels + pixelIdx] != 0) {
            lo |= 1 << t;
          }
        }
        for (var t = 30; t < numYears; t++) {
          if (decompressedChunk[t * planePixels + pixelIdx] != 0) {
            hi |= 1 << (t - 30);
          }
        }
        if (lo == 0 && hi == 0) continue;
        final key = (lo, hi);
        historyAreas[key] = (historyAreas[key] ?? 0.0) + area;
      }
    }

    if (historyAreas.isEmpty) return;

    final bits = Uint8List(numYears);
    historyAreas.forEach((key, areaHa) {
      final lo = key.$1;
      final hi = key.$2;
      for (var t = 0; t < 30; t++) {
        final present = (lo & (1 << t)) != 0 ? 1 : 0;
        bits[t] = present;
        if (present == 1) annualExtentHa[t] += areaHa;
      }
      for (var t = 30; t < numYears; t++) {
        final present = (hi & (1 << (t - 30))) != 0 ? 1 : 0;
        bits[t] = present;
        if (present == 1) annualExtentHa[t] += areaHa;
      }

      for (var s = 0; s < numYears - 1; s++) {
        final bs = bits[s];
        final rowBase = s * numYears;
        if (bs == 0) {
          for (var e = s + 1; e < numYears; e++) {
            if (bits[e] == 1) gainMatrixHa[rowBase + e] += areaHa;
          }
        } else {
          for (var e = s + 1; e < numYears; e++) {
            if (bits[e] == 0) lossMatrixHa[rowBase + e] -= areaHa;
          }
        }
      }
    });
  }

  /// Runs the full Zarr v3 HTTP Range analysis for [geometry].
  Future<ZarrAnalysisResult> analyze({
    required GeoMultiPolygon geometry,
    CancellationToken? cancelToken,
    AnalysisProgressCallback? onProgress,
  }) async {
    final annualExtentHa = Float64List(numYears);
    final gainMatrixHa = Float64List(numYears * numYears);
    final lossMatrixHa = Float64List(numYears * numYears);

    final bbox = geometry.bbox;
    final pixelRange = _bboxToPixelRange(bbox);
    if (pixelRange == null) {
      return ZarrAnalysisResult(
        annualExtentHa: annualExtentHa,
        gainMatrixHa: gainMatrixHa,
        lossMatrixHa: lossMatrixHa,
        chunksProcessed: 0,
      );
    }

    final shards = computeIntersectingShards(bbox);
    final innerTasks =
        <
          ({
            String shardUrl,
            int iy,
            int ix,
            int globalY0,
            int globalX0,
            int offset,
            int nbytes,
          })
        >[];

    // 1. Fetch shard tail indexes (bounded concurrency).
    var shardsDone = 0;
    onProgress?.call(0, shards.length, 'Reading extent index…');

    Future<void> processShard(({int sy, int sx}) shard) async {
      if (cancelToken?.isCancelled ?? false) return;
      final shardUrl = '$rootUrl/0/mangrove_extent/c/0/${shard.sy}/${shard.sx}';
      final indexBytes = await _fetchRange(shardUrl, 'bytes=-$shardIndexBytes');
      if (indexBytes == null || (cancelToken?.isCancelled ?? false)) {
        shardsDone++;
        onProgress?.call(shardsDone, shards.length, 'Reading extent index…');
        return;
      }

      final entries = parseShardIndex(indexBytes);
      final shardGlobalY0 = shard.sy * shardSize;
      final shardGlobalX0 = shard.sx * shardSize;

      for (final entry in entries) {
        final globalY0 = shardGlobalY0 + entry.iy * innerSize;
        final globalX0 = shardGlobalX0 + entry.ix * innerSize;
        final globalY1 = globalY0 + innerSize - 1;
        final globalX1 = globalX0 + innerSize - 1;
        if (globalX1 < pixelRange.x0 ||
            globalX0 > pixelRange.x1 ||
            globalY1 < pixelRange.y0 ||
            globalY0 > pixelRange.y1) {
          continue;
        }
        innerTasks.add((
          shardUrl: shardUrl,
          iy: entry.iy,
          ix: entry.ix,
          globalY0: globalY0,
          globalX0: globalX0,
          offset: entry.offset,
          nbytes: entry.nbytes,
        ));
      }

      shardsDone++;
      onProgress?.call(shardsDone, shards.length, 'Reading extent index…');
    }

    await _runBounded(shards, _maxConcurrentFetches, processShard, cancelToken);
    if (cancelToken?.isCancelled ?? false) {
      throw const AnalysisCancelledException();
    }

    if (innerTasks.isEmpty) {
      return ZarrAnalysisResult(
        annualExtentHa: annualExtentHa,
        gainMatrixHa: gainMatrixHa,
        lossMatrixHa: lossMatrixHa,
        chunksProcessed: 0,
      );
    }

    // 2. Fetch, decompress & accumulate ONE inner chunk at a time to keep peak
    //    RAM bounded to ~10.7 MB regardless of polygon size.
    var processed = 0;
    onProgress?.call(
      0,
      innerTasks.length,
      'Analyzing extent chunks… 0/${innerTasks.length}',
    );

    for (final task in innerTasks) {
      if (cancelToken?.isCancelled ?? false) {
        throw const AnalysisCancelledException();
      }

      final mask = rasterizeChunkMask(
        geometry: geometry,
        chunkGlobalY0: task.globalY0,
        chunkGlobalX0: task.globalX0,
      );
      final hasMaskedPixel = mask.any((v) => v != 0);
      if (hasMaskedPixel) {
        final rangeHeader =
            'bytes=${task.offset}-${task.offset + task.nbytes - 1}';
        final compressed = await _fetchRange(task.shardUrl, rangeHeader);
        if (cancelToken?.isCancelled ?? false) {
          throw const AnalysisCancelledException();
        }
        if (compressed != null && compressed.isNotEmpty) {
          final decompressed = await _zstdDecompress(compressed);
          if (cancelToken?.isCancelled ?? false) {
            throw const AnalysisCancelledException();
          }
          accumulateChunk(
            decompressedChunk: decompressed,
            mask: mask,
            chunkGlobalY0: task.globalY0,
            annualExtentHa: annualExtentHa,
            gainMatrixHa: gainMatrixHa,
            lossMatrixHa: lossMatrixHa,
          );
        }
      }

      processed++;
      onProgress?.call(
        processed,
        innerTasks.length,
        'Analyzing extent chunks… $processed/${innerTasks.length}',
      );
      // Yield to keep Flutter Web & mobile UI animations smooth.
      await Future<void>.delayed(Duration.zero);
    }

    return ZarrAnalysisResult(
      annualExtentHa: annualExtentHa,
      gainMatrixHa: gainMatrixHa,
      lossMatrixHa: lossMatrixHa,
      chunksProcessed: processed,
    );
  }

  Future<Uint8List?> _fetchRange(String url, String rangeHeader) async {
    final response = await _httpClient.get(
      Uri.parse(url),
      headers: {'Range': rangeHeader},
    );
    if (response.statusCode == 404) return null;
    if (response.statusCode != 200 && response.statusCode != 206) {
      throw Exception(
        'HTTP ${response.statusCode} fetching Zarr range ($rangeHeader).',
      );
    }
    return response.bodyBytes;
  }

  static ({int x0, int y0, int x1, int y1})? _bboxToPixelRange(GeoBbox bbox) {
    final x0 = ((bbox.west - originLon) / pixelSizeDeg).floor();
    final x1 = ((bbox.east - originLon) / pixelSizeDeg).floor();
    final y0 = ((originLat - bbox.north) / pixelSizeDeg).floor();
    final y1 = ((originLat - bbox.south) / pixelSizeDeg).floor();

    final clampedX0 = x0.clamp(0, totalWidth - 1);
    final clampedX1 = x1.clamp(0, totalWidth - 1);
    final clampedY0 = y0.clamp(0, totalHeight - 1);
    final clampedY1 = y1.clamp(0, totalHeight - 1);

    if (x1 < 0 || x0 >= totalWidth || y1 < 0 || y0 >= totalHeight) {
      return null;
    }
    return (x0: clampedX0, y0: clampedY0, x1: clampedX1, y1: clampedY1);
  }

  static Future<void> _runBounded<T>(
    List<T> items,
    int maxConcurrency,
    Future<void> Function(T item) action,
    CancellationToken? cancelToken,
  ) async {
    if (items.isEmpty) return;
    var index = 0;
    Future<void> worker() async {
      while (true) {
        if (cancelToken?.isCancelled ?? false) return;
        if (index >= items.length) return;
        final item = items[index++];
        await action(item);
      }
    }

    final count = math.min(maxConcurrency, items.length);
    await Future.wait([for (var i = 0; i < count; i++) worker()]);
  }
}

/// Thrown when the user cancels an in-progress custom area analysis.
class AnalysisCancelledException implements Exception {
  const AnalysisCancelledException();

  @override
  String toString() => 'Analysis cancelled.';
}
