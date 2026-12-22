import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:gmw_mobile/core/models/geo_bbox.dart';

export 'package:gmw_mobile/core/models/geo_bbox.dart';

/// PMTiles v3 compression enum (Section 3.3).
abstract final class PmTilesCompression {
  static const int unknown = 0;
  static const int none = 1;
  static const int gzip = 2;
  static const int brotli = 3;
  static const int zstd = 4;
}

/// PMTiles v3 tile type enum (Section 3.2).
abstract final class PmTilesTileType {
  static const int unknown = 0;
  static const int mvt = 1;
  static const int png = 2;
  static const int jpeg = 3;
  static const int webp = 4;
  static const int avif = 5;
  static const int mlt = 6;

  static bool isVector(int type) => type == mvt || type == mlt;
}

/// Fixed 127-byte PMTiles v3 header (Section 3.1).
@immutable
class PmTilesHeader {
  const PmTilesHeader({
    required this.rootDirOffset,
    required this.rootDirLength,
    required this.metadataOffset,
    required this.metadataLength,
    required this.leafDirsOffset,
    required this.leafDirsLength,
    required this.tileDataOffset,
    required this.tileDataLength,
    required this.numAddressedTiles,
    required this.numTileEntries,
    required this.numTileContents,
    required this.clustered,
    required this.internalCompression,
    required this.tileCompression,
    required this.tileType,
    required this.minZoom,
    required this.maxZoom,
    required this.minLon,
    required this.minLat,
    required this.maxLon,
    required this.maxLat,
    required this.centerZoom,
    required this.centerLon,
    required this.centerLat,
  });

  static const int headerSize = 127;
  static const List<int> magicBytes = [
    0x50,
    0x4D,
    0x54,
    0x69,
    0x6C,
    0x65,
    0x73,
  ];
  static const int specVersion = 3;

  final int rootDirOffset;
  final int rootDirLength;
  final int metadataOffset;
  final int metadataLength;
  final int leafDirsOffset;
  final int leafDirsLength;
  final int tileDataOffset;
  final int tileDataLength;
  final int numAddressedTiles;
  final int numTileEntries;
  final int numTileContents;
  final bool clustered;
  final int internalCompression;
  final int tileCompression;
  final int tileType;
  final int minZoom;
  final int maxZoom;
  final double minLon;
  final double minLat;
  final double maxLon;
  final double maxLat;
  final int centerZoom;
  final double centerLon;
  final double centerLat;

  factory PmTilesHeader.decode(Uint8List bytes) {
    if (bytes.length < headerSize) {
      throw const FormatException('PMTiles header shorter than 127 bytes');
    }
    for (var i = 0; i < magicBytes.length; i++) {
      if (bytes[i] != magicBytes[i]) {
        throw const FormatException('Invalid PMTiles magic header');
      }
    }
    if (bytes[7] != specVersion) {
      throw FormatException('Unsupported PMTiles version: ${bytes[7]}');
    }

    final view = ByteData.sublistView(bytes, 0, headerSize);
    return PmTilesHeader(
      rootDirOffset: view.getUint64(8, Endian.little),
      rootDirLength: view.getUint64(16, Endian.little),
      metadataOffset: view.getUint64(24, Endian.little),
      metadataLength: view.getUint64(32, Endian.little),
      leafDirsOffset: view.getUint64(40, Endian.little),
      leafDirsLength: view.getUint64(48, Endian.little),
      tileDataOffset: view.getUint64(56, Endian.little),
      tileDataLength: view.getUint64(64, Endian.little),
      numAddressedTiles: view.getUint64(72, Endian.little),
      numTileEntries: view.getUint64(80, Endian.little),
      numTileContents: view.getUint64(88, Endian.little),
      clustered: view.getUint8(96) == 1,
      internalCompression: view.getUint8(97),
      tileCompression: view.getUint8(98),
      tileType: view.getUint8(99),
      minZoom: view.getUint8(100),
      maxZoom: view.getUint8(101),
      minLon: view.getInt32(102, Endian.little) / 1e7,
      minLat: view.getInt32(106, Endian.little) / 1e7,
      maxLon: view.getInt32(110, Endian.little) / 1e7,
      maxLat: view.getInt32(114, Endian.little) / 1e7,
      centerZoom: view.getUint8(118),
      centerLon: view.getInt32(119, Endian.little) / 1e7,
      centerLat: view.getInt32(123, Endian.little) / 1e7,
    );
  }

