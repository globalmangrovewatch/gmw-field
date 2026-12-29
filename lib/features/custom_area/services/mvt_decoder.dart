import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

/// Decoded Mapbox Vector Tile v2 point feature in WGS84 coordinates.
class MvtPointFeature {
  const MvtPointFeature({
    required this.lon,
    required this.lat,
    required this.properties,
  });

  final double lon;
  final double lat;
  final Map<String, Object?> properties;
}

/// Minimal pure-Dart Mapbox Vector Tile (MVT v2) protobuf decoder focused on
/// `POINT` features.
///
/// Automatically excludes points lying in the tile buffer (`tx < 0`,
/// `ty < 0`, `tx >= extent`, `ty >= extent`) so adjacent tiles never
/// double-count features.
class MvtDecoder {
  const MvtDecoder._();

  static const int _geomTypePoint = 1;

  /// Decodes all point features belonging to [layerName] from uncompressed MVT
  /// bytes for slippy-map tile `(z, x, y)`.
  static List<MvtPointFeature> decodePointFeatures({
    required Uint8List bytes,
    required int z,
    required int x,
    required int y,
    required String layerName,
  }) {
    final results = <MvtPointFeature>[];
    final reader = _ProtoReader(bytes, 0, bytes.length);

    while (!reader.isAtEnd) {
      final tag = reader.readVarint();
      final field = tag >> 3;
      final wireType = tag & 0x07;
      if (field == 3 && wireType == 2) {
        final len = reader.readVarint();
        final start = reader.pos;
        final end = start + len;
        reader.pos = end;
        _decodeLayer(bytes, start, end, z, x, y, layerName, results);
      } else {
        reader.skip(wireType);
      }
    }
    return results;
  }

  static void _decodeLayer(
    Uint8List bytes,
    int start,
    int end,
    int z,
    int x,
    int y,
    String targetLayer,
    List<MvtPointFeature> out,
  ) {
    String? name;
    var extent = 4096;
    final keys = <String>[];
    final values = <Object?>[];
    final featureSlices = <(int, int)>[];

    final reader = _ProtoReader(bytes, start, end);
    while (!reader.isAtEnd) {
      final tag = reader.readVarint();
      final field = tag >> 3;
      final wireType = tag & 0x07;
      switch (field) {
        case 1 when wireType == 2:
          name = reader.readString();
        case 2 when wireType == 2:
          final len = reader.readVarint();
          featureSlices.add((reader.pos, reader.pos + len));
          reader.pos += len;
        case 3 when wireType == 2:
          keys.add(reader.readString());
        case 4 when wireType == 2:
          final len = reader.readVarint();
          final vStart = reader.pos;
          final vEnd = vStart + len;
          reader.pos = vEnd;
          values.add(_decodeValue(bytes, vStart, vEnd));
        case 5 when wireType == 0:
          extent = reader.readVarint();
        default:
          reader.skip(wireType);
      }
    }

    if (name != targetLayer) return;

    final n = 1 << z;
    for (final (fStart, fEnd) in featureSlices) {
      final fReader = _ProtoReader(bytes, fStart, fEnd);
      var geomType = 0;
      List<int> rawTags = const [];
      List<int> rawGeom = const [];

      while (!fReader.isAtEnd) {
        final tag = fReader.readVarint();
        final field = tag >> 3;
        final wireType = tag & 0x07;
        switch (field) {
          case 2 when wireType == 2:
            rawTags = fReader.readPackedVarints();
          case 3 when wireType == 0:
            geomType = fReader.readVarint();
          case 4 when wireType == 2:
            rawGeom = fReader.readPackedVarints();
          default:
            fReader.skip(wireType);
        }
      }

      if (geomType != _geomTypePoint || rawGeom.isEmpty) continue;

      final props = <String, Object?>{};
      for (var i = 0; i + 1 < rawTags.length; i += 2) {
        final kIdx = rawTags[i];
        final vIdx = rawTags[i + 1];
        if (kIdx >= 0 &&
            kIdx < keys.length &&
            vIdx >= 0 &&
            vIdx < values.length) {
          props[keys[kIdx]] = values[vIdx];
        }
      }

      // Decode MVT MoveTo commands for POINT geometry.
      var cursorX = 0;
      var cursorY = 0;
      var gIdx = 0;
      while (gIdx < rawGeom.length) {
        final cmdInt = rawGeom[gIdx++];
        final cmdId = cmdInt & 0x07;
        final count = cmdInt >> 3;
        if (cmdId != 1) break; // MoveTo only for POINT
        for (var c = 0; c < count && gIdx + 1 < rawGeom.length; c++) {
          cursorX += _zigzagDecode(rawGeom[gIdx++]);
          cursorY += _zigzagDecode(rawGeom[gIdx++]);

          // Exclude tile buffer points to prevent cross-tile double counting.
          if (cursorX < 0 ||
              cursorY < 0 ||
              cursorX >= extent ||
              cursorY >= extent) {
            continue;
          }

          final fx = x + (cursorX / extent);
          final fy = y + (cursorY / extent);
          final lon = (fx / n) * 360.0 - 180.0;
          final latRad = math.atan(_sinh(math.pi * (1.0 - 2.0 * fy / n)));
          final lat = latRad * 180.0 / math.pi;

          out.add(MvtPointFeature(lon: lon, lat: lat, properties: props));
        }
      }
    }
  }

