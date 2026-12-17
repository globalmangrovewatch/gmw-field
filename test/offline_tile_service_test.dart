import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gmw_mobile/features/offline_packs/services/offline_tile_service.dart';
import 'package:path/path.dart' as p;

class _FakeAssetBundle extends CachingAssetBundle {
  _FakeAssetBundle(this.assets);

  final Map<String, Uint8List> assets;

  @override
  Future<ByteData> load(String key) async {
    final bytes = assets[key];
    if (bytes == null) {
      throw StateError('Missing fake asset: $key');
    }
    return ByteData.sublistView(bytes);
  }
}

void main() {
  const sampleGeoJson = '{"type":"FeatureCollection","features":[]}';

  Map<String, Uint8List> baseGeoJsonAssets() => {
    OfflineTileService.basemapAsset: Uint8List.fromList(
      utf8.encode(sampleGeoJson),
    ),
    OfflineTileService.extentAsset: Uint8List.fromList(
      utf8.encode(sampleGeoJson),
    ),
    OfflineTileService.changeAsset: Uint8List.fromList(
      utf8.encode(sampleGeoJson),
    ),
    OfflineTileService.alertsAsset: Uint8List.fromList(
      utf8.encode(sampleGeoJson),
    ),
  };

  test(
    'falls back to local GeoJSON files when no .pmtiles asset exists',
    () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'gmw_offline_test_',
      );
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final bundle = _FakeAssetBundle(baseGeoJsonAssets());
      final service = OfflineTileService(
        documentsDirectoryProvider: () async => tempDir,
        assetBundle: bundle,
        assetListProvider: () async => bundle.assets.keys.toList(),
      );

      final catalog = await service.prepareLocalData();

      expect(catalog.usingPmTiles, isFalse);
      expect(catalog.pmtilesUri, isNull);
      expect(catalog.totalBytesOnDisk, greaterThan(0));
      expect(catalog.extentGeoJson, sampleGeoJson);
      expect(
        File(p.join(catalog.storageDirectoryPath, 'sundarbans_extent.geojson'))
            .existsSync(),
        isTrue,
      );
    },
  );

  test(
    'copies bundled .pmtiles asset and builds pmtiles://file:// URI',
    () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'gmw_pmtiles_test_',
      );
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final assets = baseGeoJsonAssets()
        ..['assets/sample_data/sundarbans_extent.pmtiles'] = Uint8List.fromList(
          utf8.encode('PMTilesMockHeader'),
        );
      final bundle = _FakeAssetBundle(assets);

      final service = OfflineTileService(
        documentsDirectoryProvider: () async => tempDir,
        assetBundle: bundle,
        assetListProvider: () async => bundle.assets.keys.toList(),
      );

      final catalog = await service.prepareLocalData();

      expect(catalog.usingPmTiles, isTrue);
      expect(catalog.pmtilesUri, startsWith('pmtiles://file://'));
      expect(catalog.pmtilesUri, endsWith('sundarbans_extent.pmtiles'));
      expect(
        File(p.join(catalog.storageDirectoryPath, 'sundarbans_extent.pmtiles'))
            .existsSync(),
        isTrue,
      );
    },
  );
}
