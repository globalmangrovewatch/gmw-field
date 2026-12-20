import 'package:flutter/services.dart';
import 'package:gmw_mobile/features/offline_packs/models/offline_pack.dart';

/// Web implementation of [OfflineTileService] that loads bundled GeoJSON
/// fallbacks and Protomaps vector style JSONs directly from [AssetBundle]
/// without touching `dart:io` or `path_provider`.
class OfflineTileService {
  OfflineTileService({
    Object? documentsDirectoryProvider,
    AssetBundle? assetBundle,
    this.assetListProvider,
    this.defaultPmTilesSourceLayer = 'mangrove_extent',
  }) : _assetBundle = assetBundle ?? rootBundle;

  static const String sampleDataPrefix = 'assets/sample_data/';
  static const String offlineSubdirectory = 'offline_packs';

  static const String basemapAsset =
      '${sampleDataPrefix}sundarbans_basemap.geojson';
  static const String extentAsset =
      '${sampleDataPrefix}sundarbans_extent.geojson';
  static const String changeAsset =
      '${sampleDataPrefix}sundarbans_change.geojson';
  static const String alertsAsset =
      '${sampleDataPrefix}sundarbans_alerts.geojson';
  static const String protomapsWhiteStyleAsset =
      'assets/styles/protomaps_white.json';
  static const String protomapsBlackStyleAsset =
      'assets/styles/protomaps_black.json';

  final AssetBundle _assetBundle;
  final Future<List<String>> Function()? assetListProvider;
  final String defaultPmTilesSourceLayer;

  Future<LocalDataCatalog> prepareLocalData() async {
    final results = await Future.wait<String>([
      _assetBundle.loadString(basemapAsset),
      _assetBundle.loadString(extentAsset),
      _assetBundle.loadString(changeAsset),
      _assetBundle.loadString(alertsAsset),
    ]);
    final whiteStyleJson = await _tryLoadStringAsset(protomapsWhiteStyleAsset);
    final blackStyleJson = await _tryLoadStringAsset(protomapsBlackStyleAsset);

    return LocalDataCatalog(
      storageDirectoryPath: 'web://memory',
      pmtilesUri: null,
      pmtilesSourceLayer: defaultPmTilesSourceLayer,
      basemapGeoJson: results[0],
      extentGeoJson: results[1],
      changeGeoJson: results[2],
      alertsGeoJson: results[3],
      protomapsWhiteStyleJson: whiteStyleJson,
      protomapsBlackStyleJson: blackStyleJson,
      totalBytesOnDisk: 0,
    );
  }

  Future<String?> _tryLoadStringAsset(String assetKey) async {
    try {
      return await _assetBundle.loadString(assetKey);
    } catch (_) {
      return null;
    }
  }
}