  Uint8List encode() {
    final out = Uint8List(headerSize);
    for (var i = 0; i < magicBytes.length; i++) {
      out[i] = magicBytes[i];
    }
    out[7] = specVersion;

    final view = ByteData.sublistView(out);
    view
      ..setUint64(8, rootDirOffset, Endian.little)
      ..setUint64(16, rootDirLength, Endian.little)
      ..setUint64(24, metadataOffset, Endian.little)
      ..setUint64(32, metadataLength, Endian.little)
      ..setUint64(40, leafDirsOffset, Endian.little)
      ..setUint64(48, leafDirsLength, Endian.little)
      ..setUint64(56, tileDataOffset, Endian.little)
      ..setUint64(64, tileDataLength, Endian.little)
      ..setUint64(72, numAddressedTiles, Endian.little)
      ..setUint64(80, numTileEntries, Endian.little)
      ..setUint64(88, numTileContents, Endian.little)
      ..setUint8(96, clustered ? 1 : 0)
      ..setUint8(97, internalCompression)
      ..setUint8(98, tileCompression)
      ..setUint8(99, tileType)
      ..setUint8(100, minZoom)
      ..setUint8(101, maxZoom)
      ..setInt32(102, (minLon * 1e7).round(), Endian.little)
      ..setInt32(106, (minLat * 1e7).round(), Endian.little)
      ..setInt32(110, (maxLon * 1e7).round(), Endian.little)
      ..setInt32(114, (maxLat * 1e7).round(), Endian.little)
      ..setUint8(118, centerZoom)
      ..setInt32(119, (centerLon * 1e7).round(), Endian.little)
      ..setInt32(123, (centerLat * 1e7).round(), Endian.little);
    return out;
  }
}

/// Entry inside a PMTiles v3 directory (tile or leaf directory pointer when `runLength == 0`).
@immutable
class PmTilesEntry {
  const PmTilesEntry({
    required this.tileId,
    required this.offset,
    required this.length,
    required this.runLength,
  });

  final int tileId;
  final int offset;
  final int length;
  final int runLength;

  bool get isLeafDirectory => runLength == 0;
}

/// Hilbert curve `zxyToTileId` per PMTiles v3 Section 4.1.
int zxyToTileId(int z, int x, int y) {
  if (z == 0) return 0;
  final acc = ((1 << (2 * z)) - 1) ~/ 3;
  final n = 1 << z;
  final mask = n - 1;
  var tx = x & mask;
  var ty = y & mask;
  var d = 0;
  var s = n >> 1;
  while (s > 0) {
    final rx = (tx & s) > 0 ? 1 : 0;
    final ry = (ty & s) > 0 ? 1 : 0;
    d += s * s * ((3 * rx) ^ ry);
    if (ry == 0) {
      if (rx == 1) {
        tx = mask - tx;
        ty = mask - ty;
      }
      final tmp = tx;
      tx = ty;
      ty = tmp;
    }
    s >>= 1;
  }
  return acc + d;
}

/// Slippy-map tile coordinate `(z, x, y)`.
typedef TileCoord = ({int z, int x, int y});

/// Counts unique `(z, x, y)` tiles overlapping [bbox] for zooms
/// [minZoom]..[maxZoom] in O(zoomLevels) time with zero list allocations.
int countTilesInBbox(GeoBbox bbox, int minZoom, int maxZoom) {
  if (minZoom > maxZoom) return 0;
  final clampedSouth = bbox.south.clamp(-85.05112878, 85.05112878);
  final clampedNorth = bbox.north.clamp(-85.05112878, 85.05112878);
  var total = 0;
  for (var z = minZoom; z <= maxZoom; z++) {
    final n = 1 << z;
    final minX = _lonToTileX(bbox.west, n);
    final maxX = _lonToTileX(bbox.east, n);
    final minY = _latToTileY(clampedNorth, n);
    final maxY = _latToTileY(clampedSouth, n);
    total += (maxX - minX + 1) * (maxY - minY + 1);
  }
  return total;
}

