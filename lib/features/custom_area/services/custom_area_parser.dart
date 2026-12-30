import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:gmw_mobile/features/custom_area/models/custom_area.dart';
import 'package:gmw_mobile/features/stats/services/stats_db_platform.dart';
import 'package:xml/xml.dart';

/// User-facing format/validation error thrown when parsing uploaded files.
class CustomAreaFormatException implements Exception {
  const CustomAreaFormatException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Pure-Dart, cross-platform parser supporting GeoJSON, KML, KMZ, GeoPackage
/// (`.gpkg`), and zipped Shapefiles (`.zip`).
///
/// Combines all polygon/multipolygon features into a single WGS84
/// [GeoMultiPolygon].
class CustomAreaParser {
  const CustomAreaParser._();

  /// Soft warning threshold (confirm with estimated chunk count).
  static const double warnAreaKm2 = 2500.0;

  /// Hard client-side cap to protect mobile memory and bandwidth.
  static const double maxAreaKm2 = 10000.0;

  static Future<
    ({
      GeoMultiPolygon geometry,
      String suggestedName,
      CustomAreaSourceType sourceType,
    })
  >
  parseBytes({required Uint8List bytes, required String fileName}) async {
    final lowerName = fileName.toLowerCase();
    final baseName = _stripExtension(fileName);

    final List<GeoPolygonRings> polygons;
    final CustomAreaSourceType sourceType;
    String? featureName;

    if (lowerName.endsWith('.geojson') || lowerName.endsWith('.json')) {
      sourceType = CustomAreaSourceType.geojson;
      final parsed = _parseGeoJson(utf8.decode(bytes, allowMalformed: true));
      polygons = parsed.polygons;
      featureName = parsed.suggestedName;
    } else if (lowerName.endsWith('.kml')) {
      sourceType = CustomAreaSourceType.kml;
      final parsed = _parseKml(utf8.decode(bytes, allowMalformed: true));
      polygons = parsed.polygons;
      featureName = parsed.suggestedName;
    } else if (lowerName.endsWith('.kmz')) {
      sourceType = CustomAreaSourceType.kmz;
      final parsed = _parseKmz(bytes);
      polygons = parsed.polygons;
      featureName = parsed.suggestedName;
    } else if (lowerName.endsWith('.gpkg')) {
      sourceType = CustomAreaSourceType.gpkg;
      polygons = await _parseGeoPackage(bytes);
    } else if (lowerName.endsWith('.zip')) {
      sourceType = CustomAreaSourceType.shapefileZip;
      polygons = _parseShapefileZip(bytes);
    } else {
      throw const CustomAreaFormatException(
        'Unsupported file format. Upload .geojson, .kml, .kmz, .gpkg, or a zipped Shapefile (.zip).',
      );
    }

    final geometry = GeoMultiPolygon(polygons: polygons);
    if (geometry.isEmpty) {
      throw const CustomAreaFormatException(
        'No polygon geometries were found in the uploaded file.',
      );
    }
    if (!geometry.overlapsGmwLatRange()) {
      throw const CustomAreaFormatException(
        'Uploaded area lies outside the Global Mangrove Watch latitude range (39°S–35°N).',
      );
    }

    final suggested = (featureName != null && featureName.trim().isNotEmpty)
        ? featureName.trim()
        : (baseName.isNotEmpty ? baseName : sourceType.label);

    return (
      geometry: geometry,
      suggestedName: suggested,
      sourceType: sourceType,
    );
  }

  static String _stripExtension(String fileName) {
    final slash = fileName.lastIndexOf('/');
    final bslash = fileName.lastIndexOf('\\');
    final start = slash > bslash ? slash + 1 : bslash + 1;
    final clean = fileName.substring(start);
    final dot = clean.lastIndexOf('.');
    return (dot > 0 ? clean.substring(0, dot) : clean).replaceAll('_', ' ');
  }

  // ---------------------------------------------------------------------------
  // 1. GeoJSON
  // ---------------------------------------------------------------------------

