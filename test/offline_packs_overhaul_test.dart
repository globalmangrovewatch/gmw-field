import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gmw_mobile/core/constants/gmw_aois.dart';
import 'package:gmw_mobile/core/theme/gmw_theme.dart';
import 'package:gmw_mobile/features/map/models/map_layer_state.dart';
import 'package:gmw_mobile/features/offline_packs/models/offline_pack.dart';
import 'package:gmw_mobile/features/offline_packs/providers/offline_packs_provider.dart';
import 'package:gmw_mobile/features/offline_packs/services/basemap_tile_downloader.dart';
import 'package:gmw_mobile/features/offline_packs/services/offline_pack_manager.dart';
import 'package:gmw_mobile/features/offline_packs/services/pmtiles_v3.dart';
import 'package:gmw_mobile/features/offline_packs/widgets/offline_regions_sheet.dart';
import 'package:gmw_mobile/features/portolan/models/portolan_catalog.dart';
import 'package:gmw_mobile/features/portolan/providers/portolan_provider.dart';
import 'package:gmw_mobile/features/stats/providers/stats_provider.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

const _bangladesh = AreaOfInterest(
  id: 'BGD',
  name: 'Bangladesh',
  category: 'Country',
  coordinatesLabel: '21.85°N, 90.60°E',
  lon: 90.6,
  lat: 21.85,
  minLon: 88.8,
  minLat: 20.7,
  maxLon: 92.4,
  maxLat: 23.0,
  defaultZoom: 7.5,
  extentLabel: '428,101 ha',
  extentDeltaLabel: '',
  recentAlerts: 0,
  netChangeLabel: '—',
  gainLabel: '—',
  lossLabel: '—',
  gainRatio: 0.5,
  alertAgeBuckets: [0, 0, 0, 0, 0],
  biodiversitySubtitle: '',
  speciesCount: 0,
  isCachedOffline: false,
);

const _ecuador = AreaOfInterest(
  id: 'ECU',
  name: 'Ecuador',
  category: 'Country',
  coordinatesLabel: '1.00°S, 79.85°W',
  lon: -79.85,
  lat: -1.0,
  minLon: -81.1,
  minLat: -3.5,
  maxLon: -78.6,
  maxLat: 1.5,
  defaultZoom: 7.2,
  extentLabel: '155,201 ha',
  extentDeltaLabel: '',
  recentAlerts: 0,
  netChangeLabel: '—',
  gainLabel: '—',
  lossLabel: '—',
  gainRatio: 0.5,
  alertAgeBuckets: [0, 0, 0, 0, 0],
  biodiversitySubtitle: '',
  speciesCount: 0,
  isCachedOffline: false,
);

const _localFixtureCatalog = PortolanCatalog(
  title: 'Test Fixture Catalog',
  portolanVersion: '0.3.0',
  updatedAt: '2026-12-17T00:00:00Z',
  layers: {
    GmwLayerId.mangroveExtent: PortolanLayerAsset(
      layerId: GmwLayerId.mangroveExtent,
      title: 'Mangrove Extent',
      tileType: PortolanTileType.vector,
      updatedAt: '2026-12-17T00:00:00Z',
      estimatedMbPerAoi: 12,
      yearlySourceLayers: {
        2006: 'gmw_v4112_2006_mng_ext_vec',
        2025: 'gmw_v4112_2025_mng_ext_vec',
      },
    ),
    GmwLayerId.deforestationAlerts: PortolanLayerAsset(
      layerId: GmwLayerId.deforestationAlerts,
      title: 'Deforestation Alerts',
      tileType: PortolanTileType.vector,
      sourceLayer: 'gmw_disturbance_alerts',
      updatedAt: '2026-12-17T00:00:00Z',
      estimatedMbPerAoi: 4,
    ),
  },
);