/// Enumerates unique `(z, x, y)` tile coordinates overlapping [bbox] for zooms [minZoom]..[maxZoom].
List<TileCoord> bboxToTileCoords(GeoBbox bbox, int minZoom, int maxZoom) {
  final coords = <TileCoord>[];
  final clampedSouth = bbox.south.clamp(-85.05112878, 85.05112878);
  final clampedNorth = bbox.north.clamp(-85.05112878, 85.05112878);

  for (var z = minZoom; z <= maxZoom; z++) {
    final n = 1 << z;
    final minX = _lonToTileX(bbox.west, n);
    final maxX = _lonToTileX(bbox.east, n);
    final minY = _latToTileY(clampedNorth, n);
    final maxY = _latToTileY(clampedSouth, n);
    for (var x = minX; x <= maxX; x++) {
      for (var y = minY; y <= maxY; y++) {
        coords.add((z: z, x: x, y: y));
      }
    }
  }
  return coords;
}

/// Computes sorted PMTiles v3 TileIDs overlapping [bbox] for zooms [minZoom]..[maxZoom].
List<int> bboxToTileIds(GeoBbox bbox, int minZoom, int maxZoom) {
  final ids = <int>{
    for (final c in bboxToTileCoords(bbox, minZoom, maxZoom))
      zxyToTileId(c.z, c.x, c.y),
  };
  final sorted = ids.toList()..sort();
  return sorted;
}

int _lonToTileX(double lon, int n) {
  final raw = ((lon + 180.0) / 360.0 * n).floor();
  return raw.clamp(0, n - 1);
}

int _latToTileY(double lat, int n) {
  final latRad = lat * math.pi / 180.0;
  final raw =
      ((1.0 - math.log(math.tan(latRad) + 1.0 / math.cos(latRad)) / math.pi) /
              2.0 *
              n)
          .floor();
  return raw.clamp(0, n - 1);
}

/// Decompresses internal PMTiles sections (directory or metadata).
Uint8List decompressPmTilesSection(Uint8List raw, int compression) {
  return switch (compression) {
    PmTilesCompression.none => raw,
    PmTilesCompression.gzip => Uint8List.fromList(gzip.decode(raw)),
    _ => throw UnsupportedError(
      'Unsupported PMTiles internal compression: $compression',
    ),
  };
}

/// Compresses internal PMTiles sections.
Uint8List compressPmTilesSection(Uint8List raw, int compression) {
  return switch (compression) {
    PmTilesCompression.none => raw,
    PmTilesCompression.gzip => Uint8List.fromList(gzip.encode(raw)),
    _ => throw UnsupportedError(
      'Unsupported PMTiles internal compression: $compression',
    ),
  };
}

/// Decodes a PMTiles v3 directory (Section 4.3).
List<PmTilesEntry> decodePmTilesDirectory(Uint8List raw, int compression) {
  final bytes = decompressPmTilesSection(raw, compression);
  if (bytes.isEmpty) return const [];

  var pos = 0;
  int readVarint() {
    var result = 0;
    var shift = 0;
    while (true) {
      final b = bytes[pos++];
      result |= (b & 0x7F) << shift;
      if ((b & 0x80) == 0) return result;
      shift += 7;
    }
  }

  final count = readVarint();
  final tileIds = List<int>.filled(count, 0);
  var lastId = 0;
  for (var i = 0; i < count; i++) {
    lastId += readVarint();
    tileIds[i] = lastId;
  }

  final runLengths = List<int>.generate(count, (_) => readVarint());
  final lengths = List<int>.generate(count, (_) => readVarint());
  final offsets = List<int>.filled(count, 0);

  for (var i = 0; i < count; i++) {
    final encoded = readVarint();
    if (encoded == 0 && i > 0) {
      offsets[i] = offsets[i - 1] + lengths[i - 1];
    } else {
      offsets[i] = encoded - 1;
    }
  }

  return [
    for (var i = 0; i < count; i++)
      PmTilesEntry(
        tileId: tileIds[i],
        offset: offsets[i],
        length: lengths[i],
        runLength: runLengths[i],
      ),
  ];
}