  static ({List<GeoPolygonRings> polygons, String? suggestedName})
  _parseGeoJson(String source) {
    final Object? decoded;
    try {
      decoded = jsonDecode(source);
    } catch (e) {
      throw CustomAreaFormatException('Invalid GeoJSON file: $e');
    }
    if (decoded is! Map<String, Object?>) {
      throw const CustomAreaFormatException(
        'GeoJSON root must be a JSON object.',
      );
    }

    final polygons = <GeoPolygonRings>[];
    String? suggestedName;

    void visitGeometry(Map<String, Object?> geom) {
      final type = geom['type'] as String?;
      switch (type) {
        case 'Polygon':
          final coords = geom['coordinates'] as List<Object?>? ?? const [];
          final poly = _geoJsonRingsToPolygon(coords);
          if (poly != null) polygons.add(poly);
        case 'MultiPolygon':
          final coords = geom['coordinates'] as List<Object?>? ?? const [];
          for (final item in coords) {
            if (item is List<Object?>) {
              final poly = _geoJsonRingsToPolygon(item);
              if (poly != null) polygons.add(poly);
            }
          }
        case 'GeometryCollection':
          final geoms = geom['geometries'] as List<Object?>? ?? const [];
          for (final g in geoms) {
            if (g is Map<String, Object?>) visitGeometry(g);
          }
      }
    }

    final rootType = decoded['type'] as String?;
    switch (rootType) {
      case 'FeatureCollection':
        final features = decoded['features'] as List<Object?>? ?? const [];
        for (final f in features) {
          if (f is Map<String, Object?>) {
            final before = polygons.length;
            final geom = f['geometry'];
            if (geom is Map<String, Object?>) visitGeometry(geom);
            if (polygons.length > before && suggestedName == null) {
              final props = f['properties'];
              if (props is Map<String, Object?>) {
                final name = props['name'] ?? props['NAME'] ?? props['Name'];
                if (name is String && name.trim().isNotEmpty) {
                  suggestedName = name.trim();
                }
              }
            }
          }
        }
      case 'Feature':
        final props = decoded['properties'];
        if (props is Map<String, Object?>) {
          final name = props['name'] ?? props['NAME'] ?? props['Name'];
          if (name is String && name.trim().isNotEmpty) {
            suggestedName = name.trim();
          }
        }
        final geom = decoded['geometry'];
        if (geom is Map<String, Object?>) visitGeometry(geom);
      default:
        visitGeometry(decoded);
    }

    return (polygons: polygons, suggestedName: suggestedName);
  }

  static GeoPolygonRings? _geoJsonRingsToPolygon(List<Object?> ringsRaw) {
    if (ringsRaw.isEmpty) return null;
    List<LonLat> parseRing(Object? rawRing) {
      if (rawRing is! List<Object?>) return const [];
      final pts = <LonLat>[];
      for (final coord in rawRing) {
        if (coord is List<Object?> && coord.length >= 2) {
          final lon = (coord[0] as num?)?.toDouble();
          final lat = (coord[1] as num?)?.toDouble();
          if (lon != null && lat != null) {
            pts.add((lon: lon, lat: lat));
          }
        }
      }
      return pts;
    }

    final exterior = parseRing(ringsRaw.first);
    if (exterior.length < 3) return null;
    final holes = <List<LonLat>>[
      for (var i = 1; i < ringsRaw.length; i++)
        if (parseRing(ringsRaw[i]).length >= 3) parseRing(ringsRaw[i]),
    ];
    final poly = GeoPolygonRings(exterior: exterior, holes: holes);
    return poly.isValid ? poly : null;
  }

  // ---------------------------------------------------------------------------
  // 2. KML & 3. KMZ
  // ---------------------------------------------------------------------------

  static ({List<GeoPolygonRings> polygons, String? suggestedName}) _parseKml(
    String source,
  ) {
    final XmlDocument doc;
    try {
      doc = XmlDocument.parse(source);
    } catch (e) {
      throw CustomAreaFormatException('Invalid KML XML: $e');
    }

    String? suggestedName;
    for (final el in doc.descendants.whereType<XmlElement>()) {
      if (el.name.local.toLowerCase() == 'name') {
        final text = el.innerText.trim();
        if (text.isNotEmpty) {
          suggestedName = text;
          break;
        }
      }
    }

    final polygons = <GeoPolygonRings>[];
    for (final polyEl in doc.descendants.whereType<XmlElement>()) {
      if (polyEl.name.local.toLowerCase() != 'polygon') continue;

      List<LonLat> exterior = const [];
      final holes = <List<LonLat>>[];

      for (final child in polyEl.children.whereType<XmlElement>()) {
        final local = child.name.local.toLowerCase();
        if (local == 'outerboundaryis') {
          exterior = _extractKmlCoordinates(child);
        } else if (local == 'innerboundaryis') {
          final hole = _extractKmlCoordinates(child);
          if (hole.length >= 3) holes.add(hole);
        }
      }
      if (exterior.length >= 3) {
        final poly = GeoPolygonRings(exterior: exterior, holes: holes);
        if (poly.isValid) polygons.add(poly);
      }
    }

    return (polygons: polygons, suggestedName: suggestedName);
  }

