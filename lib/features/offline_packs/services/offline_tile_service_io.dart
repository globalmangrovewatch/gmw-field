import 'dart:io';

import 'package:flutter/services.dart';
import 'package:gmw_mobile/features/offline_packs/models/offline_pack.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Copies bundled `.pmtiles` archives (or local GeoJSON fallbacks) into the
/// application's documents directory and exposes local URIs/data for MapLibre.
class OfflineTileService {
  OfflineTileService({
    Future<Directory> Function()? documentsDirectoryProvider,
    AssetBundle? assetBundle,
    this.assetListProvider,
    this.defaultPmTilesSourceLayer = 'mangrove_extent',
  }) : _documentsDirectoryProvider =
           documentsDirectoryProvider ?? getApplicationDocumentsDirectory,
       _assetBundle = assetBundle ?? rootBundle;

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

  final Future<Directory> Function() _documentsDirectoryProvider;
  final AssetBundle _assetBundle;
  final Future<List<String>> Function()? assetListProvider;
  final String defaultPmTilesSourceLayer;

  /// Ensures local offline datasets exist in `<documents>/offline_packs/` and
  /// returns a [LocalDataCatalog] ready for MapLibre.
  Future<LocalDataCatalog> prepareLocalData() async {
    final docsDir = await _documentsDirectoryProvider();
    final offlineDir = Directory(p.join(docsDir.path, offlineSubdirectory));
    if (!await offlineDir.exists()) {
      await offlineDir.create(recursive: true);
    }

    final pmtilesFuture = _preparePmTilesIfAvailable(offlineDir);
    final copyFutures = Future.wait<File>([
      _copyAssetToDirectory(basemapAsset, offlineDir),
      _copyAssetToDirectory(extentAsset, offlineDir),
      _copyAssetToDirectory(changeAsset, offlineDir),
      _copyAssetToDirectory(alertsAsset, offlineDir),
    ]);
    final stylesFuture = Future.wait<String?>([
      _tryLoadStringAsset(protomapsWhiteStyleAsset),
      _tryLoadStringAsset(protomapsBlackStyleAsset),
    ]);

    final pmtilesUri = await pmtilesFuture;
    final copiedFiles = await copyFutures;
    final results = await Future.wait<String>([
      copiedFiles[0].readAsString(),
      copiedFiles[1].readAsString(),
      copiedFiles[2].readAsString(),
      copiedFiles[3].readAsString(),
    ]);
    final totalBytes = await _computeDirectoryBytes(offlineDir);
    final styles = await stylesFuture;
    final whiteStyleJson = styles[0];
    final blackStyleJson = styles[1];

    return LocalDataCatalog(
      storageDirectoryPath: offlineDir.path,
      pmtilesUri: pmtilesUri,
      pmtilesSourceLayer: defaultPmTilesSourceLayer,
      basemapGeoJson: results[0],
      extentGeoJson: results[1],
      changeGeoJson: results[2],
      alertsGeoJson: results[3],
      protomapsWhiteStyleJson: whiteStyleJson,
      protomapsBlackStyleJson: blackStyleJson,
      totalBytesOnDisk: totalBytes,
    );
  }

  Future<String?> _tryLoadStringAsset(String assetKey) async {
    try {
      return await _assetBundle.loadString(assetKey);
    } catch (_) {
      return null;
    }
  }

  Future<String?> _preparePmTilesIfAvailable(Directory offlineDir) async {
    final assets = await _listBundledAssets();
    final bundledPmTiles = assets.where(
      (key) =>
          key.startsWith(sampleDataPrefix) &&
          p.extension(key).toLowerCase() == '.pmtiles',
    );

    if (bundledPmTiles.isNotEmpty) {
      final copied = await _copyAssetToDirectory(
        bundledPmTiles.first,
        offlineDir,
      );
      return 'pmtiles://${p.toUri(copied.path)}';
    }

    // Check for any user-sideloaded .pmtiles already present in offlineDir.
    await for (final entity in offlineDir.list()) {
      if (entity is File &&
          p.extension(entity.path).toLowerCase() == '.pmtiles') {
        return 'pmtiles://${p.toUri(entity.path)}';
      }
    }

    return null;
  }

  Future<List<String>> _listBundledAssets() async {
    if (assetListProvider != null) {
      return assetListProvider!();
    }
    try {
      final manifest = await AssetManifest.loadFromAssetBundle(_assetBundle);
      return manifest.listAssets();
    } catch (_) {
      return const [];
    }
  }

  Future<File> _copyAssetToDirectory(
    String assetKey,
    Directory targetDir,
  ) async {
    final byteData = await _assetBundle.load(assetKey);
    final bytes = byteData.buffer.asUint8List(
      byteData.offsetInBytes,
      byteData.lengthInBytes,
    );
    final fileName = p.basename(assetKey);
    final destFile = File(p.join(targetDir.path, fileName));

    final shouldWrite =
        !await destFile.exists() || await destFile.length() != bytes.length;
    if (shouldWrite) {
      await destFile.writeAsBytes(bytes, flush: true);
    }
    return destFile;
  }

  Future<int> _computeDirectoryBytes(Directory dir) async {
    var total = 0;
    await for (final entity in dir.list(recursive: false)) {
      if (entity is File) {
        total += await entity.length();
      }
    }
    return total;
  }
}
