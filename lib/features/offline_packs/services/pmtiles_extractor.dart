import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:gmw_mobile/features/offline_packs/services/pmtiles_v3.dart';
import 'package:http/http.dart' as http;

/// Progress snapshot emitted while extracting an AOI subset from a global PMTiles archive.
@immutable
class PmTilesDownloadProgress {
  const PmTilesDownloadProgress({
    required this.completedBytes,
    required this.totalBytes,
    required this.tilesFetched,
    required this.totalTiles,
  });

  final int completedBytes;
  final int totalBytes;
  final int tilesFetched;
  final int totalTiles;

  double get fraction => totalBytes <= 0
      ? (totalTiles <= 0 ? 1.0 : tilesFetched / totalTiles)
      : (completedBytes / totalBytes).clamp(0.0, 1.0);
}

/// Summary returned after writing an extracted local `.pmtiles` v3 file.
@immutable
class PmTilesExtractionResult {
  const PmTilesExtractionResult({
    required this.outputPath,
    required this.tilesExtracted,
    required this.bytesWritten,
    required this.tileType,
    required this.minZoom,
    required this.maxZoom,
  });

  final String outputPath;
  final int tilesExtracted;
  final int bytesWritten;
  final int tileType;
  final int minZoom;
  final int maxZoom;
}

/// Extracts only the tiles intersecting a [GeoBbox] from a remote global PMTiles v3
/// archive over HTTP `Range` requests and writes a compact local `.pmtiles` file.
class PmTilesExtractor {
  PmTilesExtractor({http.Client? httpClient, PmTilesWriter? writer})
    : _httpClient = httpClient ?? http.Client(),
      _ownsHttpClient = httpClient == null,
      _writer = writer ?? const PmTilesWriter();

  static const int _initialProbeBytes = 16384;
  static const int _maxCoalesceGapBytes = 16384;
  static const int _maxCoalesceBatchBytes = 2 * 1024 * 1024;

  final http.Client _httpClient;
  final bool _ownsHttpClient;
  final PmTilesWriter _writer;

  void close() {
    if (_ownsHttpClient) {
      _httpClient.close();
    }
  }

  /// Estimates total tile bytes overlapping [bbox] by reading only the header and
  /// intersecting directory blocks via HTTP `Range` requests.
  Future<int> estimateBboxSizeBytes({
    required Uri remoteUrl,
    required GeoBbox bbox,
    required int minZoom,
    required int maxZoom,
  }) async {
    final probe = await _fetchRange(remoteUrl, 0, _initialProbeBytes);
    final header = PmTilesHeader.decode(probe);
    final effectiveMinZ = math.max(minZoom, header.minZoom);
    final effectiveMaxZ = math.min(maxZoom, header.maxZoom);
    if (effectiveMinZ > effectiveMaxZ) return 0;

    final targetIds = bboxToTileIds(bbox, effectiveMinZ, effectiveMaxZ);
    final matches = await _resolveMatchingEntries(
      remoteUrl: remoteUrl,
      header: header,
      initialProbe: probe,
      sortedTargetIds: targetIds,
    );
    return matches.fold<int>(0, (sum, m) => sum + m.length);
  }

