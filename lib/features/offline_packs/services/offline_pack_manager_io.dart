import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:gmw_mobile/core/constants/gmw_aois.dart';
import 'package:gmw_mobile/features/map/models/map_layer_state.dart';
import 'package:gmw_mobile/features/offline_packs/models/offline_pack.dart';
import 'package:gmw_mobile/features/offline_packs/services/basemap_tile_downloader.dart';
import 'package:gmw_mobile/features/offline_packs/services/pmtiles_extractor.dart';
import 'package:gmw_mobile/features/offline_packs/services/pmtiles_v3.dart';
import 'package:gmw_mobile/features/portolan/models/portolan_catalog.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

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

/// Manages persistent country-scoped offline packs in
/// `<ApplicationDocumentsDirectory>/offline_packs/`.
class OfflinePackManager {
  OfflinePackManager({
    Future<Directory> Function()? documentsDirectoryProvider,
    PmTilesExtractor? extractor,
    PmTilesWriter? writer,
    BasemapTileDownloader? basemapDownloader,
  }) : _documentsDirectoryProvider =
           documentsDirectoryProvider ?? getApplicationDocumentsDirectory,
       _extractor = extractor ?? PmTilesExtractor(),
       _writer = writer ?? const PmTilesWriter(),
       _basemapDownloader = basemapDownloader ?? BasemapTileDownloader();

  static const String _packsDirName = 'offline_packs';
  static const String _manifestFileName = 'manifest.json';
  static const String basemapFileName = 'basemap_satellite.pmtiles';
  static const String vectorBasemapFileName = 'basemap_vector.pmtiles';
  static const int minExtentYear = 1985;
  static const int maxExtentYear = 2025;

  final Future<Directory> Function() _documentsDirectoryProvider;
  final PmTilesExtractor _extractor;
  final PmTilesWriter _writer;
  final BasemapTileDownloader _basemapDownloader;

  void close() {
    _extractor.close();
    _basemapDownloader.close();
  }

  Future<Directory> _ensurePacksDir() async {
    final docsDir = await _documentsDirectoryProvider();
    final packsDir = Directory(p.join(docsDir.path, _packsDirName));
    if (!await packsDir.exists()) {
      await packsDir.create(recursive: true);
    }
    return packsDir;
  }