/// Encodes a PMTiles v3 directory (Section 4.2).
Uint8List encodePmTilesDirectory(List<PmTilesEntry> entries, int compression) {
  final builder = BytesBuilder(copy: false);

  void writeVarint(int value) {
    var v = value;
    while (v >= 0x80) {
      builder.addByte((v & 0x7F) | 0x80);
      v >>= 7;
    }
    builder.addByte(v & 0x7F);
  }

  writeVarint(entries.length);

  var lastId = 0;
  for (final entry in entries) {
    writeVarint(entry.tileId - lastId);
    lastId = entry.tileId;
  }
  for (final entry in entries) {
    writeVarint(entry.runLength);
  }
  for (final entry in entries) {
    writeVarint(entry.length);
  }
  for (var i = 0; i < entries.length; i++) {
    final entry = entries[i];
    if (i > 0 &&
        entry.offset == entries[i - 1].offset + entries[i - 1].length) {
      writeVarint(0);
    } else {
      writeVarint(entry.offset + 1);
    }
  }

  return compressPmTilesSection(builder.toBytes(), compression);
}

/// Writes a valid, clustered PMTiles v3 archive from sorted `(tileId -> bytes)` tiles,
/// deduplicating identical payloads and run-length encoding consecutive Hilbert runs.
class PmTilesWriter {
  const PmTilesWriter();

  _PreparedPmTilesArchive _prepareArchive({
    required Map<int, Uint8List> tilesById,
    required int tileType,
    required int tileCompression,
    required int minZoom,
    required int maxZoom,
    required GeoBbox bounds,
    Map<String, Object?> metadata = const {},
    int internalCompression = PmTilesCompression.gzip,
  }) {
    final sortedIds = tilesById.keys.toList()..sort();
    final uniqueChunks = <Uint8List>[];
    final dedupIndex = <int, List<({int offset, Uint8List bytes})>>{};
    final entries = <PmTilesEntry>[];

    var currentOffset = 0;
    for (final tileId in sortedIds) {
      final payload = tilesById[tileId]!;
      final hash = _fingerprintBytes(payload);
      int? existingOffset;
      final bucket = dedupIndex[hash];
      if (bucket != null) {
        for (final candidate in bucket) {
          if (_bytesEqual(candidate.bytes, payload)) {
            existingOffset = candidate.offset;
            break;
          }
        }
      }

      final int tileOffset;
      if (existingOffset != null) {
        tileOffset = existingOffset;
      } else {
        tileOffset = currentOffset;
        uniqueChunks.add(payload);
        (dedupIndex[hash] ??= <({int offset, Uint8List bytes})>[]).add((
          offset: tileOffset,
          bytes: payload,
        ));
        currentOffset += payload.length;
      }

      if (entries.isNotEmpty) {
        final prev = entries.last;
        if (prev.tileId + prev.runLength == tileId &&
            prev.offset == tileOffset &&
            prev.length == payload.length) {
          entries[entries.length - 1] = PmTilesEntry(
            tileId: prev.tileId,
            offset: prev.offset,
            length: prev.length,
            runLength: prev.runLength + 1,
          );
          continue;
        }
      }

      entries.add(
        PmTilesEntry(
          tileId: tileId,
          offset: tileOffset,
          length: payload.length,
          runLength: 1,
        ),
      );
    }

    final rootDirBytes = encodePmTilesDirectory(entries, internalCompression);
    final metadataBytes = compressPmTilesSection(
      Uint8List.fromList(utf8.encode(jsonEncode(metadata))),
      internalCompression,
    );

    const rootDirOffset = PmTilesHeader.headerSize;
    final metadataOffset = rootDirOffset + rootDirBytes.length;
    final leafDirsOffset = metadataOffset + metadataBytes.length;
    final tileDataOffset = leafDirsOffset;

    final header = PmTilesHeader(
      rootDirOffset: rootDirOffset,
      rootDirLength: rootDirBytes.length,
      metadataOffset: metadataOffset,
      metadataLength: metadataBytes.length,
      leafDirsOffset: leafDirsOffset,
      leafDirsLength: 0,
      tileDataOffset: tileDataOffset,
      tileDataLength: currentOffset,
      numAddressedTiles: sortedIds.length,
      numTileEntries: entries.length,
      numTileContents: uniqueChunks.length,
      clustered: true,
      internalCompression: internalCompression,
      tileCompression: tileCompression,
      tileType: tileType,
      minZoom: minZoom,
      maxZoom: maxZoom,
      minLon: bounds.west,
      minLat: bounds.south,
      maxLon: bounds.east,
      maxLat: bounds.north,
      centerZoom: ((minZoom + maxZoom) / 2).round(),
      centerLon: bounds.centerLon,
      centerLat: bounds.centerLat,
    );

    final headerBytes = header.encode();
    final totalLength =
        headerBytes.length +
        rootDirBytes.length +
        metadataBytes.length +
        currentOffset;

    return _PreparedPmTilesArchive(
      headerBytes: headerBytes,
      rootDirBytes: rootDirBytes,
      metadataBytes: metadataBytes,
      uniqueChunks: uniqueChunks,
      totalLength: totalLength,
    );
  }