  /// Extracts all tiles inside [bbox] (`minZoom..maxZoom`) from [remoteUrl] into
  /// a valid standalone PMTiles v3 archive at [outputFile].
  Future<PmTilesExtractionResult> extractBbox({
    required Uri remoteUrl,
    required GeoBbox bbox,
    required int minZoom,
    required int maxZoom,
    required File outputFile,
    void Function(PmTilesDownloadProgress progress)? onProgress,
  }) async {
    final probe = await _fetchRange(remoteUrl, 0, _initialProbeBytes);
    final header = PmTilesHeader.decode(probe);
    final effectiveMinZ = math.max(minZoom, header.minZoom);
    final effectiveMaxZ = math.min(maxZoom, header.maxZoom);

    // Decode original JSON metadata if available.
    Map<String, Object?> metadata = const {};
    if (header.metadataLength > 0) {
      final metaRaw = await _readSlice(
        remoteUrl: remoteUrl,
        initialProbe: probe,
        offset: header.metadataOffset,
        length: header.metadataLength,
      );
      try {
        final decoded = utf8.decode(
          decompressPmTilesSection(metaRaw, header.internalCompression),
        );
        final jsonObj = jsonDecode(decoded);
        if (jsonObj is Map<String, Object?>) {
          metadata = jsonObj;
        }
      } catch (_) {
        // Keep empty metadata if non-JSON.
      }
    }

    final targetIds = effectiveMinZ <= effectiveMaxZ
        ? bboxToTileIds(bbox, effectiveMinZ, effectiveMaxZ)
        : const <int>[];

    final matches = await _resolveMatchingEntries(
      remoteUrl: remoteUrl,
      header: header,
      initialProbe: probe,
      sortedTargetIds: targetIds,
    );

    final totalBytes = matches.fold<int>(0, (sum, m) => sum + m.length);
    final tilesById = <int, Uint8List>{};

    // Coalesce contiguous/nearby tile byte ranges into minimal S3 Range GETs.
    final sortedByOffset = List<_ResolvedTile>.from(matches)
      ..sort((a, b) => a.absoluteOffset.compareTo(b.absoluteOffset));
    final batches = _coalesceRanges(sortedByOffset);

    var completedBytes = 0;
    var tilesFetched = 0;
    onProgress?.call(
      PmTilesDownloadProgress(
        completedBytes: 0,
        totalBytes: totalBytes,
        tilesFetched: 0,
        totalTiles: matches.length,
      ),
    );

    for (final batch in batches) {
      final batchBytes = await _fetchRange(
        remoteUrl,
        batch.startOffset,
        batch.length,
      );
      for (final tile in batch.tiles) {
        final relStart = tile.absoluteOffset - batch.startOffset;
        final slice = Uint8List.sublistView(
          batchBytes,
          relStart,
          relStart + tile.length,
        );
        tilesById[tile.tileId] = Uint8List.fromList(slice);
        completedBytes += tile.length;
        tilesFetched += 1;
      }
      onProgress?.call(
        PmTilesDownloadProgress(
          completedBytes: completedBytes,
          totalBytes: totalBytes,
          tilesFetched: tilesFetched,
          totalTiles: matches.length,
        ),
      );
    }

    final bytesWritten = await _writer.writeArchiveToFile(
      outputFile: outputFile,
      tilesById: tilesById,
      tileType: header.tileType,
      tileCompression: header.tileCompression,
      minZoom: effectiveMinZ <= effectiveMaxZ ? effectiveMinZ : header.minZoom,
      maxZoom: effectiveMinZ <= effectiveMaxZ ? effectiveMaxZ : header.maxZoom,
      bounds: bbox,
      metadata: metadata,
      internalCompression: header.internalCompression == PmTilesCompression.none
          ? PmTilesCompression.none
          : PmTilesCompression.gzip,
    );

    return PmTilesExtractionResult(
      outputPath: outputFile.path,
      tilesExtracted: tilesById.length,
      bytesWritten: bytesWritten,
      tileType: header.tileType,
      minZoom: effectiveMinZ <= effectiveMaxZ ? effectiveMinZ : header.minZoom,
      maxZoom: effectiveMinZ <= effectiveMaxZ ? effectiveMaxZ : header.maxZoom,
    );
  }

  Future<List<_ResolvedTile>> _resolveMatchingEntries({
    required Uri remoteUrl,
    required PmTilesHeader header,
    required Uint8List initialProbe,
    required List<int> sortedTargetIds,
  }) async {
    if (sortedTargetIds.isEmpty || header.rootDirLength == 0) return const [];

    final rootBytes = await _readSlice(
      remoteUrl: remoteUrl,
      initialProbe: initialProbe,
      offset: header.rootDirOffset,
      length: header.rootDirLength,
    );
    final rootEntries = decodePmTilesDirectory(
      rootBytes,
      header.internalCompression,
    );

    final leafCache = <int, List<PmTilesEntry>>{};
    final resolved = <_ResolvedTile>[];

    for (final targetId in sortedTargetIds) {
      final entry = await _findTileEntry(
        remoteUrl: remoteUrl,
        header: header,
        directory: rootEntries,
        targetId: targetId,
        leafCache: leafCache,
        depth: 0,
      );
      if (entry != null) {
        resolved.add(
          _ResolvedTile(
            tileId: targetId,
            absoluteOffset: header.tileDataOffset + entry.offset,
            length: entry.length,
          ),
        );
      }
    }
    return resolved;
  }