  /// Loads persisted country packs from `manifest.json`.
  ///
  /// Starts empty on first launch and automatically prunes legacy mock/seed
  /// packs or stale entries whose `.pmtiles` files no longer exist on disk.
  Future<List<OfflinePack>> loadPacks({PortolanCatalog? catalog}) async {
    final packsDir = await _ensurePacksDir();
    final manifestFile = File(p.join(packsDir.path, _manifestFileName));

    if (!await manifestFile.exists()) {
      return const <OfflinePack>[];
    }

    List<OfflinePack> rawPacks;
    try {
      final raw = jsonDecode(await manifestFile.readAsString());
      final list = raw as List<Object?>;
      rawPacks = [
        for (final item in list)
          OfflinePack.fromJson(item! as Map<String, Object?>),
      ];
    } catch (_) {
      return const <OfflinePack>[];
    }

    final cleaned = <OfflinePack>[];
    final seenIds = <String>{};
    var manifestChanged = false;

    for (final pack in rawPacks) {
      if (pack.aoiId.isEmpty) {
        manifestChanged = true;
        continue;
      }
      final canonicalId = OfflinePack.packIdForCountry(pack.aoiId);
      if (seenIds.contains(canonicalId)) {
        manifestChanged = true;
        continue;
      }

      final validYearFiles = <int, String>{};
      final validYearBytes = <int, int>{};
      final validYearSourceLayers = <int, String>{};
      for (final entry in pack.extentYearFiles.entries) {
        final file = File(p.join(packsDir.path, entry.value));
        if (await file.exists()) {
          validYearFiles[entry.key] = entry.value;
          final recorded = pack.extentYearBytes[entry.key] ?? 0;
          validYearBytes[entry.key] = recorded > 0
              ? recorded
              : await file.length();
          final sourceLayer = pack.extentYearSourceLayers[entry.key];
          if (sourceLayer != null) {
            validYearSourceLayers[entry.key] = sourceLayer;
          }
        } else {
          manifestChanged = true;
        }
      }

      final validLayerFiles = <GmwLayerId, String>{};
      final validLayerBytes = <GmwLayerId, int>{};
      final validLayerSourceLayers = <GmwLayerId, String>{};
      for (final entry in pack.layerFiles.entries) {
        if (entry.key == GmwLayerId.mangroveExtent) {
          manifestChanged = true;
          continue;
        }
        final file = File(p.join(packsDir.path, entry.value));
        if (await file.exists()) {
          validLayerFiles[entry.key] = entry.value;
          final recorded = pack.layerFileBytes[entry.key] ?? 0;
          validLayerBytes[entry.key] = recorded > 0
              ? recorded
              : await file.length();
          final sourceLayer = pack.layerSourceLayers[entry.key];
          if (sourceLayer != null) {
            validLayerSourceLayers[entry.key] = sourceLayer;
          }
        } else {
          manifestChanged = true;
        }
      }

      String? validBasemapFile;
      var validBasemapBytes = 0;
      if (pack.basemapFile != null && pack.basemapFile!.isNotEmpty) {
        final bmFile = File(p.join(packsDir.path, pack.basemapFile!));
        if (await bmFile.exists()) {
          validBasemapFile = pack.basemapFile;
          validBasemapBytes = pack.basemapBytes > 0
              ? pack.basemapBytes
              : await bmFile.length();
        } else {
          manifestChanged = true;
        }
      }

      String? validVectorBasemapFile;
      var validVectorBasemapBytes = 0;
      if (pack.vectorBasemapFile != null &&
          pack.vectorBasemapFile!.isNotEmpty) {
        final vecFile = File(p.join(packsDir.path, pack.vectorBasemapFile!));
        if (await vecFile.exists()) {
          validVectorBasemapFile = pack.vectorBasemapFile;
          validVectorBasemapBytes = pack.vectorBasemapBytes > 0
              ? pack.vectorBasemapBytes
              : await vecFile.length();
        } else {
          manifestChanged = true;
        }
      }

      if (validYearFiles.isEmpty &&
          validLayerFiles.isEmpty &&
          validBasemapFile == null &&
          validVectorBasemapFile == null) {
        manifestChanged = true;
        continue;
      }

      final validYears = validYearFiles.keys.toSet();
      if (validYears.length != pack.downloadedYears.length ||
          !validYears.containsAll(pack.downloadedYears) ||
          pack.id != canonicalId) {
        manifestChanged = true;
      }

      final totalBytes =
          validYearBytes.values.fold<int>(0, (s, b) => s + b) +
          validLayerBytes.values.fold<int>(0, (s, b) => s + b) +
          validBasemapBytes +
          validVectorBasemapBytes;

      seenIds.add(canonicalId);
      cleaned.add(
        pack.copyWith(
          id: canonicalId,
          downloadedYears: validYears,
          extentYearFiles: validYearFiles,
          extentYearBytes: validYearBytes,
          extentYearSourceLayers: validYearSourceLayers,
          layerFiles: validLayerFiles,
          layerFileBytes: validLayerBytes,
          layerSourceLayers: validLayerSourceLayers,
          basemapFile: validBasemapFile,
          clearBasemap: validBasemapFile == null,
          basemapBytes: validBasemapBytes,
          vectorBasemapFile: validVectorBasemapFile,
          clearVectorBasemap: validVectorBasemapFile == null,
          vectorBasemapBytes: validVectorBasemapBytes,
          bytesOnDisk: totalBytes,
        ),
      );
    }

    if (manifestChanged) {
      await saveManifest(cleaned);
    }

    if (catalog != null) {
      return [for (final pack in cleaned) evaluateSyncStatus(pack, catalog)];
    }
    return cleaned;
  }

