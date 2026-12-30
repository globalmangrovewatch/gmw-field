import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gmw_mobile/core/constants/gmw_aois.dart';
import 'package:gmw_mobile/core/models/geo_bbox.dart';
import 'package:gmw_mobile/core/theme/gmw_theme.dart';
import 'package:gmw_mobile/features/custom_area/models/custom_area.dart';
import 'package:gmw_mobile/features/custom_area/providers/custom_area_provider.dart';
import 'package:gmw_mobile/features/custom_area/services/alerts_pmtiles_analyzer.dart';
import 'package:gmw_mobile/features/custom_area/services/custom_area_parser.dart';
import 'package:gmw_mobile/features/custom_area/services/mvt_decoder.dart';
import 'package:gmw_mobile/features/custom_area/services/pmtiles_http_reader.dart';
import 'package:gmw_mobile/features/custom_area/services/zarr_extent_analyzer.dart';
import 'package:gmw_mobile/features/custom_area/widgets/custom_area_widgets.dart';
import 'package:gmw_mobile/features/map/models/map_layer_state.dart';
import 'package:gmw_mobile/features/map/providers/map_state_provider.dart';
import 'package:gmw_mobile/features/map/screens/map_screen.dart';
import 'package:gmw_mobile/features/map/widgets/top_status_bar.dart';
import 'package:gmw_mobile/features/offline_packs/models/offline_pack.dart';
import 'package:gmw_mobile/features/offline_packs/providers/offline_packs_provider.dart';
import 'package:gmw_mobile/features/stats/services/gmw_pdf_report_builder.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:sqlite3/sqlite3.dart';