  static List<LonLat> _extractKmlCoordinates(XmlElement boundaryEl) {
    for (final desc in boundaryEl.descendants.whereType<XmlElement>()) {
      if (desc.name.local.toLowerCase() == 'coordinates') {
        final tokens = desc.innerText.trim().split(RegExp(r'\s+'));
        final pts = <LonLat>[];
        for (final token in tokens) {
          if (token.isEmpty) continue;
          final parts = token.split(',');
          if (parts.length < 2) continue;
          final lon = double.tryParse(parts[0].trim());
          final lat = double.tryParse(parts[1].trim());
          if (lon != null && lat != null) {
            pts.add((lon: lon, lat: lat));
          }
        }
        return pts;
      }
    }
    return const [];
  }

  static ({List<GeoPolygonRings> polygons, String? suggestedName}) _parseKmz(
    Uint8List bytes,
  ) {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } catch (e) {
      throw CustomAreaFormatException('Invalid KMZ archive: $e');
    }

    ArchiveFile? kmlFile;
    for (final file in archive.files) {
      if (!file.isFile) continue;
      final lower = file.name.toLowerCase();
      if (lower == 'doc.kml' || lower.endsWith('/doc.kml')) {
        kmlFile = file;
        break;
      }
      if (lower.endsWith('.kml') && kmlFile == null) {
        kmlFile = file;
      }
    }
    if (kmlFile == null) {
      throw const CustomAreaFormatException(
        'KMZ archive does not contain a .kml file.',
      );
    }
    final contentBytes = kmlFile.content;
    return _parseKml(utf8.decode(contentBytes, allowMalformed: true));
  }

  // ---------------------------------------------------------------------------
  // 4. GeoPackage (.gpkg)
  // ---------------------------------------------------------------------------

  static Future<List<GeoPolygonRings>> _parseGeoPackage(Uint8List bytes) async {
    return withReadOnlySqliteBytes(bytes, (db) {
      final hasCols = db.select(
        "SELECT name FROM sqlite_master WHERE type='table' AND name='gpkg_geometry_columns'",
      );
      if (hasCols.isEmpty) {
        throw const CustomAreaFormatException(
          'Invalid GeoPackage: missing gpkg_geometry_columns table.',
        );
      }

      final featureTables = db.select('''
        SELECT gc.table_name, gc.column_name, gc.srs_id
        FROM gpkg_geometry_columns gc
        JOIN gpkg_contents c ON c.table_name = gc.table_name
        WHERE c.data_type = 'features'
        ''');
      if (featureTables.isEmpty) {
        throw const CustomAreaFormatException(
          'GeoPackage contains no vector feature layers.',
        );
      }

      final srsDefs = <int, String>{};
      final hasSrs = db.select(
        "SELECT name FROM sqlite_master WHERE type='table' AND name='gpkg_spatial_ref_sys'",
      );
      if (hasSrs.isNotEmpty) {
        for (final row in db.select(
          'SELECT srs_id, definition FROM gpkg_spatial_ref_sys',
        )) {
          final id = row['srs_id'] as int?;
          final def = row['definition'] as String?;
          if (id != null && def != null) srsDefs[id] = def;
        }
      }

      final polygons = <GeoPolygonRings>[];
      for (final row in featureTables) {
        final tableName = row['table_name'] as String;
        final columnName = row['column_name'] as String;
        final srsId = row['srs_id'] as int? ?? 4326;

        if (srsId != 4326 && srsId != 0 && srsId != -1) {
          final def = (srsDefs[srsId] ?? '').toUpperCase();
          final isGeographic =
              def.contains('GEOGCS[') && !def.contains('PROJCS[');
          if (!isGeographic) {
            throw CustomAreaFormatException(
              'GeoPackage uses a projected CRS (SRID $srsId). Please export in WGS84 (EPSG:4326).',
            );
          }
        }

        final safeTable = tableName.replaceAll('"', '""');
        final safeCol = columnName.replaceAll('"', '""');
        final geomRows = db.select(
          'SELECT "$safeCol" AS g FROM "$safeTable" WHERE "$safeCol" IS NOT NULL',
        );
        for (final gRow in geomRows) {
          final raw = gRow['g'];
          if (raw is Uint8List) {
            polygons.addAll(_decodeGpkgGeometry(raw));
          }
        }
      }

      return polygons;
    });
  }

