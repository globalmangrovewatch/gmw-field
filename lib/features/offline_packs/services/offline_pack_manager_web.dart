import 'package:flutter/foundation.dart';
import 'package:gmw_mobile/core/constants/gmw_aois.dart';
import 'package:gmw_mobile/features/map/models/map_layer_state.dart';
import 'package:gmw_mobile/features/offline_packs/models/offline_pack.dart';
import 'package:gmw_mobile/features/portolan/models/portolan_catalog.dart';

/// Progress callback payload for an active country offline pack update/download.
@immutable
class PackDownloadProgress {
  const PackDownloadProgress({
    required this.packId,
    required this.packName,
    required this.currentLayerLabel,
    required this.progress,
    required this.completedLayers,
    required this.totalLayers,
  });

  final String packId;
  final String packName;
  final String currentLayerLabel;
  final double progress;
  final int completedLayers;
  final int totalLayers;
}

/// Lightweight Web no-op [OfflinePackManager] (offline downloads are mobile-only).
class OfflinePackManager {
  OfflinePackManager({
    Object? documentsDirectoryProvider,
    Object? extractor,
    Object? writer,
    Object? basemapDownloader,
  });

  static const String basemapFileName = 'basemap_satellite.pmtiles';
  static const String vectorBasemapFileName = 'basemap_vector.pmtiles';
  static const int minExtentYear = 1985;
  static const int maxExtentYear = 2025;

  Future<List<OfflinePack>> loadPacks({PortolanCatalog? catalog}) async =>
      const <OfflinePack>[];

  Future<List<OfflinePack>> deletePack(String packId) async =>
      const <OfflinePack>[];

  Future<OfflinePack?> updateCountryPack({
    required AreaOfInterest country,
    required Set<int> targetYears,
    required Set<GmwLayerId> targetOtherLayers,
    required PortolanCatalog catalog,
    bool? includeBasemap,
    bool? includeVectorBasemap,
    int? minZoom,
    int? maxZoom,
    void Function(PackDownloadProgress progress)? onProgress,
  }) async => null;

  Future<ResolvedOfflineSources> resolveLocalSources(
    List<OfflinePack> packs, {
    String? preferredAoiId,
  }) async => const ResolvedOfflineSources();

  OfflinePack evaluateSyncStatus(OfflinePack pack, PortolanCatalog catalog) =>
      pack;

  void close() {}
}