  Future<PmTilesEntry?> _findTileEntry({
    required Uri remoteUrl,
    required PmTilesHeader header,
    required List<PmTilesEntry> directory,
    required int targetId,
    required Map<int, List<PmTilesEntry>> leafCache,
    required int depth,
  }) async {
    if (directory.isEmpty || depth > 3) return null;

    var low = 0;
    var high = directory.length - 1;
    while (low <= high) {
      final mid = (low + high) >> 1;
      final candidate = directory[mid];
      if (targetId < candidate.tileId) {
        high = mid - 1;
      } else if (candidate.isLeafDirectory) {
        final nextStart = mid + 1 < directory.length
            ? directory[mid + 1].tileId
            : null;
        if (nextStart == null || targetId < nextStart) {
          final leafOffset = header.leafDirsOffset + candidate.offset;
          var leafEntries = leafCache[leafOffset];
          if (leafEntries == null) {
            final leafBytes = await _fetchRange(
              remoteUrl,
              leafOffset,
              candidate.length,
            );
            leafEntries = decodePmTilesDirectory(
              leafBytes,
              header.internalCompression,
            );
            leafCache[leafOffset] = leafEntries;
          }
          return _findTileEntry(
            remoteUrl: remoteUrl,
            header: header,
            directory: leafEntries,
            targetId: targetId,
            leafCache: leafCache,
            depth: depth + 1,
          );
        }
        low = mid + 1;
      } else {
        if (targetId < candidate.tileId + candidate.runLength) {
          return candidate;
        }
        low = mid + 1;
      }
    }
    return null;
  }

  List<_RangeBatch> _coalesceRanges(List<_ResolvedTile> sortedTiles) {
    if (sortedTiles.isEmpty) return const [];
    final batches = <_RangeBatch>[];

    var currentStart = sortedTiles.first.absoluteOffset;
    var currentEnd = currentStart + sortedTiles.first.length;
    var currentTiles = <_ResolvedTile>[sortedTiles.first];

    for (var i = 1; i < sortedTiles.length; i++) {
      final tile = sortedTiles[i];
      final tileEnd = tile.absoluteOffset + tile.length;
      final gap = tile.absoluteOffset - currentEnd;
      final mergedSize = math.max(currentEnd, tileEnd) - currentStart;

      if (gap <= _maxCoalesceGapBytes && mergedSize <= _maxCoalesceBatchBytes) {
        currentTiles.add(tile);
        if (tileEnd > currentEnd) currentEnd = tileEnd;
      } else {
        batches.add(
          _RangeBatch(
            startOffset: currentStart,
            length: currentEnd - currentStart,
            tiles: currentTiles,
          ),
        );
        currentStart = tile.absoluteOffset;
        currentEnd = tileEnd;
        currentTiles = [tile];
      }
    }

    batches.add(
      _RangeBatch(
        startOffset: currentStart,
        length: currentEnd - currentStart,
        tiles: currentTiles,
      ),
    );
    return batches;
  }

  Future<Uint8List> _readSlice({
    required Uri remoteUrl,
    required Uint8List initialProbe,
    required int offset,
    required int length,
  }) async {
    if (offset + length <= initialProbe.length) {
      return Uint8List.sublistView(initialProbe, offset, offset + length);
    }
    return _fetchRange(remoteUrl, offset, length);
  }

  Future<Uint8List> _fetchRange(Uri url, int offset, int length) async {
    final endInclusive = offset + length - 1;
    final response = await _httpClient
        .get(url, headers: {'Range': 'bytes=$offset-$endInclusive'})
        .timeout(const Duration(seconds: 20));
    if (response.statusCode == 206) {
      return response.bodyBytes;
    }
    if (response.statusCode == 200) {
      final body = response.bodyBytes;
      final safeEnd = math.min(offset + length, body.length);
      return Uint8List.sublistView(body, offset, safeEnd);
    }
    throw HttpException(
      'HTTP ${response.statusCode} fetching range $offset-$endInclusive from $url',
      uri: url,
    );
  }
}

class _ResolvedTile {
  const _ResolvedTile({
    required this.tileId,
    required this.absoluteOffset,
    required this.length,
  });

  final int tileId;
  final int absoluteOffset;
  final int length;
}

class _RangeBatch {
  const _RangeBatch({
    required this.startOffset,
    required this.length,
    required this.tiles,
  });

  final int startOffset;
  final int length;
  final List<_ResolvedTile> tiles;
}
