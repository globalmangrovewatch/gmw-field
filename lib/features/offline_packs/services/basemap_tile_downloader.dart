import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:gmw_mobile/core/config/basemap_config.dart';
import 'package:gmw_mobile/features/offline_packs/services/pmtiles_extractor.dart';
import 'package:gmw_mobile/features/offline_packs/services/pmtiles_v3.dart';
import 'package:http/http.dart' as http;

/// Pure-Dart downloader that fetches EOX Sentinel-2 Cloudless 2025 raster tiles
/// (`CC BY-NC-SA 4.0`) for a country bounding box (`z2–z13`, capped at
/// [maxTileBudget] for larger countries) and packs them into a standalone
/// PMTiles v3 JPEG archive.
class BasemapTileDownloader {
  BasemapTileDownloader({
    http.Client? httpClient,
    PmTilesWriter? writer,
    String Function(int z, int x, int y)? tileUrlBuilder,
  }) : _httpClient = httpClient ?? http.Client(),
       _ownsHttpClient = httpClient == null,
       _writer = writer ?? const PmTilesWriter(),
       _tileUrlBuilder = tileUrlBuilder ?? defaultEoxSatelliteTileUrl;

  static const int defaultMinZoom = 2;
  static const int defaultMaxZoom = 13;
  static const int maxTileBudget = 2500;
  static const int estimatedBytesPerTile = 18 * 1024;

  static String defaultEoxSatelliteTileUrl(int z, int x, int y) =>
      BasemapConfig.eox2025TileUrlForCoord(z, x, y);

  final http.Client _httpClient;
  final bool _ownsHttpClient;
  final PmTilesWriter _writer;
  final String Function(int z, int x, int y) _tileUrlBuilder;

  void close() {
    if (_ownsHttpClient) {
      _httpClient.close();
    }
  }

  /// Estimates the effective max zoom, tile count, and approximate download size
  /// for [bbox], stepping down from [maxZoom] if needed to stay within [maxTileBudget].
  static ({int effectiveMaxZoom, int tileCount, int estimatedMb})
  estimateForBbox(
    GeoBbox bbox, {
    int minZoom = defaultMinZoom,
    int maxZoom = defaultMaxZoom,
  }) {
    var effectiveMaxZ = maxZoom;
    var count = countTilesInBbox(bbox, minZoom, effectiveMaxZ);
    while (count > maxTileBudget && effectiveMaxZ > minZoom) {
      effectiveMaxZ--;
      count = countTilesInBbox(bbox, minZoom, effectiveMaxZ);
    }
    final estimatedMb = ((count * estimatedBytesPerTile) / (1024 * 1024))
        .ceil()
        .clamp(1, 9999);
    return (
      effectiveMaxZoom: effectiveMaxZ,
      tileCount: count,
      estimatedMb: estimatedMb,
    );
  }

  /// Downloads raster tiles overlapping [bbox] (`minZoom..effectiveMaxZoom`)
  /// using bounded concurrency and writes a valid PMTiles v3 archive to [outputFile].
  Future<PmTilesExtractionResult> downloadBbox({
    required GeoBbox bbox,
    required File outputFile,
    int minZoom = defaultMinZoom,
    int maxZoom = defaultMaxZoom,
    int concurrency = 8,
    void Function(PmTilesDownloadProgress progress)? onProgress,
  }) async {
    final estimate = estimateForBbox(bbox, minZoom: minZoom, maxZoom: maxZoom);
    final effectiveMaxZ = estimate.effectiveMaxZoom;
    final coords = bboxToTileCoords(bbox, minZoom, effectiveMaxZ);
    final totalTiles = coords.length;

    final tilesById = <int, Uint8List>{};
    var nextIndex = 0;
    var processedTiles = 0;
    var completedBytes = 0;

    onProgress?.call(
      PmTilesDownloadProgress(
        completedBytes: 0,
        totalBytes: 0,
        tilesFetched: 0,
        totalTiles: totalTiles,
      ),
    );

    Future<void> worker() async {
      while (true) {
        final idx = nextIndex++;
        if (idx >= coords.length) break;
        final coord = coords[idx];
        final uri = Uri.parse(_tileUrlBuilder(coord.z, coord.x, coord.y));

        Uint8List? tileBytes;
        for (var attempt = 0; attempt < 2; attempt++) {
          try {
            final response = await _httpClient
                .get(uri, headers: const {'User-Agent': 'GMW-Field/1.0'})
                .timeout(const Duration(seconds: 15));
            if (response.statusCode == 200 && response.bodyBytes.isNotEmpty) {
              tileBytes = response.bodyBytes;
              break;
            }
            if (response.statusCode == 404) {
              break;
            }
          } catch (_) {
            if (attempt == 0) {
              await Future<void>.delayed(const Duration(milliseconds: 150));
            }
          }
        }

        if (tileBytes != null) {
          tilesById[zxyToTileId(coord.z, coord.x, coord.y)] = tileBytes;
          completedBytes += tileBytes.length;
        }
        processedTiles++;

        if (processedTiles == totalTiles || processedTiles % 4 == 0) {
          onProgress?.call(
            PmTilesDownloadProgress(
              completedBytes: completedBytes,
              totalBytes: 0,
              tilesFetched: processedTiles,
              totalTiles: totalTiles,
            ),
          );
        }
      }
    }

    final workerCount = math.max(1, math.min(concurrency, totalTiles));
    await Future.wait([for (var i = 0; i < workerCount; i++) worker()]);

    if (tilesById.isEmpty) {
      throw StateError(
        'No basemap tiles could be downloaded (check network connection).',
      );
    }

    final bytesWritten = await _writer.writeArchiveToFile(
      outputFile: outputFile,
      tilesById: tilesById,
      tileType: PmTilesTileType.jpeg,
      tileCompression: PmTilesCompression.none,
      minZoom: minZoom,
      maxZoom: effectiveMaxZ,
      bounds: bbox,
      metadata: const {
        'name': 'EOX Sentinel-2 Cloudless 2025',
        'attribution': 'EOxCloudless 2025 by EOX IT Services GmbH (Contains modified Copernicus Sentinel data 2025)',
        'format': 'jpg',
        'type': 'baselayer',
      },
    );

    return PmTilesExtractionResult(
      outputPath: outputFile.path,
      tilesExtracted: tilesById.length,
      bytesWritten: bytesWritten,
      tileType: PmTilesTileType.jpeg,
      minZoom: minZoom,
      maxZoom: effectiveMaxZ,
    );
  }
}
