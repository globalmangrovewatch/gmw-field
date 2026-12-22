import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gmw_mobile/core/constants/gmw_aois.dart';
import 'package:gmw_mobile/features/map/models/map_layer_state.dart';
import 'package:gmw_mobile/features/map/providers/map_state_provider.dart';
import 'package:gmw_mobile/features/offline_packs/models/offline_pack.dart';
import 'package:gmw_mobile/features/offline_packs/services/offline_pack_manager.dart';
import 'package:gmw_mobile/features/offline_packs/services/offline_tile_service.dart';
import 'package:gmw_mobile/features/portolan/providers/portolan_provider.dart';

final offlineTileServiceProvider = Provider<OfflineTileService>(
  (ref) => OfflineTileService(),
);

final localDataCatalogProvider = FutureProvider<LocalDataCatalog>((ref) async {
  final service = ref.watch(offlineTileServiceProvider);
  return service.prepareLocalData();
});

final offlinePackManagerProvider = Provider<OfflinePackManager>((ref) {
  final manager = OfflinePackManager();
  ref.onDispose(manager.close);
  return manager;
});

@immutable
class ActiveDownloadState {
  const ActiveDownloadState({
    this.isDownloading = false,
    this.packId,
    this.packName,
    this.currentLayerLabel,
    this.progress = 0.0,
    this.error,
  });

  final bool isDownloading;
  final String? packId;
  final String? packName;
  final String? currentLayerLabel;
  final double progress;
  final String? error;
}

class PackDownloadStateNotifier extends Notifier<ActiveDownloadState> {
  @override
  ActiveDownloadState build() => const ActiveDownloadState();

  void update(ActiveDownloadState next) => state = next;
  void clear() => state = const ActiveDownloadState();
}

final packDownloadStateProvider =
    NotifierProvider<PackDownloadStateNotifier, ActiveDownloadState>(
      PackDownloadStateNotifier.new,
    );

/// Tracks which country cards are currently expanded in the Offline Regions sheet.
class ExpandedPackIdsNotifier extends Notifier<Set<String>> {
  @override
  Set<String> build() =>
      ref.read(initialAppSessionProvider)?.expandedOfflinePackIds ??
      const <String>{};

  void toggle(String packId) {
    if (state.contains(packId)) {
      state = {...state}..remove(packId);
    } else {
      state = {...state, packId};
    }
  }

  void expand(String packId) {
    if (!state.contains(packId)) {
      state = {...state, packId};
    }
  }

  void collapse(String packId) {
    if (state.contains(packId)) {
      state = {...state}..remove(packId);
    }
  }
}

final expandedPackIdsProvider =
    NotifierProvider<ExpandedPackIdsNotifier, Set<String>>(
      ExpandedPackIdsNotifier.new,
    );

class OfflinePacksNotifier extends AsyncNotifier<List<OfflinePack>> {
  static const int minYear = OfflinePackManager.minExtentYear;
  static const int maxYear = OfflinePackManager.maxExtentYear;

  @override
  Future<List<OfflinePack>> build() async {
    final manager = ref.watch(offlinePackManagerProvider);
    final catalog = ref.watch(portolanCatalogProvider).asData?.value;
    return manager.loadPacks(catalog: catalog);
  }

  Future<void> removePack(String packId) async {
    final manager = ref.read(offlinePackManagerProvider);
    final remaining = await manager.deletePack(packId);
    ref.read(expandedPackIdsProvider.notifier).collapse(packId);
    state = AsyncData(remaining);
  }

  /// Creates or incrementally updates a single deduplicated country pack.
  ///
  /// Updates [packDownloadStateProvider] synchronously before any async work so
  /// the inline progress bar renders immediately on the next frame.
  Future<OfflinePack?> updateCountryPack({
    required AreaOfInterest country,
    required Set<int> targetYears,
    required Set<GmwLayerId> targetOtherLayers,
    bool? includeBasemap,
    bool? includeVectorBasemap,
    int? minZoom,
    int? maxZoom,
  }) async {
    final manager = ref.read(offlinePackManagerProvider);
    final downloadNotifier = ref.read(packDownloadStateProvider.notifier);
    final packId = OfflinePack.packIdForCountry(country.id);

    downloadNotifier.update(
      ActiveDownloadState(
        isDownloading: true,
        packId: packId,
        packName: country.name,
        currentLayerLabel: 'Preparing update…',
        progress: 0.02,
      ),
    );

    try {
      final catalog = await ref.read(portolanCatalogProvider.future);
      final updatedPack = await manager.updateCountryPack(
        country: country,
        targetYears: targetYears,
        targetOtherLayers: targetOtherLayers,
        catalog: catalog,
        includeBasemap: includeBasemap,
        includeVectorBasemap: includeVectorBasemap,
        minZoom: minZoom,
        maxZoom: maxZoom,
        onProgress: (p) {
          downloadNotifier.update(
            ActiveDownloadState(
              isDownloading: true,
              packId: p.packId,
              packName: p.packName,
              currentLayerLabel: p.currentLayerLabel,
              progress: p.progress,
            ),
          );
        },
      );
      final currentPacks = state.asData?.value ?? const <OfflinePack>[];
      final List<OfflinePack> updatedList;
      if (updatedPack == null) {
        ref.read(expandedPackIdsProvider.notifier).collapse(packId);
        updatedList = [
          for (final pack in currentPacks)
            if (pack.id != packId) pack,
        ];
      } else {
        final syncedPack = manager.evaluateSyncStatus(updatedPack, catalog);
        final exists = currentPacks.any((p) => p.id == packId);
        updatedList = exists
            ? [
                for (final pack in currentPacks)
                  if (pack.id == packId) syncedPack else pack,
              ]
            : [syncedPack, ...currentPacks];
      }
      state = AsyncData(updatedList);
      downloadNotifier.clear();
      return updatedPack;
    } catch (error) {
      downloadNotifier.update(
        ActiveDownloadState(
          isDownloading: false,
          packId: packId,
          packName: country.name,
          error: '$error',
        ),
      );
      return null;
    }
  }
}

final offlinePacksProvider =
    AsyncNotifierProvider<OfflinePacksNotifier, List<OfflinePack>>(
      OfflinePacksNotifier.new,
    );

final localPackPmTilesProvider = FutureProvider<ResolvedOfflineSources>((
  ref,
) async {
  final packs = await ref.watch(offlinePacksProvider.future);
  final manager = ref.watch(offlinePackManagerProvider);
  final activeAoiId = ref.watch(mapStateProvider.select((s) => s.activeAoi.id));
  return manager.resolveLocalSources(packs, preferredAoiId: activeAoiId);
});
