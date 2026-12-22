import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gmw_mobile/features/offline_packs/services/pmtiles_extractor.dart';
import 'package:gmw_mobile/features/offline_packs/services/pmtiles_v3.dart';
import 'package:path/path.dart' as p;

void main() {
  test('encodes and decodes 127-byte PMTiles v3 header accurately', () {
    const header = PmTilesHeader(
      rootDirOffset: 127,
      rootDirLength: 256,
      metadataOffset: 383,
      metadataLength: 64,
      leafDirsOffset: 447,
      leafDirsLength: 0,
      tileDataOffset: 447,
      tileDataLength: 1024,
      numAddressedTiles: 5,
      numTileEntries: 5,
      numTileContents: 5,
      clustered: true,
      internalCompression: PmTilesCompression.gzip,
      tileCompression: PmTilesCompression.gzip,
      tileType: PmTilesTileType.mvt,
      minZoom: 0,
      maxZoom: 12,
      minLon: 88.95,
      minLat: 21.75,
      maxLon: 89.48,
      maxLat: 22.15,
      centerZoom: 10,
      centerLon: 89.18,
      centerLat: 21.94,
    );

    final encoded = header.encode();
    expect(encoded.length, PmTilesHeader.headerSize);

    final decoded = PmTilesHeader.decode(encoded);
    expect(decoded.rootDirOffset, 127);
    expect(decoded.tileDataOffset, 447);
    expect(decoded.tileType, PmTilesTileType.mvt);
    expect(decoded.clustered, isTrue);
    expect(decoded.minLon, closeTo(88.95, 1e-6));
    expect(decoded.maxLat, closeTo(22.15, 1e-6));
    expect(decoded.centerZoom, 10);
  });

  test('computes PMTiles v3 Hilbert curve zxyToTileId spec vectors', () {
    expect(zxyToTileId(0, 0, 0), 0);
    expect(zxyToTileId(1, 0, 0), 1);
    expect(zxyToTileId(1, 0, 1), 2);
    expect(zxyToTileId(1, 1, 1), 3);
    expect(zxyToTileId(1, 1, 0), 4);
    expect(zxyToTileId(2, 0, 0), 5);
    expect(zxyToTileId(12, 3423, 1763), 19078479);
  });

  test(
    'extracts only bbox-intersecting tiles over HTTP Range requests',
    () async {
      // Build a global PMTiles v3 archive containing tiles in Sundarbans AND far away (USA).
      const sundarbansBbox = GeoBbox(
        west: 88.95,
        south: 21.75,
        east: 89.48,
        north: 22.15,
      );
      const evergladesBbox = GeoBbox(
        west: -81.30,
        south: 25.05,
        east: -80.55,
        north: 25.60,
      );

      final sundarbansIds = bboxToTileIds(sundarbansBbox, 6, 8);
      final evergladesIds = bboxToTileIds(evergladesBbox, 6, 8);
      expect(sundarbansIds, isNotEmpty);
      expect(evergladesIds, isNotEmpty);

      final allTiles = <int, Uint8List>{
        for (final id in sundarbansIds)
          id: Uint8List.fromList(utf8.encode('sundarbans-tile-$id')),
        for (final id in evergladesIds)
          id: Uint8List.fromList(utf8.encode('everglades-tile-$id')),
      };

      const writer = PmTilesWriter();
      final globalArchive = writer.buildArchive(
        tilesById: allTiles,
        tileType: PmTilesTileType.webp,
        tileCompression: PmTilesCompression.none,
        minZoom: 6,
        maxZoom: 8,
        bounds: const GeoBbox(west: -180, south: -85, east: 180, north: 85),
        metadata: const {'name': 'global_raster_test'},
      );

      // Serve the global archive over a local HTTP server supporting Range requests.
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);

      var rangeRequestsCount = 0;
      server.listen((request) {
        final rangeHeader = request.headers.value(HttpHeaders.rangeHeader);
        if (rangeHeader != null && rangeHeader.startsWith('bytes=')) {
          rangeRequestsCount++;
          final parts = rangeHeader.substring(6).split('-');
          final start = int.parse(parts[0]);
          final end = (int.parse(parts[1])).clamp(0, globalArchive.length - 1);
          final slice = globalArchive.sublist(start, end + 1);
          request.response
            ..statusCode = HttpStatus.partialContent
            ..headers.set(HttpHeaders.acceptRangesHeader, 'bytes')
            ..headers.set(
              HttpHeaders.contentRangeHeader,
              'bytes $start-$end/${globalArchive.length}',
            )
            ..add(slice);
        } else {
          request.response
            ..statusCode = HttpStatus.ok
            ..add(globalArchive);
        }
        request.response.close();
      });

      final tempDir = await Directory.systemTemp.createTemp('gmw_pmtiles_ext_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final outFile = File(p.join(tempDir.path, 'sundarbans_subset.pmtiles'));
      final extractor = PmTilesExtractor();
      final remoteUri = Uri.parse(
        'http://${server.address.address}:${server.port}/global.pmtiles',
      );

      final result = await extractor.extractBbox(
        remoteUrl: remoteUri,
        bbox: sundarbansBbox,
        minZoom: 6,
        maxZoom: 8,
        outputFile: outFile,
      );

      expect(rangeRequestsCount, greaterThanOrEqualTo(2));
      expect(result.tilesExtracted, sundarbansIds.length);
      expect(result.tileType, PmTilesTileType.webp);
      expect(await outFile.exists(), isTrue);

      // Verify extracted file header, directory, and exact tile bytes.
      final extractedBytes = await outFile.readAsBytes();
      final extractedHeader = PmTilesHeader.decode(extractedBytes);
      expect(extractedHeader.numAddressedTiles, sundarbansIds.length);
      expect(extractedHeader.tileType, PmTilesTileType.webp);

      final extractedDir = decodePmTilesDirectory(
        Uint8List.sublistView(
          extractedBytes,
          extractedHeader.rootDirOffset,
          extractedHeader.rootDirOffset + extractedHeader.rootDirLength,
        ),
        extractedHeader.internalCompression,
      );
      expect(extractedDir.length, sundarbansIds.length);

      for (final entry in extractedDir) {
        final payload = utf8.decode(
          extractedBytes.sublist(
            extractedHeader.tileDataOffset + entry.offset,
            extractedHeader.tileDataOffset + entry.offset + entry.length,
          ),
        );
        expect(payload, 'sundarbans-tile-${entry.tileId}');
      }
    },
  );

  test(
    'countTilesInBbox matches bboxToTileCoords length without allocations',
    () {
      const boxes = [
        GeoBbox(west: 88.95, south: 21.75, east: 89.48, north: 22.15),
        GeoBbox(west: 95.0, south: -11.0, east: 141.0, north: 6.0),
        GeoBbox(west: -17.0, south: 10.8, east: -13.6, north: 12.7),
      ];
      for (final bbox in boxes) {
        for (final maxZ in [4, 7, 10]) {
          expect(
            countTilesInBbox(bbox, 2, maxZ),
            bboxToTileCoords(bbox, 2, maxZ).length,
          );
        }
      }
      expect(countTilesInBbox(boxes.first, 8, 6), 0);
    },
  );

  test('PmTilesWriter deduplicates identical payloads, RLE-merges Hilbert runs, and streams byte-identically to file', () async {
    final oceanTile = Uint8List.fromList(utf8.encode('uniform-ocean-jpeg'));
    final coastTile = Uint8List.fromList(utf8.encode('unique-coast-jpeg'));
    final tiles = <int, Uint8List>{
      10: oceanTile,
      11: Uint8List.fromList(oceanTile), // contiguous identical -> RLE merge
      12: Uint8List.fromList(oceanTile), // contiguous identical -> RLE merge
      13: coastTile,
      20: Uint8List.fromList(
        oceanTile,
      ), // non-contiguous identical -> dedup offset
    };

    const writer = PmTilesWriter();
    const bounds = GeoBbox(west: 88.0, south: 21.0, east: 90.0, north: 23.0);
    final inMemory = writer.buildArchive(
      tilesById: tiles,
      tileType: PmTilesTileType.jpeg,
      tileCompression: PmTilesCompression.none,
      minZoom: 2,
      maxZoom: 8,
      bounds: bounds,
      metadata: const {'name': 'dedup_rle_test'},
    );

    final header = PmTilesHeader.decode(inMemory);
    expect(header.numAddressedTiles, 5);
    expect(header.numTileEntries, 3); // (10..12 RLE), (13), (20)
    expect(header.numTileContents, 2); // ocean + coast stored once each
    expect(header.clustered, isTrue);

    final dir = decodePmTilesDirectory(
      Uint8List.sublistView(
        inMemory,
        header.rootDirOffset,
        header.rootDirOffset + header.rootDirLength,
      ),
      header.internalCompression,
    );
    expect(dir.length, 3);
    expect(dir[0].tileId, 10);
    expect(dir[0].runLength, 3);
    expect(dir[1].tileId, 13);
    expect(dir[1].runLength, 1);
    expect(dir[2].tileId, 20);
    expect(dir[2].offset, dir[0].offset); // shared deduplicated blob

    final tempDir = await Directory.systemTemp.createTemp(
      'gmw_pmtiles_stream_',
    );
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });
    final outFile = File(p.join(tempDir.path, 'streamed.pmtiles'));
    final written = await writer.writeArchiveToFile(
      outputFile: outFile,
      tilesById: tiles,
      tileType: PmTilesTileType.jpeg,
      tileCompression: PmTilesCompression.none,
      minZoom: 2,
      maxZoom: 8,
      bounds: bounds,
      metadata: const {'name': 'dedup_rle_test'},
    );

    expect(written, inMemory.length);
    expect(await outFile.readAsBytes(), orderedEquals(inMemory));
  });
}