  Future<void> saveManifest(List<OfflinePack> packs) async {
    final packsDir = await _ensurePacksDir();
    final manifestFile = File(p.join(packsDir.path, _manifestFileName));
    await manifestFile.writeAsString(
      jsonEncode([for (final pack in packs) pack.toJson()]),
      flush: true,
    );
  }

  /// Creates or incrementally updates the single deduplicated offline pack for
  /// [country], downloading ONLY newly added extent years/layers and deleting
  /// unselected local `.pmtiles` files from disk.
  ///
  /// Returns `null` if both [targetYears] and [targetOtherLayers] are empty
  /// (after deleting the country pack from disk and `manifest.json`).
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
  }) async {
    final packsDir = await _ensurePacksDir();
    final packId = OfflinePack.packIdForCountry(country.id);
    final packDir = Directory(p.join(packsDir.path, packId));

    final existingPacks = await loadPacks();
    final existingPack = existingPacks
        .where((pack) => pack.id == packId)
        .firstOrNull;

    final effectiveMinZoom = minZoom ?? existingPack?.minZoom ?? 2;
    final effectiveMaxZoom = maxZoom ?? existingPack?.maxZoom ?? 10;
    final cleanTargetYears = {
      for (final y in targetYears)
        if (y >= minExtentYear && y <= maxExtentYear) y,
    };
    final cleanTargetOther = {
      for (final id in targetOtherLayers)
        if (id != GmwLayerId.mangroveExtent) id,
    };
    final hadBasemap = existingPack?.hasOfflineBasemap ?? false;
    final targetBasemap = includeBasemap ?? hadBasemap;
    final hadVectorBasemap = existingPack?.hasOfflineVectorBasemap ?? false;
    final targetVectorBasemap = includeVectorBasemap ?? hadVectorBasemap;

    if (cleanTargetYears.isEmpty &&
        cleanTargetOther.isEmpty &&
        !targetBasemap &&
        !targetVectorBasemap) {
      if (await packDir.exists()) {
        await packDir.delete(recursive: true);
      }
      final remaining = existingPacks.where((p) => p.id != packId).toList();
      await saveManifest(remaining);
      return null;
    }

    final existingYears =
        existingPack?.extentYearFiles.keys.toSet() ?? const <int>{};
    final existingOther =
        existingPack?.downloadedNonExtentLayers ?? const <GmwLayerId>{};

    final yearsToAdd = cleanTargetYears.difference(existingYears).toList()
      ..sort();
    final yearsToRemove = existingYears.difference(cleanTargetYears).toList()
      ..sort();
    final layersToAdd = cleanTargetOther.difference(existingOther).toList();
    final layersToRemove = existingOther.difference(cleanTargetOther).toList();
    final addBasemap = targetBasemap && !hadBasemap;
    final removeBasemap = !targetBasemap && hadBasemap;
    final addVectorBasemap = targetVectorBasemap && !hadVectorBasemap;
    final removeVectorBasemap = !targetVectorBasemap && hadVectorBasemap;

    final totalOps =
        (yearsToAdd.length +
                layersToAdd.length +
                yearsToRemove.length +
                layersToRemove.length +
                (addBasemap ? 1 : 0) +
                (removeBasemap ? 1 : 0) +
                (addVectorBasemap ? 1 : 0) +
                (removeVectorBasemap ? 1 : 0))
            .clamp(1, 9999);

    var completedOps = 0;
    onProgress?.call(
      PackDownloadProgress(
        packId: packId,
        packName: country.name,
        currentLayerLabel: 'Preparing ${country.name}…',
        progress: 0.02,
        completedLayers: 0,
        totalLayers: totalOps,
      ),
    );

    if (!await packDir.exists()) {
      await packDir.create(recursive: true);
    }

    final nextYearFiles = Map<int, String>.from(
      existingPack?.extentYearFiles ?? const {},
    );
    final nextYearBytes = Map<int, int>.from(
      existingPack?.extentYearBytes ?? const {},
    );
    final nextYearSourceLayers = Map<int, String>.from(
      existingPack?.extentYearSourceLayers ?? const {},
    );
    final nextLayerFiles = Map<GmwLayerId, String>.from(
      existingPack?.layerFiles ?? const {},
    )..remove(GmwLayerId.mangroveExtent);
    final nextLayerBytes = Map<GmwLayerId, int>.from(
      existingPack?.layerFileBytes ?? const {},
    )..remove(GmwLayerId.mangroveExtent);
    final nextLayerSourceLayers = Map<GmwLayerId, String>.from(
      existingPack?.layerSourceLayers ?? const {},
    )..remove(GmwLayerId.mangroveExtent);
    final nextUpdatedAt = Map<GmwLayerId, String>.from(
      existingPack?.layerUpdatedAt ?? const {},
    );
    var nextBasemapFile = existingPack?.basemapFile;
    var nextBasemapBytes = existingPack?.basemapBytes ?? 0;
    var nextVectorBasemapFile = existingPack?.vectorBasemapFile;
    var nextVectorBasemapBytes = existingPack?.vectorBasemapBytes ?? 0;

    // 1. Delete unselected files first to free disk space.
    if (removeVectorBasemap) {
      onProgress?.call(
        PackDownloadProgress(
          packId: packId,
          packName: country.name,
          currentLayerLabel: 'Removing Light/Dark Basemap…',
          progress: (completedOps / totalOps).clamp(0.02, 0.99),
          completedLayers: completedOps,
          totalLayers: totalOps,
        ),
      );
      if (nextVectorBasemapFile != null) {
        final vecFile = File(p.join(packsDir.path, nextVectorBasemapFile));
        if (await vecFile.exists()) {
          await vecFile.delete();
        }
      }
      nextVectorBasemapFile = null;
      nextVectorBasemapBytes = 0;
      completedOps++;
    }
    if (removeBasemap) {
      onProgress?.call(
        PackDownloadProgress(
          packId: packId,
          packName: country.name,
          currentLayerLabel: 'Removing Satellite Basemap…',
          progress: (completedOps / totalOps).clamp(0.02, 0.99),
          completedLayers: completedOps,
          totalLayers: totalOps,
        ),
      );
      if (nextBasemapFile != null) {
        final bmFile = File(p.join(packsDir.path, nextBasemapFile));
        if (await bmFile.exists()) {
          await bmFile.delete();
        }
      }
      nextBasemapFile = null;
      nextBasemapBytes = 0;
      completedOps++;
    }
    for (final year in yearsToRemove) {
      onProgress?.call(
        PackDownloadProgress(
          packId: packId,
          packName: country.name,
          currentLayerLabel: 'Removing Mangrove Extent $year…',
          progress: (completedOps / totalOps).clamp(0.02, 0.99),
          completedLayers: completedOps,
          totalLayers: totalOps,
        ),
      );
      final relPath = nextYearFiles.remove(year);
      if (relPath != null) {
        final file = File(p.join(packsDir.path, relPath));
        if (await file.exists()) {
          await file.delete();
        }
      }
      nextYearBytes.remove(year);
      nextYearSourceLayers.remove(year);
      completedOps++;
    }

    for (final layerId in layersToRemove) {
      final label = _layerTitle(layerId, catalog);
      onProgress?.call(
        PackDownloadProgress(
          packId: packId,
          packName: country.name,
          currentLayerLabel: 'Removing $label…',
          progress: (completedOps / totalOps).clamp(0.02, 0.99),
          completedLayers: completedOps,
          totalLayers: totalOps,
        ),
      );
      final relPath = nextLayerFiles.remove(layerId);
      if (relPath != null) {
        final file = File(p.join(packsDir.path, relPath));
        if (await file.exists()) {
          await file.delete();
        }
      }
      nextLayerBytes.remove(layerId);
      nextLayerSourceLayers.remove(layerId);
      nextUpdatedAt.remove(layerId);
      completedOps++;
    }

    if (nextYearFiles.isEmpty) {
      nextUpdatedAt.remove(GmwLayerId.mangroveExtent);
    }

    final bbox = GeoBbox(
      west: country.west,
      south: country.south,
      east: country.east,
      north: country.north,
    );

    // 2. Download newly added Mangrove Extent years (never re-downloading kept years).
    final rawExtentAsset = catalog.layers[GmwLayerId.mangroveExtent];
    for (final year in yearsToAdd) {
      final yearAsset = rawExtentAsset?.resolveForYear(year);
      final fileName = 'extent_$year.pmtiles';
      final outFile = File(p.join(packDir.path, fileName));
      final label = 'Mangrove Extent $year';

      onProgress?.call(
        PackDownloadProgress(
          packId: packId,
          packName: country.name,
          currentLayerLabel: 'Downloading $label…',
          progress: (completedOps / totalOps).clamp(0.02, 0.99),
          completedLayers: completedOps,
          totalLayers: totalOps,
        ),
      );

      if (yearAsset != null && yearAsset.isRemote) {
        final result = await _extractor.extractBbox(
          remoteUrl: Uri.parse(yearAsset.pmtilesUrl!),
          bbox: bbox,
          minZoom: effectiveMinZoom,
          maxZoom: effectiveMaxZoom,
          outputFile: outFile,
          onProgress: (pTile) {
            final overall = (completedOps + pTile.fraction) / totalOps;
            onProgress?.call(
              PackDownloadProgress(
                packId: packId,
                packName: country.name,
                currentLayerLabel: 'Downloading $label…',
                progress: overall.clamp(0.02, 0.99),
                completedLayers: completedOps,
                totalLayers: totalOps,
              ),
            );
          },
        );
        nextYearFiles[year] = p.join(packId, fileName);
        nextYearBytes[year] = result.bytesWritten;
        nextYearSourceLayers[year] =
            yearAsset.sourceLayer ?? 'gmw_v4112_${year}_mng_ext_vec';
        nextUpdatedAt[GmwLayerId.mangroveExtent] = yearAsset.updatedAt;
      } else {
        final archive = _writer.buildArchive(
          tilesById: {
            zxyToTileId(effectiveMinZoom, 0, 0): Uint8List.fromList(
              utf8.encode('gmw-local-extent-$year-${country.id}'),
            ),
          },
          tileType: PmTilesTileType.mvt,
          tileCompression: PmTilesCompression.none,
          minZoom: effectiveMinZoom,
          maxZoom: effectiveMaxZoom,
          bounds: bbox,
          metadata: {
            'name': label,
            'layer_id': GmwLayerId.mangroveExtent.name,
            'year': year,
            'aoi_id': country.id,
          },
        );
        await outFile.writeAsBytes(archive, flush: true);
        nextYearFiles[year] = p.join(packId, fileName);
        nextYearBytes[year] = archive.length;
        nextYearSourceLayers[year] =
            yearAsset?.sourceLayer ?? 'gmw_v4112_${year}_mng_ext_vec';
        nextUpdatedAt[GmwLayerId.mangroveExtent] =
            yearAsset?.updatedAt ?? catalog.updatedAt;
      }
      completedOps++;
    }

    // 3. Download newly added non-extent layers (never re-downloading kept layers).
    for (final layerId in layersToAdd) {
      final asset = catalog.layers[layerId];
      final fileName = '${layerId.name}.pmtiles';
      final outFile = File(p.join(packDir.path, fileName));
      final label = _layerTitle(layerId, catalog);

      onProgress?.call(
        PackDownloadProgress(
          packId: packId,
          packName: country.name,
          currentLayerLabel: 'Downloading $label…',
          progress: (completedOps / totalOps).clamp(0.02, 0.99),
          completedLayers: completedOps,
          totalLayers: totalOps,
        ),
      );

      if (asset != null && asset.isRemote) {
        final result = await _extractor.extractBbox(
          remoteUrl: Uri.parse(asset.pmtilesUrl!),
          bbox: bbox,
          minZoom: effectiveMinZoom,
          maxZoom: effectiveMaxZoom,
          outputFile: outFile,
          onProgress: (pTile) {
            final overall = (completedOps + pTile.fraction) / totalOps;
            onProgress?.call(
              PackDownloadProgress(
                packId: packId,
                packName: country.name,
                currentLayerLabel: 'Downloading $label…',
                progress: overall.clamp(0.02, 0.99),
                completedLayers: completedOps,
                totalLayers: totalOps,
              ),
            );
          },
        );
        nextLayerFiles[layerId] = p.join(packId, fileName);
        nextLayerBytes[layerId] = result.bytesWritten;
        if (asset.sourceLayer != null) {
          nextLayerSourceLayers[layerId] = asset.sourceLayer!;
        }
        nextUpdatedAt[layerId] = asset.updatedAt;
      } else {
        final archive = _writer.buildArchive(
          tilesById: {
            zxyToTileId(effectiveMinZoom, 0, 0): Uint8List.fromList(
              utf8.encode('gmw-local-layer-${layerId.name}-${country.id}'),
            ),
          },
          tileType: asset?.tileType == PortolanTileType.raster
              ? PmTilesTileType.webp
              : PmTilesTileType.mvt,
          tileCompression: PmTilesCompression.none,
          minZoom: effectiveMinZoom,
          maxZoom: effectiveMaxZoom,
          bounds: bbox,
          metadata: {
            'name': label,
            'layer_id': layerId.name,
            'aoi_id': country.id,
          },
        );
        await outFile.writeAsBytes(archive, flush: true);
        nextLayerFiles[layerId] = p.join(packId, fileName);
        nextLayerBytes[layerId] = archive.length;
        if (asset?.sourceLayer != null) {
          nextLayerSourceLayers[layerId] = asset!.sourceLayer!;
        }
        nextUpdatedAt[layerId] = asset?.updatedAt ?? catalog.updatedAt;
      }
      completedOps++;
    }

    // 4. Download Satellite Basemap (z2–z11, stored strictly separate from overlays).
    if (addBasemap) {
      final outFile = File(p.join(packDir.path, basemapFileName));
      final est = BasemapTileDownloader.estimateForBbox(bbox);
      final label = 'Satellite Basemap (z2–z${est.effectiveMaxZoom})';
      onProgress?.call(
        PackDownloadProgress(
          packId: packId,
          packName: country.name,
          currentLayerLabel: 'Downloading $label…',
          progress: (completedOps / totalOps).clamp(0.02, 0.99),
          completedLayers: completedOps,
          totalLayers: totalOps,
        ),
      );
      final result = await _basemapDownloader.downloadBbox(
        bbox: bbox,
        outputFile: outFile,
        onProgress: (pTile) {
          final overall = (completedOps + pTile.fraction) / totalOps;
          onProgress?.call(
            PackDownloadProgress(
              packId: packId,
              packName: country.name,
              currentLayerLabel:
                  'Downloading $label (${pTile.tilesFetched}/${pTile.totalTiles})…',
              progress: overall.clamp(0.02, 0.99),
              completedLayers: completedOps,
              totalLayers: totalOps,
            ),
          );
        },
      );
      nextBasemapFile = p.join(packId, basemapFileName);
      nextBasemapBytes = result.bytesWritten;
      completedOps++;
    }

    // 5. Download Protomaps Light & Dark Vector Basemap (z0–z12, separate archive).
    if (addVectorBasemap) {
      final remoteVecUrl = catalog.basemapAsset?.pmtilesUrl;
      if (remoteVecUrl != null && remoteVecUrl.isNotEmpty) {
        final outFile = File(p.join(packDir.path, vectorBasemapFileName));
        onProgress?.call(
          PackDownloadProgress(
            packId: packId,
            packName: country.name,
            currentLayerLabel: 'Downloading Light/Dark Basemap…',
            progress: (completedOps / totalOps).clamp(0.02, 0.99),
            completedLayers: completedOps,
            totalLayers: totalOps,
          ),
        );
        final result = await _extractor.extractBbox(
          remoteUrl: Uri.parse(remoteVecUrl),
          bbox: bbox,
          minZoom: 0,
          maxZoom: 12,
          outputFile: outFile,
          onProgress: (pTile) {
            final overall = (completedOps + pTile.fraction) / totalOps;
            onProgress?.call(
              PackDownloadProgress(
                packId: packId,
                packName: country.name,
                currentLayerLabel:
                    'Downloading Light/Dark Basemap (${pTile.tilesFetched}/${pTile.totalTiles})…',
                progress: overall.clamp(0.02, 0.99),
                completedLayers: completedOps,
                totalLayers: totalOps,
              ),
            );
          },
        );
        nextVectorBasemapFile = p.join(packId, vectorBasemapFileName);
        nextVectorBasemapBytes = result.bytesWritten;
      }
      completedOps++;
    }

    onProgress?.call(
      PackDownloadProgress(
        packId: packId,
        packName: country.name,
        currentLayerLabel: 'Finalizing ${country.name}…',
        progress: 1.0,
        completedLayers: totalOps,
        totalLayers: totalOps,
      ),
    );

    final totalBytes =
        nextYearBytes.values.fold<int>(0, (s, b) => s + b) +
        nextLayerBytes.values.fold<int>(0, (s, b) => s + b) +
        nextBasemapBytes +
        nextVectorBasemapBytes;
    final nowLabel = _formatTodayLabel(DateTime.now());

    final updatedPack = OfflinePack(
      id: packId,
      aoiId: country.id,
      name: country.name,
      updatedLabel: 'Updated $nowLabel',
      downloadedYears: nextYearFiles.keys.toSet(),
      syncStatus: OfflinePackSyncStatus.synced,
      bbox: bbox,
      minZoom: effectiveMinZoom,
      maxZoom: effectiveMaxZoom,
      extentYearFiles: nextYearFiles,
      extentYearBytes: nextYearBytes,
      extentYearSourceLayers: nextYearSourceLayers,
      layerFiles: nextLayerFiles,
      layerFileBytes: nextLayerBytes,
      layerSourceLayers: nextLayerSourceLayers,
      layerUpdatedAt: nextUpdatedAt,
      basemapFile: nextBasemapFile,
      basemapBytes: nextBasemapBytes,
      vectorBasemapFile: nextVectorBasemapFile,
      vectorBasemapBytes: nextVectorBasemapBytes,
      bytesOnDisk: totalBytes,
    );

    final hasExisting = existingPacks.any((pack) => pack.id == packId);
    final nextPacks = hasExisting
        ? [
            for (final pack in existingPacks)
              if (pack.id == packId) updatedPack else pack,
          ]
        : [updatedPack, ...existingPacks];
    await saveManifest(nextPacks);
    return updatedPack;
  }

  /// Removes a country pack from `manifest.json` and deletes all its files from disk.
  Future<List<OfflinePack>> deletePack(String packId) async {
    final packsDir = await _ensurePacksDir();
    final packDir = Directory(p.join(packsDir.path, packId));
    if (await packDir.exists()) {
      await packDir.delete(recursive: true);
    }

    final existing = await loadPacks();
    final remaining = existing.where((pack) => pack.id != packId).toList();
    await saveManifest(remaining);
    return remaining;
  }

  /// Resolves local `pmtiles://file:///...` sources on disk, prioritizing the
  /// active country ([preferredAoiId]) when multiple countries are cached.
  Future<ResolvedOfflineSources> resolveLocalSources(
    List<OfflinePack> packs, {
    String? preferredAoiId,
  }) async {
    if (packs.isEmpty) return const ResolvedOfflineSources();
    final packsDir = await _ensurePacksDir();

    final orderedPacks = [
      if (preferredAoiId != null)
        ...packs.where((p) => p.aoiId == preferredAoiId),
      ...packs.where((p) => p.aoiId != preferredAoiId),
    ];

    final extentByYear = <int, LocalPmTilesSource>{};
    final layers = <GmwLayerId, LocalPmTilesSource>{};
    LocalPmTilesSource? basemap;
    LocalPmTilesSource? vectorBasemap;

    for (final pack in orderedPacks) {
      if (basemap == null &&
          pack.basemapFile != null &&
          pack.basemapFile!.isNotEmpty) {
        final bmFile = File(p.join(packsDir.path, pack.basemapFile!));
        if (await bmFile.exists()) {
          basemap = LocalPmTilesSource(
            uri: 'pmtiles://${p.toUri(bmFile.path)}',
          );
        }
      }
      if (vectorBasemap == null &&
          pack.vectorBasemapFile != null &&
          pack.vectorBasemapFile!.isNotEmpty) {
        final vecFile = File(p.join(packsDir.path, pack.vectorBasemapFile!));
        if (await vecFile.exists()) {
          vectorBasemap = LocalPmTilesSource(
            uri: 'pmtiles://${p.toUri(vecFile.path)}',
          );
        }
      }
      for (final entry in pack.extentYearFiles.entries) {
        if (extentByYear.containsKey(entry.key)) continue;
        final file = File(p.join(packsDir.path, entry.value));
        if (await file.exists()) {
          extentByYear[entry.key] = LocalPmTilesSource(
            uri: 'pmtiles://${p.toUri(file.path)}',
            sourceLayer: pack.extentYearSourceLayers[entry.key],
          );
        }
      }
      for (final entry in pack.layerFiles.entries) {
        if (entry.key == GmwLayerId.mangroveExtent) continue;
        if (layers.containsKey(entry.key)) continue;
        final file = File(p.join(packsDir.path, entry.value));
        if (await file.exists()) {
          layers[entry.key] = LocalPmTilesSource(
            uri: 'pmtiles://${p.toUri(file.path)}',
            sourceLayer: pack.layerSourceLayers[entry.key],
          );
        }
      }
    }

    return ResolvedOfflineSources(
      extentByYear: extentByYear,
      layers: layers,
      basemap: basemap,
      vectorBasemap: vectorBasemap,
    );
  }

  OfflinePack evaluateSyncStatus(OfflinePack pack, PortolanCatalog catalog) {
    if (pack.layerUpdatedAt.isEmpty) return pack;
    for (final entry in pack.layerUpdatedAt.entries) {
      final remoteAsset = catalog.layers[entry.key];
      if (remoteAsset != null &&
          remoteAsset.updatedAt.isNotEmpty &&
          entry.value.isNotEmpty &&
          remoteAsset.updatedAt.compareTo(entry.value) > 0) {
        return pack.copyWith(syncStatus: OfflinePackSyncStatus.outdated);
      }
    }
    return pack.copyWith(syncStatus: OfflinePackSyncStatus.synced);
  }

  static String _layerTitle(GmwLayerId id, PortolanCatalog catalog) {
    final fromCatalog = catalog.layers[id]?.title;
    if (fromCatalog != null && fromCatalog.isNotEmpty) return fromCatalog;
    return switch (id) {
      GmwLayerId.mangroveExtent => 'Mangrove Extent',
      GmwLayerId.mangroveExtent2020 => 'Mangrove Extent 2020',
      GmwLayerId.mangroveChange => 'Mangrove Net Change',
      GmwLayerId.deforestationAlerts => 'Mangrove Disturbance Alerts',
      GmwLayerId.monthlyMosaics => 'Monthly Satellite Mosaics',
      GmwLayerId.tidalMarshes => 'Tidal Marshes',
      GmwLayerId.sentinel2Cloudless => 'Sentinel-2 Cloudless',
    };
  }

  static String _formatTodayLabel(DateTime dt) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final day = dt.day.toString().padLeft(2, '0');
    return '${months[dt.month - 1]} $day, ${dt.year}';
  }
}