void main() {
  test('starts empty on first launch and prunes legacy mock seed packs without real files', () async {
    final tempDir = await Directory.systemTemp.createTemp('gmw_offline_empty_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final manager = OfflinePackManager(
      documentsDirectoryProvider: () async => tempDir,
    );

    // 1. Fresh directory starts completely empty.
    expect(await manager.loadPacks(), isEmpty);

    // 2. Legacy manifest containing mock Sundarbans/Mekong seed cards is pruned to empty.
    final packsDir = Directory(p.join(tempDir.path, 'offline_packs'));
    await packsDir.create(recursive: true);
    final manifestFile = File(p.join(packsDir.path, 'manifest.json'));
    await manifestFile.writeAsString(
      jsonEncode([
        {
          'id': 'sundarbans_west',
          'name': 'Sundarbans West Sector',
          'updatedLabel': 'Updated Dec 12, 2026',
          'sizeMb': 142,
          'downloadedYears': [2024, 2025],
        },
        {
          'id': 'mekong_ca_mau',
          'name': 'Mekong Delta — Ca Mau',
          'updatedLabel': 'Updated Nov 29, 2026',
          'sizeMb': 84,
          'downloadedYears': [2023, 2025],
        },
      ]),
    );

    final loaded = await manager.loadPacks();
    expect(loaded, isEmpty);
    expect(jsonDecode(await manifestFile.readAsString()), isEmpty);
  });

  test('enforces 1 card per country, incrementally adds years/layers without re-downloading existing files, and deletes removed files from disk', () async {
    final tempDir = await Directory.systemTemp.createTemp('gmw_offline_inc_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final manager = OfflinePackManager(
      documentsDirectoryProvider: () async => tempDir,
    );

    // 1. Initial download: Bangladesh 2025 only.
    final progressEvents = <PackDownloadProgress>[];
    final initial = await manager.updateCountryPack(
      country: _bangladesh,
      targetYears: const {2025},
      targetOtherLayers: const {},
      catalog: _localFixtureCatalog,
      onProgress: progressEvents.add,
    );
    expect(initial, isNotNull);
    expect(initial!.id, 'country_BGD');
    expect(initial.aoiId, 'BGD');
    expect(initial.downloadedYears, const {2025});
    expect(initial.downloadedNonExtentLayers, isEmpty);
    expect(progressEvents, isNotEmpty);
    expect(progressEvents.first.packId, 'country_BGD');

    final file2025 = File(
      p.join(
        tempDir.path,
        'offline_packs',
        'country_BGD',
        'extent_2025.pmtiles',
      ),
    );
    expect(await file2025.exists(), isTrue);
    final originalMtime2025 = await file2025.lastModified();

    // Wait briefly so any unintended overwrite would produce a newer timestamp.
    await Future<void>.delayed(const Duration(milliseconds: 20));

    // 2. Incremental update: add 2006 + Deforestation Alerts to Bangladesh.
    final updated = await manager.updateCountryPack(
      country: _bangladesh,
      targetYears: const {2006, 2025},
      targetOtherLayers: const {GmwLayerId.deforestationAlerts},
      catalog: _localFixtureCatalog,
    );
    expect(updated, isNotNull);
    expect(updated!.id, 'country_BGD');
    expect(updated.downloadedYears, const {2006, 2025});
    expect(updated.downloadedNonExtentLayers, const {
      GmwLayerId.deforestationAlerts,
    });

    // Still strictly 1 card for Bangladesh.
    final allPacks = await manager.loadPacks();
    expect(allPacks, hasLength(1));
    expect(allPacks.first.id, 'country_BGD');

    // Existing 2025 file was NOT re-downloaded/overwritten.
    expect(await file2025.lastModified(), originalMtime2025);

    final file2006 = File(
      p.join(
        tempDir.path,
        'offline_packs',
        'country_BGD',
        'extent_2006.pmtiles',
      ),
    );
    final fileAlerts = File(
      p.join(
        tempDir.path,
        'offline_packs',
        'country_BGD',
        'deforestationAlerts.pmtiles',
      ),
    );
    expect(await file2006.exists(), isTrue);
    expect(await fileAlerts.exists(), isTrue);

    // Verify per-year offline source resolution.
    final resolved = await manager.resolveLocalSources(
      allPacks,
      preferredAoiId: 'BGD',
    );
    expect(resolved.extentByYear.keys, containsAll([2006, 2025]));
    expect(resolved.layers.containsKey(GmwLayerId.deforestationAlerts), isTrue);

    // 3. Remove 2006 and Deforestation Alerts -> files deleted from disk.
    final trimmed = await manager.updateCountryPack(
      country: _bangladesh,
      targetYears: const {2025},
      targetOtherLayers: const {},
      catalog: _localFixtureCatalog,
    );
    expect(trimmed, isNotNull);
    expect(trimmed!.downloadedYears, const {2025});
    expect(trimmed.downloadedNonExtentLayers, isEmpty);
    expect(await file2025.exists(), isTrue);
    expect(await file2006.exists(), isFalse);
    expect(await fileAlerts.exists(), isFalse);
    expect(trimmed.bytesOnDisk, lessThan(updated.bytesOnDisk));

    // 4. Removing all remaining datasets deletes the country directory & card.
    final removed = await manager.updateCountryPack(
      country: _bangladesh,
      targetYears: const {},
      targetOtherLayers: const {},
      catalog: _localFixtureCatalog,
    );
    expect(removed, isNull);
    expect(await manager.loadPacks(), isEmpty);
    expect(
      await Directory(p.join(tempDir.path, 'offline_packs', 'country_BGD'))
          .exists(),
      isFalse,
    );
  });

  testWidgets(
    'OfflineRegionsSheet renders collapsible cards, 41-year grid, batched Update Offline Data, and prevents duplicate countries',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final updateGate = Completer<void>();
      final container = ProviderContainer(
        overrides: [
          offlinePacksProvider.overrideWith(
            () => _InMemoryOfflinePacksNotifier(
              initialPacks: const [
                OfflinePack(
                  id: 'country_BGD',
                  aoiId: 'BGD',
                  name: 'Bangladesh',
                  updatedLabel: 'Updated Dec 17, 2026',
                  downloadedYears: {2025},
                  extentYearFiles: {2025: 'country_BGD/extent_2025.pmtiles'},
                  extentYearBytes: {2025: 120000},
                  bytesOnDisk: 120000,
                ),
              ],
              pendingGate: updateGate,
            ),
          ),
          portolanCatalogProvider.overrideWith(
            () => _FixedPortolanCatalogNotifier(_localFixtureCatalog),
          ),
          offlineCountriesProvider.overrideWith(
            (ref) async => const [_bangladesh, _ecuador],
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: GmwTheme.light(),
            home: const Scaffold(
              body: SingleChildScrollView(
                padding: EdgeInsets.all(16),
                child: OfflineRegionsSheet(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open Download Country dialog -> verify Low/High resolution labels and no duplicate card.
      await tester.tap(find.byKey(const Key('btn_download_country')));
      await tester.pumpAndSettle();
      final resDropdown = find.byKey(const Key('dialog_resolution_dropdown'));
      await tester.ensureVisible(resDropdown);
      await tester.pumpAndSettle();
      expect(find.text('Low resolution'), findsOneWidget);
      await tester.tap(resDropdown);
      await tester.pumpAndSettle();
      expect(find.text('High resolution'), findsOneWidget);
      await tester.tap(find.text('High resolution').last);
      await tester.pumpAndSettle();
      expect(find.text('High resolution'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      // Card starts collapsed: Bangladesh visible, 41-year grid hidden, no preset dropdown.
      expect(find.byKey(const Key('offline_card_country_BGD')), findsOneWidget);
      expect(find.text('Bangladesh'), findsOneWidget);
      expect(find.byKey(const Key('year_chip_country_BGD_2006')), findsNothing);
      expect(find.text('6 yrs'), findsNothing);

      // Expand Bangladesh card -> 41-year grid and Offline Layers checklist appear.
      await tester.tap(find.byKey(const Key('btn_expand_country_BGD')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('year_chip_country_BGD_2006')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('year_chip_country_BGD_1985')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('pack_layer_country_BGD_deforestationAlerts')),
        findsOneWidget,
      );

      // Queue 2006 + Deforestation Alerts -> pending summary + Update Offline Data button appear.
      await tester.tap(find.byKey(const Key('year_chip_country_BGD_2006')));
      await tester.pump();
      await tester.ensureVisible(
        find.byKey(const Key('pack_layer_country_BGD_deforestationAlerts')),
      );
      await tester.tap(
        find.byKey(const Key('pack_layer_country_BGD_deforestationAlerts')),
      );
      await tester.pump();

      expect(find.textContaining('+2 to download'), findsOneWidget);
      expect(
        find.byKey(const Key('btn_update_offline_country_BGD')),
        findsOneWidget,
      );

      // Tap Update Offline Data -> progress bar appears immediately on the next frame.
      await tester.ensureVisible(
        find.byKey(const Key('btn_update_offline_country_BGD')),
      );
      await tester.tap(find.byKey(const Key('btn_update_offline_country_BGD')));
      await tester.pump();
      expect(find.byKey(const Key('offline_progress_banner')), findsOneWidget);

      // Complete the update -> still strictly 1 Bangladesh card with 2006, 2025 & Alerts.
      updateGate.complete();
      await tester.pumpAndSettle();

      final packsAfter = container.read(offlinePacksProvider).asData!.value;
      expect(packsAfter, hasLength(1));
      expect(packsAfter.first.downloadedYears, const {2006, 2025});
      expect(packsAfter.first.downloadedNonExtentLayers, const {
        GmwLayerId.deforestationAlerts,
      });

      // Open Download Country dialog and pick Bangladesh -> shows "Manage Bangladesh" instead of duplicating.
      await tester.ensureVisible(find.byKey(const Key('btn_download_country')));
      await tester.tap(find.byKey(const Key('btn_download_country')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('dropdown_download_country')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bangladesh (Downloaded)').last);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('btn_dialog_manage_existing')),
        findsOneWidget,
      );
      expect(find.text('Manage Bangladesh'), findsOneWidget);
    },
  );

  test('downloads, resolves, and deletes offline Satellite Basemap PMTiles archive', () async {
    final fakeJpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10]);
    var requestedTiles = 0;
    final mockHttp = MockClient((request) async {
      requestedTiles++;
      return http.Response.bytes(
        fakeJpeg,
        200,
        headers: const {'content-type': 'image/jpeg'},
      );
    });

    final tempDir = await Directory.systemTemp.createTemp('gmw_basemap_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final downloader = BasemapTileDownloader(
      httpClient: mockHttp,
      tileUrlBuilder: (z, x, y) => 'https://tiles.example.test/$z/$y/$x.jpg',
    );
    final manager = OfflinePackManager(
      documentsDirectoryProvider: () async => tempDir,
      basemapDownloader: downloader,
    );

    final created = await manager.updateCountryPack(
      country: _bangladesh,
      targetYears: const {2025},
      targetOtherLayers: const {},
      includeBasemap: true,
      catalog: _localFixtureCatalog,
    );
    expect(requestedTiles, greaterThan(100));
    expect(created, isNotNull);
    expect(created!.hasOfflineBasemap, isTrue);
    expect(created.basemapBytes, greaterThan(0));

    final bmFile = File(
      p.join(
        tempDir.path,
        'offline_packs',
        'country_BGD',
        OfflinePackManager.basemapFileName,
      ),
    );
    expect(await bmFile.exists(), isTrue);
    final header = PmTilesHeader.decode(await bmFile.readAsBytes());
    expect(header.tileType, PmTilesTileType.jpeg);
    expect(BasemapTileDownloader.defaultMaxZoom, 13);
    expect(
      BasemapTileDownloader.defaultEoxSatelliteTileUrl(13, 6120, 3600),
      'https://tiles.maps.eox.at/wmts/1.0.0/s2cloudless-2025_3857/default/GoogleMapsCompatible/13/3600/6120.jpg',
    );
    expect(header.maxZoom, 12);

    final resolved = await manager.resolveLocalSources([
      created,
    ], preferredAoiId: 'BGD');
    expect(resolved.basemap, isNotNull);
    expect(resolved.basemap!.uri, startsWith('pmtiles://file://'));

    final trimmed = await manager.updateCountryPack(
      country: _bangladesh,
      targetYears: const {2025},
      targetOtherLayers: const {},
      includeBasemap: false,
      catalog: _localFixtureCatalog,
    );
    expect(trimmed, isNotNull);
    expect(trimmed!.hasOfflineBasemap, isFalse);
    expect(await bmFile.exists(), isFalse);
    expect(trimmed.bytesOnDisk, lessThan(created.bytesOnDisk));
  });
}

class _InMemoryOfflinePacksNotifier extends OfflinePacksNotifier {
  _InMemoryOfflinePacksNotifier({required this.initialPacks, this.pendingGate});

  final List<OfflinePack> initialPacks;
  final Completer<void>? pendingGate;

  @override
  Future<List<OfflinePack>> build() async => initialPacks;

  @override
  Future<OfflinePack?> updateCountryPack({
    required AreaOfInterest country,
    required Set<int> targetYears,
    required Set<GmwLayerId> targetOtherLayers,
    bool? includeBasemap,
    bool? includeVectorBasemap,
    int? minZoom,
    int? maxZoom,
  }) async {
    final packId = OfflinePack.packIdForCountry(country.id);
    final downloadNotifier = ref.read(packDownloadStateProvider.notifier);
    downloadNotifier.update(
      ActiveDownloadState(
        isDownloading: true,
        packId: packId,
        packName: country.name,
        currentLayerLabel: 'Updating ${country.name}…',
        progress: 0.4,
      ),
    );

    if (pendingGate != null && !pendingGate!.isCompleted) {
      await pendingGate!.future;
    }

    final updatedPack = OfflinePack(
      id: packId,
      aoiId: country.id,
      name: country.name,
      updatedLabel: 'Updated Dec 17, 2026',
      downloadedYears: Set<int>.from(targetYears),
      extentYearFiles: {
        for (final y in targetYears) y: '$packId/extent_$y.pmtiles',
      },
      extentYearBytes: {for (final y in targetYears) y: 120000},
      layerFiles: {
        for (final id in targetOtherLayers) id: '$packId/${id.name}.pmtiles',
      },
      layerFileBytes: {for (final id in targetOtherLayers) id: 80000},
      bytesOnDisk:
          targetYears.length * 120000 + targetOtherLayers.length * 80000,
    );

    final current = state.asData?.value ?? initialPacks;
    final hasExisting = current.any((p) => p.id == packId);
    final next = hasExisting
        ? [
            for (final p in current)
              if (p.id == packId) updatedPack else p,
          ]
        : [updatedPack, ...current];
    state = AsyncData(next);
    downloadNotifier.clear();
    return updatedPack;
  }
}

class _FixedPortolanCatalogNotifier extends PortolanCatalogNotifier {
  _FixedPortolanCatalogNotifier(this._catalog);

  final PortolanCatalog _catalog;

  @override
  Future<PortolanCatalog> build() async => _catalog;
}
