import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:http/http.dart' as http;

/// Minimal PMTiles v3 directory entry (Web-safe, zero `dart:io`).
class HttpPmTilesEntry {
  const HttpPmTilesEntry({
    required this.tileId,
    required this.offset,
    required this.length,
    required this.runLength,
  });

  final int tileId;
  final int offset;
  final int length;
  final int runLength;

  bool get isLeaf => runLength == 0;
}

/// Minimal PMTiles v3 header decoded with Web-safe `Uint32` pairs (no
/// `ByteData.getUint64`).
class HttpPmTilesHeader {
  const HttpPmTilesHeader({
    required this.rootDirOffset,
    required this.rootDirLength,
    required this.leafDirsOffset,
    required this.leafDirsLength,
    required this.tileDataOffset,
    required this.internalCompression,
    required this.tileCompression,
    required this.minZoom,
    required this.maxZoom,
  });

  final int rootDirOffset;
  final int rootDirLength;
  final int leafDirsOffset;
  final int leafDirsLength;
  final int tileDataOffset;
  final int internalCompression;
  final int tileCompression;
  final int minZoom;
  final int maxZoom;

  static const int headerSize = 127;
  static const int compressionNone = 1;
  static const int compressionGzip = 2;

  static int _readU64(ByteData view, int offset) {
    final lo = view.getUint32(offset, Endian.little);
    final hi = view.getUint32(offset + 4, Endian.little);
    return lo + hi * 4294967296;
  }

  factory HttpPmTilesHeader.decode(Uint8List bytes) {
    if (bytes.length < headerSize) {
      throw const FormatException('PMTiles header shorter than 127 bytes');
    }
    const magic = [0x50, 0x4D, 0x54, 0x69, 0x6C, 0x65, 0x73];
    for (var i = 0; i < magic.length; i++) {
      if (bytes[i] != magic[i]) {
        throw const FormatException('Invalid PMTiles magic header');
      }
    }
    if (bytes[7] != 3) {
      throw FormatException('Unsupported PMTiles version: ${bytes[7]}');
    }
    final view = ByteData.sublistView(bytes, 0, headerSize);
    return HttpPmTilesHeader(
      rootDirOffset: _readU64(view, 8),
      rootDirLength: _readU64(view, 16),
      leafDirsOffset: _readU64(view, 40),
      leafDirsLength: _readU64(view, 48),
      tileDataOffset: _readU64(view, 56),
      internalCompression: view.getUint8(97),
      tileCompression: view.getUint8(98),
      minZoom: view.getUint8(100),
      maxZoom: view.getUint8(101),
    );
  }
}

/// Web-safe HTTP Range reader for PMTiles v3 archives (zero `dart:io`).
///
/// Caches the header, root directory, and fetched leaf directories in memory.
class PmTilesHttpReader {
  PmTilesHttpReader({required this.url, http.Client? httpClient})
    : _httpClient = httpClient ?? http.Client(),
      _ownsClient = httpClient == null;

  final String url;
  final http.Client _httpClient;
  final bool _ownsClient;

  HttpPmTilesHeader? _header;
  List<HttpPmTilesEntry>? _rootEntries;
  final Map<int, List<HttpPmTilesEntry>> _leafCache = {};

  void dispose() {
    if (_ownsClient) {
      _httpClient.close();
    }
  }

  /// Ensures header and root directory are loaded and returns the header.
  Future<HttpPmTilesHeader> getHeader() async {
    final existing = _header;
    if (existing != null) return existing;
    final hdrBytes = await _fetchRange(0, HttpPmTilesHeader.headerSize - 1);
    final header = HttpPmTilesHeader.decode(hdrBytes);
    final rootRaw = await _fetchRange(
      header.rootDirOffset,
      header.rootDirOffset + header.rootDirLength - 1,
    );
    _rootEntries = parseDirectory(
      _decompress(rootRaw, header.internalCompression),
    );
    _header = header;
    return header;
  }

  /// Looks up `(z, x, y)` in the PMTiles v3 directory tree. Returns `null` if
  /// the tile does not exist in the archive.
  Future<({int offset, int length})?> lookupTile(int z, int x, int y) async {
    final header = await getHeader();
    final tileId = hilbertZxyToTileId(z, x, y);
    return _searchDirectory(tileId, _rootEntries!, header);
  }