  static List<GeoPolygonRings> _decodeGpkgGeometry(Uint8List blob) {
    if (blob.length < 8) return const [];
    // Verify 'GP' magic header.
    if (blob[0] != 0x47 || blob[1] != 0x50) {
      return _decodeWkb(blob, 0);
    }
    final flags = blob[3];
    final isEmpty = (flags & 0x10) != 0;
    if (isEmpty) return const [];
    final envIndicator = (flags >> 1) & 0x07;
    final envBytes = switch (envIndicator) {
      0 => 0,
      1 => 32,
      2 => 48,
      3 => 48,
      4 => 64,
      _ => 0,
    };
    final wkbOffset = 8 + envBytes;
    if (wkbOffset >= blob.length) return const [];
    return _decodeWkb(blob, wkbOffset);
  }

  static List<GeoPolygonRings> _decodeWkb(Uint8List data, int startOffset) {
    final view = ByteData.sublistView(data);
    var pos = startOffset;
    final polygons = <GeoPolygonRings>[];

    void readGeometry() {
      if (pos + 5 > data.length) return;
      final endian = view.getUint8(pos) == 1 ? Endian.little : Endian.big;
      pos += 1;
      var rawType = view.getUint32(pos, endian);
      pos += 4;

      final hasEwkbSrid = (rawType & 0x20000000) != 0;
      final hasZ =
          (rawType & 0x80000000) != 0 ||
          ((rawType ~/ 1000) % 10 == 1 || (rawType ~/ 1000) % 10 == 3);
      final hasM =
          (rawType & 0x40000000) != 0 ||
          ((rawType ~/ 1000) % 10 == 2 || (rawType ~/ 1000) % 10 == 3);
      if (hasEwkbSrid) pos += 4;

      rawType = (rawType & 0x0FFFFFFF) % 1000;
      final stride = 16 + (hasZ ? 8 : 0) + (hasM ? 8 : 0);

      List<LonLat> readRing() {
        if (pos + 4 > data.length) return const [];
        final count = view.getUint32(pos, endian);
        pos += 4;
        final pts = <LonLat>[];
        for (var i = 0; i < count; i++) {
          if (pos + stride > data.length) break;
          final x = view.getFloat64(pos, endian);
          final y = view.getFloat64(pos + 8, endian);
          pos += stride;
          pts.add((lon: x, lat: y));
        }
        return pts;
      }

      if (rawType == 3) {
        // Polygon
        if (pos + 4 > data.length) return;
        final numRings = view.getUint32(pos, endian);
        pos += 4;
        if (numRings == 0) return;
        final exterior = readRing();
        final holes = <List<LonLat>>[
          for (var r = 1; r < numRings; r++) readRing(),
        ];
        final poly = GeoPolygonRings(exterior: exterior, holes: holes);
        if (poly.isValid) polygons.add(poly);
      } else if (rawType == 6 || rawType == 7) {
        // MultiPolygon or GeometryCollection
        if (pos + 4 > data.length) return;
        final count = view.getUint32(pos, endian);
        pos += 4;
        for (var i = 0; i < count; i++) {
          readGeometry();
        }
      }
    }

    readGeometry();
    return polygons;
  }

  // ---------------------------------------------------------------------------
  // 5. Zipped Shapefile (.zip)
  // ---------------------------------------------------------------------------

  static List<GeoPolygonRings> _parseShapefileZip(Uint8List bytes) {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } catch (e) {
      throw CustomAreaFormatException('Invalid ZIP archive: $e');
    }

    ArchiveFile? shpFile;
    ArchiveFile? prjFile;
    for (final file in archive.files) {
      if (!file.isFile) continue;
      final lower = file.name.toLowerCase();
      if (lower.endsWith('.shp') && shpFile == null) {
        shpFile = file;
      } else if (lower.endsWith('.prj') && prjFile == null) {
        prjFile = file;
      }
    }

    if (shpFile == null) {
      throw const CustomAreaFormatException(
        'ZIP archive does not contain a .shp Shapefile.',
      );
    }

    if (prjFile != null) {
      final prjText = utf8
          .decode(prjFile.content, allowMalformed: true)
          .toUpperCase();
      if (prjText.contains('PROJCS[')) {
        throw const CustomAreaFormatException(
          'Shapefile uses a projected coordinate system. Please reproject to WGS84 (EPSG:4326).',
        );
      }
    }