void main() {
  group('GeoMultiPolygon & Area', () {
    test('1°x1° equatorial square approximates 12,364 km² (spherical)', () {
      final box = GeoMultiPolygon.fromBbox(
        const GeoBbox(west: 0.0, south: 0.0, east: 1.0, north: 1.0),
      );
      expect(box.areaKm2, closeTo(12364.0, 20.0));
      expect(box.containsPoint(0.5, 0.5), isTrue);
      expect(box.containsPoint(1.5, 0.5), isFalse);
      expect(box.overlapsGmwLatRange(), isTrue);
    });

    test('hole reduces area and excludes interior point', () {
      final outer = GeoPolygonRings(
        exterior: const [
          (lon: 89.0, lat: 21.0),
          (lon: 89.2, lat: 21.0),
          (lon: 89.2, lat: 21.2),
          (lon: 89.0, lat: 21.2),
        ],
      );
      final withHole = GeoPolygonRings(
        exterior: outer.exterior,
        holes: const [
          [
            (lon: 89.05, lat: 21.05),
            (lon: 89.15, lat: 21.05),
            (lon: 89.15, lat: 21.15),
            (lon: 89.05, lat: 21.15),
          ],
        ],
      );
      final multi = GeoMultiPolygon(polygons: [withHole]);
      expect(multi.areaKm2, lessThan(outer.areaKm2));
      expect(multi.containsPoint(89.02, 21.02), isTrue);
      expect(multi.containsPoint(89.10, 21.10), isFalse);
    });
  });

  group('CustomAreaParser', () {
    test(
      'parses GeoJSON FeatureCollection combining polygons & ignoring Point',
      () async {
        final geojson = jsonEncode({
          'type': 'FeatureCollection',
          'features': [
            {
              'type': 'Feature',
              'properties': {'name': 'Ignore Me'},
              'geometry': {
                'type': 'Point',
                'coordinates': [89.0, 22.0],
              },
            },
            {
              'type': 'Feature',
              'properties': {'name': 'Sundarbans Site'},
              'geometry': {
                'type': 'Polygon',
                'coordinates': [
                  [
                    [89.0, 21.8],
                    [89.1, 21.8],
                    [89.1, 21.9],
                    [89.0, 21.9],
                    [89.0, 21.8],
                  ],
                ],
              },
            },
            {
              'type': 'Feature',
              'properties': {'name': 'Second Patch'},
              'geometry': {
                'type': 'MultiPolygon',
                'coordinates': [
                  [
                    [
                      [89.2, 21.8],
                      [89.3, 21.8],
                      [89.3, 21.9],
                      [89.2, 21.9],
                      [89.2, 21.8],
                    ],
                  ],
                ],
              },
            },
          ],
        });

        final parsed = await CustomAreaParser.parseBytes(
          bytes: Uint8List.fromList(utf8.encode(geojson)),
          fileName: 'site.geojson',
        );
        expect(parsed.sourceType, CustomAreaSourceType.geojson);
        expect(parsed.suggestedName, 'Sundarbans Site');
        expect(parsed.geometry.polygons, hasLength(2));
      },
    );

    test('parses KML and KMZ with innerBoundaryIs hole', () async {
      const kml = '''<?xml version="1.0" encoding="UTF-8"?>
<kml xmlns="http://www.opengis.net/kml/2.2">
  <Document>
    <name>Estuary Plot</name>
    <Placemark>
      <MultiGeometry>
        <Polygon>
          <outerBoundaryIs>
            <LinearRing>
              <coordinates>
                89.0,21.5,0 89.2,21.5,0 89.2,21.7,0 89.0,21.7,0 89.0,21.5,0
              </coordinates>
            </LinearRing>
          </outerBoundaryIs>
          <innerBoundaryIs>
            <LinearRing>
              <coordinates>
                89.05,21.55,0 89.10,21.55,0 89.10,21.60,0 89.05,21.60,0 89.05,21.55,0
              </coordinates>
            </LinearRing>
          </innerBoundaryIs>
        </Polygon>
      </MultiGeometry>
    </Placemark>
  </Document>
</kml>''';

      final kmlBytes = Uint8List.fromList(utf8.encode(kml));
      final parsedKml = await CustomAreaParser.parseBytes(
        bytes: kmlBytes,
        fileName: 'estuary.kml',
      );
      expect(parsedKml.sourceType, CustomAreaSourceType.kml);
      expect(parsedKml.suggestedName, 'Estuary Plot');
      expect(parsedKml.geometry.polygons.single.holes, hasLength(1));

      final archive = Archive()
        ..addFile(ArchiveFile('doc.kml', kmlBytes.length, kmlBytes));
      final kmzBytes = Uint8List.fromList(ZipEncoder().encode(archive));
      final parsedKmz = await CustomAreaParser.parseBytes(
        bytes: kmzBytes,
        fileName: 'estuary.kmz',
      );
      expect(parsedKmz.sourceType, CustomAreaSourceType.kmz);
      expect(parsedKmz.geometry.polygons, hasLength(1));
    });

    test('parses GeoPackage (.gpkg) with GP header + WKB Polygon', () async {
      final tmpDir = await Directory.systemTemp.createTemp('gmw_gpkg_test_');
      final gpkgFile = File('${tmpDir.path}/plots.gpkg');
      final db = sqlite3.open(gpkgFile.path);
      db.execute('''
        CREATE TABLE gpkg_spatial_ref_sys (
          srs_id INTEGER PRIMARY KEY,
          definition TEXT NOT NULL
        );
        INSERT INTO gpkg_spatial_ref_sys VALUES (4326, 'GEOGCS["WGS 84"]');
        CREATE TABLE gpkg_contents (
          table_name TEXT PRIMARY KEY,
          data_type TEXT NOT NULL
        );
        INSERT INTO gpkg_contents VALUES ('plots', 'features');
        CREATE TABLE gpkg_geometry_columns (
          table_name TEXT NOT NULL,
          column_name TEXT NOT NULL,
          srs_id INTEGER NOT NULL
        );
        INSERT INTO gpkg_geometry_columns VALUES ('plots', 'geom', 4326);
        CREATE TABLE plots (id INTEGER PRIMARY KEY, geom BLOB);
      ''');

      // Build GP header (8 bytes, no envelope) + little-endian WKB Polygon
      final blob = ByteData(8 + 1 + 4 + 4 + 4 + 5 * 16);
      var off = 0;
      blob
        ..setUint8(off++, 0x47) // 'G'
        ..setUint8(off++, 0x50) // 'P'
        ..setUint8(off++, 0) // version
        ..setUint8(off++, 0); // flags: no envelope, LE
      blob.setInt32(off, 4326, Endian.little);
      off += 4;
      blob.setUint8(off++, 1); // WKB LE
      blob.setUint32(off, 3, Endian.little); // Polygon
      off += 4;
      blob.setUint32(off, 1, Endian.little); // 1 ring
      off += 4;
      blob.setUint32(off, 5, Endian.little); // 5 points
      off += 4;
      for (final pt in const [
        (89.0, 21.8),
        (89.1, 21.8),
        (89.1, 21.9),
        (89.0, 21.9),
        (89.0, 21.8),
      ]) {
        blob.setFloat64(off, pt.$1, Endian.little);
        off += 8;
        blob.setFloat64(off, pt.$2, Endian.little);
        off += 8;
      }
      db.execute('INSERT INTO plots (id, geom) VALUES (1, ?)', [
        blob.buffer.asUint8List(),
      ]);
      db.close();
      final gpkgBytes = await gpkgFile.readAsBytes();
      await tmpDir.delete(recursive: true);

      final parsed = await CustomAreaParser.parseBytes(
        bytes: gpkgBytes,
        fileName: 'plots.gpkg',
      );
      expect(parsed.sourceType, CustomAreaSourceType.gpkg);
      expect(parsed.geometry.polygons, hasLength(1));
      expect(parsed.geometry.containsPoint(89.05, 21.85), isTrue);
    });

    test('rejects GeoPackage (.gpkg) with projected CRS (SRID 3857)', () async {
      final tmpDir = await Directory.systemTemp.createTemp(
        'gmw_gpkg_proj_test_',
      );
      final gpkgFile = File('${tmpDir.path}/proj.gpkg');
      final db = sqlite3.open(gpkgFile.path);
      db.execute('''
        CREATE TABLE gpkg_spatial_ref_sys (
          srs_id INTEGER PRIMARY KEY,
          definition TEXT NOT NULL
        );
        INSERT INTO gpkg_spatial_ref_sys VALUES (
          3857,
          'PROJCS["WGS 84 / Pseudo-Mercator",GEOGCS["WGS 84"]]'
        );
        CREATE TABLE gpkg_contents (
          table_name TEXT PRIMARY KEY,
          data_type TEXT NOT NULL
        );
        INSERT INTO gpkg_contents VALUES ('plots', 'features');
        CREATE TABLE gpkg_geometry_columns (
          table_name TEXT NOT NULL,
          column_name TEXT NOT NULL,
          srs_id INTEGER NOT NULL
        );
        INSERT INTO gpkg_geometry_columns VALUES ('plots', 'geom', 3857);
        CREATE TABLE plots (id INTEGER PRIMARY KEY, geom BLOB);
      ''');
      db.close();
      final gpkgBytes = await gpkgFile.readAsBytes();
      await tmpDir.delete(recursive: true);

      expect(
        () => CustomAreaParser.parseBytes(
          bytes: gpkgBytes,
          fileName: 'proj.gpkg',
        ),
        throwsA(isA<CustomAreaFormatException>()),
      );
    });

    test('parses zipped Shapefile (.zip) and rejects projected .prj', () async {
      const recordLenWords = (44 + 4 + 5 * 16) ~/ 2;
      final shpBytes = Uint8List(100 + 8 + recordLenWords * 2);
      final view = ByteData.sublistView(shpBytes);
      view.setInt32(0, 9994, Endian.big); // Shapefile magic
      var pos = 100;
      view.setInt32(pos, 1, Endian.big); // rec num
      view.setInt32(pos + 4, recordLenWords, Endian.big);
      final recStart = pos + 8;
      view.setInt32(recStart, 5, Endian.little); // Polygon
      view.setInt32(recStart + 36, 1, Endian.little); // numParts
      view.setInt32(recStart + 40, 5, Endian.little); // numPoints
      view.setInt32(recStart + 44, 0, Endian.little); // part 0 start
      var ptOff = recStart + 48;
      // Clockwise exterior ring
      for (final pt in const [
        (89.0, 21.8),
        (89.0, 21.9),
        (89.1, 21.9),
        (89.1, 21.8),
        (89.0, 21.8),
      ]) {
        view.setFloat64(ptOff, pt.$1, Endian.little);
        view.setFloat64(ptOff + 8, pt.$2, Endian.little);
        ptOff += 16;
      }

      final wgsPrj = utf8.encode('GEOGCS["WGS 84"]');
      final validZip = Uint8List.fromList(
        ZipEncoder().encode(
          Archive()
            ..addFile(ArchiveFile('plot.shp', shpBytes.length, shpBytes))
            ..addFile(ArchiveFile('plot.prj', wgsPrj.length, wgsPrj)),
        ),
      );
      final parsed = await CustomAreaParser.parseBytes(
        bytes: validZip,
        fileName: 'plot.zip',
      );
      expect(parsed.sourceType, CustomAreaSourceType.shapefileZip);
      expect(parsed.geometry.polygons, hasLength(1));

      final utmPrj = utf8.encode('PROJCS["UTM Zone 45"]');
      final projZip = Uint8List.fromList(
        ZipEncoder().encode(
          Archive()
            ..addFile(ArchiveFile('plot.shp', shpBytes.length, shpBytes))
            ..addFile(ArchiveFile('plot.prj', utmPrj.length, utmPrj)),
        ),
      );
      expect(
        () => CustomAreaParser.parseBytes(bytes: projZip, fileName: 'plot.zip'),
        throwsA(isA<CustomAreaFormatException>()),
      );
    });
  });

  group('ZarrExtentAnalyzer', () {
    test(
      'parseShardIndex decodes Web-safe uint32 pairs and skips sentinels',
      () {
        final bytes = Uint8List(ZarrExtentAnalyzer.shardIndexBytes);
        bytes.fillRange(0, ZarrExtentAnalyzer.shardIndexBytes - 4, 0xFF);
        final view = ByteData.sublistView(bytes);
        // Set inner chunk (iy=2, ix=3) -> offset=1207703, nbytes=175679
        const base = (2 * 8 + 3) * 16;
        view.setUint32(base, 1207703, Endian.little);
        view.setUint32(base + 4, 0, Endian.little);
        view.setUint32(base + 8, 175679, Endian.little);
        view.setUint32(base + 12, 0, Endian.little);

        final entries = ZarrExtentAnalyzer.parseShardIndex(bytes);
        expect(entries, hasLength(1));
        expect(entries.single.iy, 2);
        expect(entries.single.ix, 3);
        expect(entries.single.offset, 1207703);
        expect(entries.single.nbytes, 175679);
      },
    );

    test(
      'accumulateChunk builds exact 41-year extent and 41x41 gain/loss matrix',
      () {
        const size = 4;
        const plane = size * size;
        final chunk = Uint8List(41 * plane);
        final mask = Uint8List(plane);
        // Mask pixel 0 (persistent 1985..2025) and pixel 1 (gained in 2000, lost in 2020)
        mask[0] = 1;
        mask[1] = 1;
        for (var t = 0; t < 41; t++) {
          chunk[t * plane + 0] = 1;
          if (t >= 15 && t < 35) {
            chunk[t * plane + 1] = 1;
          }
        }

        final annual = Float64List(41);
        final gain = Float64List(41 * 41);
        final loss = Float64List(41 * 41);
        ZarrExtentAnalyzer.accumulateChunk(
          decompressedChunk: chunk,
          mask: mask,
          chunkGlobalY0: 48243,
          annualExtentHa: annual,
          gainMatrixHa: gain,
          lossMatrixHa: loss,
          chunkSize: size,
        );

        final pxArea = ZarrExtentAnalyzer.pixelAreaHaAtLat(
          ZarrExtentAnalyzer.originLat -
              (48243 + 0.5) * ZarrExtentAnalyzer.pixelSizeDeg,
        );
        expect(annual[0], closeTo(pxArea, 1e-6)); // 1985: 1 px
        expect(annual[15], closeTo(2 * pxArea, 1e-6)); // 2000: 2 px
        expect(annual[35], closeTo(pxArea, 1e-6)); // 2020: 1 px
        expect(gain[0 * 41 + 15], closeTo(pxArea, 1e-6)); // 1985->2000 gain
        expect(
          loss[15 * 41 + 35],
          closeTo(-pxArea, 1e-6),
        ); // 2000->2020 loss (negative)

        final area = CustomArea(
          id: 'test_1',
          name: 'Test Plot',
          sourceType: CustomAreaSourceType.drawnBbox,
          geometry: GeoMultiPolygon.fromBbox(
            const GeoBbox(west: 89.0, south: 21.8, east: 89.1, north: 21.9),
          ),
          createdAtIso: '2026-12-28T00:00:00Z',
          analysis: CustomAreaAnalysisData(
            annualExtentHa: annual,
            gainMatrixHa: gain,
            lossMatrixHa: loss,
            monthlyAlerts: const [],
            analyzedAtIso: '2026-12-28T00:00:00Z',
          ),
        );
        final snap = area.analysis.toStatsSnapshot(
          aoi: area.toAreaOfInterest(),
          extentYear: 2000,
          netChangeStartYear: 1985,
          netChangeEndYear: 2020,
          alertRefMonth: 'Jan 2020',
          alertTargetMonth: 'Oct 2026',
        );
        expect(snap.extentLower95Ha, isNull);
        expect(snap.extentUpper95Ha, isNull);
        expect(snap.netChangeYearlySeries, hasLength(36));
        expect(
          snap.netChangeYearlySeries.last.cumulativeNetHa,
          closeTo(0.0, 1e-6),
        );
      },
    );
  });

  group('Alerts PMTiles & MVT', () {
    test('hilbertZxyToTileId matches PMTiles v3 base tiles', () {
      expect(PmTilesHttpReader.hilbertZxyToTileId(0, 0, 0), 0);
      expect(PmTilesHttpReader.hilbertZxyToTileId(1, 0, 0), 1);
    });

    test('aggregateAlertProperties applies +2h UTC offset matching SQLite', () {
      final months = AlertsPmTilesAnalyzer.aggregateAlertProperties([
        {
          'first_obs_date': '2020-11-30T23:00:00Z', // +2h -> 2020-12-01!
          'months_since_alert': 2,
        },
        {'first_obs_date': '2020-12-15T10:00:00Z', 'months_since_alert': 26},
      ]);
      expect(months, hasLength(1));
      expect(months.single.year, 2020);
      expect(months.single.month, 12);
      expect(months.single.totalAlerts, 2);
      expect(months.single.ageLt3m, 1);
      expect(months.single.ageGt24m, 1);
    });

    test('MvtDecoder decodes in-tile point and excludes buffer point', () {
      Uint8List varint(int v) {
        final out = <int>[];
        var n = v;
        while (true) {
          var b = n & 0x7F;
          n >>= 7;
          if (n != 0) b |= 0x80;
          out.add(b);
          if (n == 0) break;
        }
        return Uint8List.fromList(out);
      }

      List<int> lenDelim(int field, List<int> payload) => [
        ...varint((field << 3) | 2),
        ...varint(payload.length),
        ...payload,
      ];

      int zigzag(int v) => v >= 0 ? v * 2 : (-v * 2) - 1;

      final pt1 = [
        ...varint((3 << 3) | 0), // geom_type = POINT
        ...varint(1),
        ...lenDelim(4, [
          ...varint((1 << 3) | 1),
          ...varint(zigzag(2048)),
          ...varint(zigzag(2048)),
        ]),
      ];
      final ptBuf = [
        ...varint((3 << 3) | 0),
        ...varint(1),
        ...lenDelim(4, [
          ...varint((1 << 3) | 1),
          ...varint(zigzag(-10)),
          ...varint(zigzag(50)),
        ]),
      ];

      final layer = [
        ...lenDelim(1, utf8.encode('gmw_disturbance_alerts')),
        ...lenDelim(2, pt1),
        ...lenDelim(2, ptBuf),
      ];
      final tile = Uint8List.fromList(lenDelim(3, layer));

      final features = MvtDecoder.decodePointFeatures(
        bytes: tile,
        z: 0,
        x: 0,
        y: 0,
        layerName: 'gmw_disturbance_alerts',
      );
      expect(features, hasLength(1));
      expect(features.single.lon, closeTo(0.0, 0.2));
      expect(features.single.lat, closeTo(0.0, 0.2));
    });
  });

  group('Persistence & UI Integration', () {
    test(
      'CustomArea JSON round-trip & legacy AreaOfInterest without isCustom',
      () {
        final legacyAoi = AreaOfInterest.fromJson(const {
          'id': 'BGD',
          'name': 'Bangladesh',
          'category': 'Country',
          'lon': 89.8,
          'lat': 22.1,
        });
        expect(legacyAoi.isCustom, isFalse);

        final area = CustomArea(
          id: 'custom_1',
          name: 'My Plot',
          sourceType: CustomAreaSourceType.kml,
          geometry: GeoMultiPolygon.fromBbox(
            const GeoBbox(west: 89.0, south: 21.8, east: 89.1, north: 21.9),
          ),
          createdAtIso: '2026-12-28T00:00:00Z',
          analysis: CustomAreaAnalysisData(
            annualExtentHa: List<double>.filled(41, 100.0),
            gainMatrixHa: List<double>.filled(41 * 41, 0.0),
            lossMatrixHa: List<double>.filled(41 * 41, 0.0),
            monthlyAlerts: const [],
            analyzedAtIso: '2026-12-28T00:00:00Z',
          ),
        );
        final restored = CustomArea.fromJson(area.toJson());
        expect(restored.id, 'custom_1');
        expect(restored.sourceType, CustomAreaSourceType.kml);
        expect(restored.toAreaOfInterest().isCustom, isTrue);
      },
    );

    testWidgets('MapScreen renders custom area draw button & draw bar', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final container = ProviderContainer(
        overrides: [
          localDataCatalogProvider.overrideWith(
            (ref) async => const LocalDataCatalog(
              storageDirectoryPath: '',
              pmtilesSourceLayer: 'gmw_extent',
              basemapGeoJson: '{}',
              extentGeoJson: '{}',
              changeGeoJson: '{}',
              alertsGeoJson: '{}',
              totalBytesOnDisk: 0,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: GmwTheme.light(),
            home: MapScreen(mapBuilder: (_, _) => const SizedBox.shrink()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('btn_custom_area_draw')), findsOneWidget);
      container.read(customAreaDrawProvider.notifier).startPolygon();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('custom_area_draw_bar')), findsOneWidget);
      expect(find.byType(CustomAreaDrawBar), findsOneWidget);
    });

    test(
      'PDF report builds 1 page cleanly for custom area (null 95% CI)',
      () async {
        final area = CustomArea(
          id: 'custom_pdf',
          name: 'Custom Estuary',
          sourceType: CustomAreaSourceType.drawnPolygon,
          geometry: GeoMultiPolygon.fromBbox(
            const GeoBbox(west: 89.0, south: 21.8, east: 89.1, north: 21.9),
          ),
          createdAtIso: '2026-12-28T00:00:00Z',
          analysis: CustomAreaAnalysisData(
            annualExtentHa: List<double>.filled(41, 250.0),
            gainMatrixHa: List<double>.filled(41 * 41, 0.0),
            lossMatrixHa: List<double>.filled(41 * 41, 0.0),
            monthlyAlerts: const [],
            analyzedAtIso: '2026-12-28T00:00:00Z',
          ),
        );
        final aoi = area.toAreaOfInterest();
        final snap = area.analysis.toStatsSnapshot(
          aoi: aoi,
          extentYear: 2025,
          netChangeStartYear: 1985,
          netChangeEndYear: 2025,
          alertRefMonth: 'Jan 2020',
          alertTargetMonth: 'Oct 2026',
        );
        final blankPng = Uint8List.fromList(
          img.encodePng(img.Image(width: 64, height: 64)),
        );
        final pdfBytes = await buildGmwPdfReport(
          GmwPdfReportInput(
            aoi: aoi,
            stats: snap,
            squareMapPngBytes: blankPng,
            centerLat: aoi.lat,
            centerLon: aoi.lon,
            zoom: 11.0,
            bearingDegrees: 0.0,
            cropLogicalWidthDp: 390.0,
            basemapAttribution: '© Protomaps · © OSM',
            enabledLayers: const [
              PdfReportLegendLayer(
                id: GmwLayerId.mangroveExtent,
                title: 'Mangrove Extent',
                periodSummary: '2025',
                opacity: 1.0,
              ),
            ],
            extentYearLabel: '2025',
            netChangePeriodLabel: '1985 – 2025',
            alertsEnabled: false,
            alertsSubtitle: 'GMW Alerts 2019 - Oct-2026 (20m)',
            alertsPeriodLabel: 'Jan 2020 – Oct 2026',
            mosaicsEnabled: false,
            sentinel2Enabled: false,
            tidalMarshesEnabled: false,
            basemap: BasemapMode.light,
            hasMapboxToken: false,
            isOnline: true,
            generatedAt: DateTime(2026, 12, 28, 19, 0),
            fonts: PdfReportFonts(
              regular: pw.Font.helvetica(),
              bold: pw.Font.helveticaBold(),
              mono: pw.Font.courier(),
            ),
          ),
        );
        expect(utf8.decode(pdfBytes.sublist(0, 5)), '%PDF-');
      },
    );

    testWidgets(
      'TopStatusBar shows Analyze custom area, selects and deletes saved area',
      (tester) async {
        final saved = CustomArea(
          id: 'saved_1',
          name: 'Saved Estuary',
          sourceType: CustomAreaSourceType.geojson,
          geometry: GeoMultiPolygon.fromBbox(
            const GeoBbox(west: 89.0, south: 21.8, east: 89.1, north: 21.9),
          ),
          createdAtIso: '2026-12-28T00:00:00Z',
          analysis: CustomAreaAnalysisData(
            annualExtentHa: List<double>.filled(41, 150.0),
            gainMatrixHa: List<double>.filled(41 * 41, 0.0),
            lossMatrixHa: List<double>.filled(41 * 41, 0.0),
            monthlyAlerts: const [],
            analyzedAtIso: '2026-12-28T00:00:00Z',
          ),
        );

        final container = ProviderContainer(
          overrides: [
            initialCustomAreasProvider.overrideWithValue([saved]),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: GmwTheme.light(),
              home: const Scaffold(body: TopStatusBar()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('aoi_selector_button')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('btn_search_custom_area')), findsOneWidget);
        expect(find.text('Saved Estuary'), findsOneWidget);

        await tester.tap(find.text('Saved Estuary'));
        await tester.pumpAndSettle();
        expect(container.read(mapStateProvider).activeAoi.id, 'saved_1');
        expect(container.read(mapStateProvider).activeAoi.isCustom, isTrue);

        // Rename active saved area without changing active AOI id
        await tester.tap(find.byKey(const Key('aoi_selector_button')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const Key('btn_rename_custom_area_saved_1')),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('input_rename_custom_area')),
          'Renamed Estuary',
        );
        await tester.tap(find.byKey(const Key('btn_save_rename_custom_area')));
        await tester.pumpAndSettle();
        expect(container.read(mapStateProvider).activeAoi.id, 'saved_1');
        expect(
          container.read(mapStateProvider).activeAoi.name,
          'Renamed Estuary',
        );
        expect(
          container.read(customAreasProvider).single.name,
          'Renamed Estuary',
        );

        await tester.tap(
          find.byKey(const Key('btn_delete_custom_area_saved_1')),
        );
        await tester.pumpAndSettle();

        expect(container.read(customAreasProvider), isEmpty);
        expect(
          container.read(mapStateProvider).activeAoi.id,
          gmwDefaultBangladeshAoi.id,
        );
      },
    );

    test('computeWeightedAnalysisProgress is strictly monotonic', () {
      expect(
        computeWeightedAnalysisProgress(
          stage: AnalysisStage.preparing,
          completed: 0,
          total: 0,
        ),
        isNull,
      );

      final p1 = computeWeightedAnalysisProgress(
        stage: AnalysisStage.extentIndex,
        completed: 1,
        total: 2,
      )!;
      final p2 = computeWeightedAnalysisProgress(
        stage: AnalysisStage.extentIndex,
        completed: 2,
        total: 2,
        previous: p1,
      )!;
      // Even if a subsequent stage reports 0 completed, it must not regress.
      final p3 = computeWeightedAnalysisProgress(
        stage: AnalysisStage.extentChunks,
        completed: 0,
        total: 10,
        previous: p2,
      )!;
      final p4 = computeWeightedAnalysisProgress(
        stage: AnalysisStage.extentChunks,
        completed: 5,
        total: 10,
        previous: p3,
      )!;
      final p5 = computeWeightedAnalysisProgress(
        stage: AnalysisStage.alertsLookup,
        completed: 0,
        total: 4,
        previous: p4,
      )!;
      final p6 = computeWeightedAnalysisProgress(
        stage: AnalysisStage.alertsTiles,
        completed: 4,
        total: 4,
        previous: p5,
      )!;
      // Regressing call with stale completed count is clamped to previous.
      final pRegress = computeWeightedAnalysisProgress(
        stage: AnalysisStage.extentIndex,
        completed: 0,
        total: 2,
        previous: p6,
      )!;

      expect(p1, closeTo(0.075, 1e-6));
      expect(p2, closeTo(0.15, 1e-6));
      expect(p3, greaterThanOrEqualTo(p2));
      expect(p4, closeTo(0.475, 1e-6));
      expect(p5, closeTo(0.80, 1e-6));
      expect(p6, closeTo(0.99, 1e-6));
      expect(pRegress, equals(p6));
    });

    testWidgets(
      'CustomAreaProgressBanner displays spinner, stage, pct, detail, and cancel',
      (tester) async {
        final container = ProviderContainer(
          overrides: [
            customAreaAnalysisProvider.overrideWith(
              () => _FixedAnalysisNotifier(
                const CustomAreaAnalysisState(
                  isRunning: true,
                  phase: 'Analyzing mangrove extent…',
                  completed: 5,
                  total: 12,
                  overallProgress: 0.47,
                  detailLabel: 'Chunk 5 of 12',
                ),
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: GmwTheme.light(),
              home: const Scaffold(body: CustomAreaProgressBanner()),
            ),
          ),
        );
        await tester.pump();

        expect(
          find.byKey(const Key('custom_area_progress_banner')),
          findsOneWidget,
        );
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        expect(find.byType(LinearProgressIndicator), findsOneWidget);
        expect(find.text('Analyzing mangrove extent…'), findsOneWidget);
        expect(
          find.byKey(const Key('custom_area_progress_pct')),
          findsOneWidget,
        );
        expect(find.text('47%'), findsOneWidget);
        expect(
          find.byKey(const Key('custom_area_progress_detail')),
          findsOneWidget,
        );
        expect(find.text('Chunk 5 of 12 · Cancel anytime'), findsOneWidget);
        expect(
          find.byKey(const Key('btn_cancel_custom_analysis')),
          findsOneWidget,
        );
      },
    );

    for (final size in const [Size(390, 844), Size(1280, 800)]) {
      testWidgets(
        'MapScreen shows progress banner over draw bar during analysis at ${size.width.toInt()}x${size.height.toInt()}',
        (tester) async {
          await tester.binding.setSurfaceSize(size);
          addTearDown(() => tester.binding.setSurfaceSize(null));

          final container = ProviderContainer(
            overrides: [
              localDataCatalogProvider.overrideWith(
                (ref) async => const LocalDataCatalog(
                  storageDirectoryPath: '',
                  pmtilesSourceLayer: 'gmw_extent',
                  basemapGeoJson: '{}',
                  extentGeoJson: '{}',
                  changeGeoJson: '{}',
                  alertsGeoJson: '{}',
                  totalBytesOnDisk: 0,
                ),
              ),
              customAreaAnalysisProvider.overrideWith(
                () => _FixedAnalysisNotifier(
                  const CustomAreaAnalysisState(
                    isRunning: true,
                    phase: 'Analyzing mangrove extent…',
                    overallProgress: 0.42,
                    detailLabel: 'Chunk 3 of 7',
                  ),
                ),
              ),
            ],
          );
          addTearDown(container.dispose);

          container.read(customAreaDrawProvider.notifier).startPolygon();

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                theme: GmwTheme.light(),
                home: MapScreen(mapBuilder: (_, _) => const SizedBox.shrink()),
              ),
            ),
          );
          await tester.pump();

          expect(
            find.byKey(const Key('custom_area_progress_banner')),
            findsOneWidget,
          );
          expect(find.byKey(const Key('custom_area_draw_bar')), findsNothing);
          expect(find.text('42%'), findsOneWidget);

          // Canceling restores the Draw Bar so user can adjust and retry.
          await tester.tap(find.byKey(const Key('btn_cancel_custom_analysis')));
          await tester.pump();

          expect(
            find.byKey(const Key('custom_area_progress_banner')),
            findsNothing,
          );
          expect(find.byKey(const Key('custom_area_draw_bar')), findsOneWidget);
        },
      );
    }
  });
}

class _FixedAnalysisNotifier extends CustomAreaAnalysisNotifier {
  _FixedAnalysisNotifier(this._initial);

  final CustomAreaAnalysisState _initial;

  @override
  CustomAreaAnalysisState build() => _initial;
}