  /// Fetches and decompresses the raw MVT bytes for `(z, x, y)`.
  Future<Uint8List?> fetchTileBytes(int z, int x, int y) async {
    final header = await getHeader();
    final loc = await lookupTile(z, x, y);
    if (loc == null || loc.length == 0) return null;
    final absOffset = header.tileDataOffset + loc.offset;
    final raw = await _fetchRange(absOffset, absOffset + loc.length - 1);
    return _decompress(raw, header.tileCompression);
  }

  Future<({int offset, int length})?> _searchDirectory(
    int tileId,
    List<HttpPmTilesEntry> entries,
    HttpPmTilesHeader header,
  ) async {
    var lo = 0;
    var hi = entries.length - 1;
    var match = -1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      final midId = entries[mid].tileId;
      if (midId == tileId) {
        match = mid;
        break;
      } else if (midId < tileId) {
        match = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    if (match < 0) return null;

    final entry = entries[match];
    if (entry.isLeaf) {
      var leaf = _leafCache[entry.offset];
      if (leaf == null) {
        final raw = await _fetchRange(
          header.leafDirsOffset + entry.offset,
          header.leafDirsOffset + entry.offset + entry.length - 1,
        );
        leaf = parseDirectory(_decompress(raw, header.internalCompression));
        _leafCache[entry.offset] = leaf;
      }
      return _searchDirectory(tileId, leaf, header);
    }

    if (tileId < entry.tileId + entry.runLength) {
      return (offset: entry.offset, length: entry.length);
    }
    return null;
  }

  Future<Uint8List> _fetchRange(int start, int endInclusive) async {
    final response = await _httpClient.get(
      Uri.parse(url),
      headers: {'Range': 'bytes=$start-$endInclusive'},
    );
    if (response.statusCode != 200 && response.statusCode != 206) {
      throw Exception(
        'HTTP ${response.statusCode} fetching PMTiles range bytes=$start-$endInclusive.',
      );
    }
    return response.bodyBytes;
  }

  static Uint8List _decompress(Uint8List raw, int compression) {
    return switch (compression) {
      HttpPmTilesHeader.compressionNone => raw,
      HttpPmTilesHeader.compressionGzip => Uint8List.fromList(
        const GZipDecoder().decodeBytes(raw),
      ),
      _ => throw UnsupportedError(
        'Unsupported PMTiles compression: $compression',
      ),
    };
  }

  /// Parses an uncompressed PMTiles v3 directory section.
  static List<HttpPmTilesEntry> parseDirectory(Uint8List buf) {
    var pos = 0;
    int readVarint() {
      var result = 0;
      var factor = 1;
      while (pos < buf.length) {
        final byte = buf[pos++];
        result += (byte & 0x7F) * factor;
        if ((byte & 0x80) == 0) return result;
        factor *= 128;
      }
      throw const FormatException('Truncated varint in PMTiles directory');
    }

    final numEntries = readVarint();
    final tileIds = List<int>.filled(numEntries, 0);
    var lastId = 0;
    for (var i = 0; i < numEntries; i++) {
      lastId += readVarint();
      tileIds[i] = lastId;
    }

    final runLengths = List<int>.filled(numEntries, 0);
    for (var i = 0; i < numEntries; i++) {
      runLengths[i] = readVarint();
    }

    final lengths = List<int>.filled(numEntries, 0);
    for (var i = 0; i < numEntries; i++) {
      lengths[i] = readVarint();
    }

    final offsets = List<int>.filled(numEntries, 0);
    for (var i = 0; i < numEntries; i++) {
      final rawOff = readVarint();
      if (rawOff == 0 && i > 0) {
        offsets[i] = offsets[i - 1] + lengths[i - 1];
      } else {
        offsets[i] = rawOff - 1;
      }
    }

    return [
      for (var i = 0; i < numEntries; i++)
        HttpPmTilesEntry(
          tileId: tileIds[i],
          offset: offsets[i],
          length: lengths[i],
          runLength: runLengths[i],
        ),
    ];
  }

  /// Hilbert curve `zxyToTileId` per PMTiles v3 Section 4.1 (Web-safe).
  static int hilbertZxyToTileId(int z, int x, int y) {
    if (z == 0) return 0;
    var acc = 0;
    var levelSize = 1;
    for (var i = 0; i < z; i++) {
      acc += levelSize * levelSize;
      levelSize *= 2;
    }
    final n = 1 << z;
    final mask = n - 1;
    var tx = x & mask;
    var ty = y & mask;
    var d = 0;
    var s = n >> 1;
    while (s > 0) {
      final rx = (tx & s) != 0 ? 1 : 0;
      final ry = (ty & s) != 0 ? 1 : 0;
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
}