    final shpBytes = Uint8List.fromList(shpFile.content);
    if (shpBytes.length < 100) {
      throw const CustomAreaFormatException('Invalid .shp file (too short).');
    }
    final view = ByteData.sublistView(shpBytes);
    final magic = view.getInt32(0, Endian.big);
    if (magic != 9994) {
      throw const CustomAreaFormatException(
        'Invalid .shp file header magic number.',
      );
    }

    final polygons = <GeoPolygonRings>[];
    var pos = 100;
    while (pos + 8 <= shpBytes.length) {
      final contentLenWords = view.getInt32(pos + 4, Endian.big);
      final recordStart = pos + 8;
      final recordLen = contentLenWords * 2;
      final recordEnd = recordStart + recordLen;
      if (recordEnd > shpBytes.length || recordLen < 4) break;

      final shapeType = view.getInt32(recordStart, Endian.little);
      if (shapeType == 5 || shapeType == 15 || shapeType == 25) {
        // Polygon, PolygonZ, PolygonM
        if (recordLen >= 44) {
          final numParts = view.getInt32(recordStart + 36, Endian.little);
          final numPoints = view.getInt32(recordStart + 40, Endian.little);
          final partsStart = recordStart + 44;
          final pointsStart = partsStart + numParts * 4;
          if (numParts > 0 &&
              numPoints >= 3 &&
              pointsStart + numPoints * 16 <= recordEnd) {
            final partIndices = [
              for (var i = 0; i < numParts; i++)
                view.getInt32(partsStart + i * 4, Endian.little),
            ];
            final rings = <List<LonLat>>[];
            for (var pIdx = 0; pIdx < numParts; pIdx++) {
              final start = partIndices[pIdx];
              final end = (pIdx + 1 < numParts)
                  ? partIndices[pIdx + 1]
                  : numPoints;
              if (start < 0 || end > numPoints || end - start < 3) continue;
              final ring = <LonLat>[
                for (var ptIdx = start; ptIdx < end; ptIdx++)
                  (
                    lon: view.getFloat64(
                      pointsStart + ptIdx * 16,
                      Endian.little,
                    ),
                    lat: view.getFloat64(
                      pointsStart + ptIdx * 16 + 8,
                      Endian.little,
                    ),
                  ),
              ];
              rings.add(ring);
            }
            polygons.addAll(_classifyShapefileRings(rings));
          }
        }
      }

      pos = recordEnd;
    }

    return polygons;
  }

  /// Classifies Shapefile rings into exterior rings (clockwise, signed area < 0)
  /// and holes (counter-clockwise, signed area > 0).
  static List<GeoPolygonRings> _classifyShapefileRings(
    List<List<LonLat>> rings,
  ) {
    if (rings.isEmpty) return const [];
    final exteriors = <List<LonLat>>[];
    final holes = <List<LonLat>>[];

    for (final ring in rings) {
      final signed = _signedRingArea(ring);
      if (signed <= 0) {
        exteriors.add(ring);
      } else {
        holes.add(ring);
      }
    }

    // If a file saved all rings CCW without obeying ESRI winding, treat all as exteriors.
    if (exteriors.isEmpty) {
      return [
        for (final r in rings)
          if (GeoPolygonRings(exterior: r).isValid)
            GeoPolygonRings(exterior: r),
      ];
    }

    final holeLists = [
      for (var i = 0; i < exteriors.length; i++) <List<LonLat>>[],
    ];
    for (final hole in holes) {
      final probe = hole.first;
      var assigned = false;
      for (var i = 0; i < exteriors.length; i++) {
        if (_pointInRingSimple(probe.lon, probe.lat, exteriors[i])) {
          holeLists[i].add(hole);
          assigned = true;
          break;
        }
      }
      if (!assigned && hole.length >= 3) {
        exteriors.add(hole);
        holeLists.add(<List<LonLat>>[]);
      }
    }

    return [
      for (var i = 0; i < exteriors.length; i++)
        if (GeoPolygonRings(
          exterior: exteriors[i],
          holes: holeLists[i],
        ).isValid)
          GeoPolygonRings(exterior: exteriors[i], holes: holeLists[i]),
    ];
  }

  static double _signedRingArea(List<LonLat> ring) {
    var sum = 0.0;
    for (var i = 0; i < ring.length; i++) {
      final a = ring[i];
      final b = ring[(i + 1) % ring.length];
      sum += a.lon * b.lat - b.lon * a.lat;
    }
    return sum / 2.0;
  }

  static bool _pointInRingSimple(double lon, double lat, List<LonLat> ring) {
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
}