  Uint8List buildArchive({
    required Map<int, Uint8List> tilesById,
    required int tileType,
    required int tileCompression,
    required int minZoom,
    required int maxZoom,
    required GeoBbox bounds,
    Map<String, Object?> metadata = const {},
    int internalCompression = PmTilesCompression.gzip,
  }) {
    final prepared = _prepareArchive(
      tilesById: tilesById,
      tileType: tileType,
      tileCompression: tileCompression,
      minZoom: minZoom,
      maxZoom: maxZoom,
      bounds: bounds,
      metadata: metadata,
      internalCompression: internalCompression,
    );
    final archive = BytesBuilder(copy: false)
      ..add(prepared.headerBytes)
      ..add(prepared.rootDirBytes)
      ..add(prepared.metadataBytes);
    for (final chunk in prepared.uniqueChunks) {
      archive.add(chunk);
    }
    return archive.toBytes();
  }

  /// Streams a PMTiles v3 archive directly to [outputFile] (atomic `.tmp` +
  /// rename) without allocating contiguous full-archive byte copies in RAM.
  Future<int> writeArchiveToFile({
    required File outputFile,
    required Map<int, Uint8List> tilesById,
    required int tileType,
    required int tileCompression,
    required int minZoom,
    required int maxZoom,
    required GeoBbox bounds,
    Map<String, Object?> metadata = const {},
    int internalCompression = PmTilesCompression.gzip,
  }) async {
    final prepared = _prepareArchive(
      tilesById: tilesById,
      tileType: tileType,
      tileCompression: tileCompression,
      minZoom: minZoom,
      maxZoom: maxZoom,
      bounds: bounds,
      metadata: metadata,
      internalCompression: internalCompression,
    );

    if (!await outputFile.parent.exists()) {
      await outputFile.parent.create(recursive: true);
    }
    final tmpFile = File('${outputFile.path}.tmp');
    final sink = tmpFile.openWrite();
    try {
      sink
        ..add(prepared.headerBytes)
        ..add(prepared.rootDirBytes)
        ..add(prepared.metadataBytes);
      for (final chunk in prepared.uniqueChunks) {
        sink.add(chunk);
      }
      await sink.flush();
    } finally {
      await sink.close();
    }

    try {
      await tmpFile.rename(outputFile.path);
    } catch (_) {
      await tmpFile.copy(outputFile.path);
      if (await tmpFile.exists()) {
        await tmpFile.delete();
      }
    }
    return prepared.totalLength;
  }

  static int _fingerprintBytes(Uint8List bytes) {
    // Fast FNV-1a-style 32-bit hash combining length + sampled/full bytes.
    var h = 0x811c9dc5 ^ bytes.length;
    final len = bytes.length;
    final step = len > 256 ? (len >> 6) : 1;
    for (var i = 0; i < len; i += step) {
      h = ((h ^ bytes[i]) * 0x01000193) & 0x7fffffff;
    }
    if (len > 0) {
      h = ((h ^ bytes[len - 1]) * 0x01000193) & 0x7fffffff;
    }
    return h;
  }

  static bool _bytesEqual(Uint8List a, Uint8List b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

class _PreparedPmTilesArchive {
  const _PreparedPmTilesArchive({
    required this.headerBytes,
    required this.rootDirBytes,
    required this.metadataBytes,
    required this.uniqueChunks,
    required this.totalLength,
  });

  final Uint8List headerBytes;
  final Uint8List rootDirBytes;
  final Uint8List metadataBytes;
  final List<Uint8List> uniqueChunks;
  final int totalLength;
}