  static Object? _decodeValue(Uint8List bytes, int start, int end) {
    final reader = _ProtoReader(bytes, start, end);
    Object? val;
    while (!reader.isAtEnd) {
      final tag = reader.readVarint();
      final field = tag >> 3;
      final wireType = tag & 0x07;
      switch (field) {
        case 1 when wireType == 2:
          val = reader.readString();
        case 2 when wireType == 5:
          val = reader.readFloat32();
        case 3 when wireType == 1:
          val = reader.readFloat64();
        case 4 when wireType == 0:
          val = reader.readVarint();
        case 5 when wireType == 0:
          val = reader.readVarint();
        case 6 when wireType == 0:
          val = _zigzagDecode(reader.readVarint());
        case 7 when wireType == 0:
          val = reader.readVarint() != 0;
        default:
          reader.skip(wireType);
      }
    }
    return val;
  }

  static int _zigzagDecode(int value) {
    // Web-safe zigzag decoding: (n >> 1) ^ -(n & 1)
    final half = value ~/ 2;
    return (value & 1) == 0 ? half : -(half + 1);
  }

  static double _sinh(double x) {
    final e = math.exp(x);
    return (e - 1.0 / e) / 2.0;
  }
}

class _ProtoReader {
  _ProtoReader(this.bytes, this.pos, this.end);

  final Uint8List bytes;
  int pos;
  final int end;

  bool get isAtEnd => pos >= end;

  int readVarint() {
    var result = 0;
    var factor = 1;
    while (pos < end) {
      final byte = bytes[pos++];
      result += (byte & 0x7F) * factor;
      if ((byte & 0x80) == 0) return result;
      factor *= 128;
    }
    return result;
  }

  List<int> readPackedVarints() {
    final len = readVarint();
    final limit = math.min(end, pos + len);
    final out = <int>[];
    while (pos < limit) {
      out.add(readVarint());
    }
    return out;
  }

  String readString() {
    final len = readVarint();
    final limit = math.min(end, pos + len);
    final str = utf8.decode(bytes.sublist(pos, limit), allowMalformed: true);
    pos = limit;
    return str;
  }

  double readFloat32() {
    final view = ByteData.sublistView(bytes, pos, pos + 4);
    pos += 4;
    return view.getFloat32(0, Endian.little);
  }

  double readFloat64() {
    final view = ByteData.sublistView(bytes, pos, pos + 8);
    pos += 8;
    return view.getFloat64(0, Endian.little);
  }

  void skip(int wireType) {
    switch (wireType) {
      case 0:
        readVarint();
      case 1:
        pos = math.min(end, pos + 8);
      case 2:
        final len = readVarint();
        pos = math.min(end, pos + len);
      case 5:
        pos = math.min(end, pos + 4);
      default:
        pos = end;
    }
  }
}
