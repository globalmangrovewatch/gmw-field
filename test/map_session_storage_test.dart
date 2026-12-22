import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gmw_mobile/core/constants/gmw_aois.dart';
import 'package:gmw_mobile/features/map/models/map_layer_state.dart';
import 'package:gmw_mobile/features/map/providers/map_state_provider.dart';
import 'package:gmw_mobile/features/map/services/map_session_storage.dart';
import 'package:gmw_mobile/features/map/utils/month_period.dart';
import 'package:gmw_mobile/features/offline_packs/providers/offline_packs_provider.dart';
import 'package:gmw_mobile/features/offline_packs/services/pmtiles_v3.dart';
import 'package:path/path.dart' as p;

const _ecuadorAoi = AreaOfInterest(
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
  biodiversitySubtitle: 'National Synthesis · GMW v4.1.12',
  speciesCount: 12,
  isCachedOffline: false,
);

void main() {
  test('starts in Bangladesh (BGD) by default on first launch', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final state = container.read(mapStateProvider);
    expect(state.activeAoi.id, 'BGD');
    expect(state.activeAoi.name, 'Bangladesh');
    expect(state.activeAoi.lon, closeTo(89.8, 1e-6));
    expect(state.activeAoi.lat, closeTo(22.1, 1e-6));
    expect(state.activeAoi.defaultZoom, closeTo(7.5, 1e-6));
    expect(state.savedCamera, isNull);
    for (final id in GmwLayerId.values) {
      expect(state.layer(id).opacity, 1.0);
    }
  });

  test('persists and restores active AOI, camera/bbox, basemap, tab, layer order, toggles, opacities, periods, and expanded offline cards', () async {
    final tempDir = await Directory.systemTemp.createTemp('gmw_session_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final storage = MapSessionStorage(
      documentsDirectoryProvider: () async => tempDir,
    );

    // 1. Mutate every piece of session state.
    final firstContainer = ProviderContainer();
    addTearDown(firstContainer.dispose);

    final notifier = firstContainer.read(mapStateProvider.notifier);
    notifier
      ..selectAoi(_ecuadorAoi)
      ..setBasemap(BasemapMode.dark)
      ..setActiveSheetTab(MapSheetTab.overview)
      ..reorderLayer(0, 3)
      ..toggleLayer(GmwLayerId.mangroveExtent) // ON -> OFF
      ..toggleLayer(GmwLayerId.mangroveChange) // OFF -> ON
      ..setLayerOpacity(GmwLayerId.mangroveExtent, 0.42)
      ..setLayerPrimaryPeriod(GmwLayerId.mangroveExtent, '2006')
      ..setLayerPrimaryPeriod(GmwLayerId.mangroveChange, '1995')
      ..setLayerSecondaryPeriod(GmwLayerId.mangroveChange, '2020')
      ..setLayerPrimaryPeriod(GmwLayerId.deforestationAlerts, 'Mar 2022')
      ..setLayerSecondaryPeriod(GmwLayerId.deforestationAlerts, 'Aug 2025')
      ..updateCamera(
        const SavedMapCamera(
          lon: -79.92,
          lat: -2.18,
          zoom: 11.4,
          bearing: 15.0,
          pitch: 10.0,
          visibleBbox: GeoBbox(
            west: -80.4,
            south: -2.6,
            east: -79.4,
            north: -1.7,
          ),
        ),
      );
    firstContainer.read(expandedPackIdsProvider.notifier).expand('country_ECU');

    final expectedOrder = List<GmwLayerId>.from(
      firstContainer.read(mapStateProvider).layerOrder,
    );
    final persisted = firstContainer
        .read(mapStateProvider)
        .toPersistedSession(
          expandedOfflinePackIds: firstContainer.read(expandedPackIdsProvider),
        );
    await storage.save(persisted);

    // 2. Load from disk in a brand-new container (simulating cold app restart).
    final loaded = await MapSessionStorage(
      documentsDirectoryProvider: () async => tempDir,
    ).load();
    expect(loaded, isNotNull);

    final secondContainer = ProviderContainer(
      overrides: [initialAppSessionProvider.overrideWithValue(loaded)],
    );
    addTearDown(secondContainer.dispose);

    final restored = secondContainer.read(mapStateProvider);
    expect(restored.activeAoi.id, 'ECU');
    expect(restored.activeAoi.name, 'Ecuador');
    expect(restored.basemap, BasemapMode.dark);
    expect(restored.activeSheetTab, MapSheetTab.overview);
    expect(restored.layerOrder, expectedOrder);

    final extent = restored.layer(GmwLayerId.mangroveExtent);
    expect(extent.enabled, isFalse);
    expect(extent.opacity, closeTo(0.42, 1e-6));
    expect(extent.primaryPeriodValue, '2006');

    final change = restored.layer(GmwLayerId.mangroveChange);
    expect(change.enabled, isTrue);
    expect(change.primaryPeriodValue, '1995');
    expect(change.secondaryPeriodValue, '2020');

    final alerts = restored.layer(GmwLayerId.deforestationAlerts);
    expect(alerts.primaryPeriodValue, 'Mar 2022');
    expect(alerts.secondaryPeriodValue, 'Aug 2025');

    expect(restored.savedCamera, isNotNull);
    expect(restored.savedCamera!.lon, closeTo(-79.92, 1e-6));
    expect(restored.savedCamera!.lat, closeTo(-2.18, 1e-6));
    expect(restored.savedCamera!.zoom, closeTo(11.4, 1e-6));
    expect(restored.savedCamera!.bearing, closeTo(15.0, 1e-6));
    expect(restored.savedCamera!.pitch, closeTo(10.0, 1e-6));
    expect(restored.savedCamera!.visibleBbox?.west, closeTo(-80.4, 1e-6));
    expect(restored.savedCamera!.visibleBbox?.north, closeTo(-1.7, 1e-6));

    expect(secondContainer.read(expandedPackIdsProvider), const {
      'country_ECU',
    });

    // 3. Live STAC temporal sync after restore must preserve the user's custom dates.
    secondContainer
        .read(mapStateProvider.notifier)
        .syncAlertTemporalBounds(
          minMonth: const MonthYear(2019, 1),
          maxMonth: const MonthYear(2026, 10),
        );
    final alertsAfterSync = secondContainer
        .read(mapStateProvider)
        .layer(GmwLayerId.deforestationAlerts);
    expect(alertsAfterSync.primaryPeriodValue, 'Mar 2022');
    expect(alertsAfterSync.secondaryPeriodValue, 'Aug 2025');
  });

  test('returns null cleanly when gmw_session_state.json is corrupt', () async {
    final tempDir = await Directory.systemTemp.createTemp('gmw_session_bad_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final badFile = File(p.join(tempDir.path, MapSessionStorage.fileName));
    await badFile.writeAsString('{not valid json!!!');

    final storage = MapSessionStorage(
      documentsDirectoryProvider: () async => tempDir,
    );
    expect(await storage.load(), isNull);
  });

  test('appends newly added tidalMarshes and sentinel2Cloudless layers last and disabled when restoring older sessions', () {
    const legacySession = PersistedAppSession(
      activeAoi: _ecuadorAoi,
      basemap: BasemapMode.satellite,
      activeSheetTab: MapSheetTab.layers,
      layerOrder: [
        GmwLayerId.deforestationAlerts,
        GmwLayerId.mangroveExtent,
        GmwLayerId.mangroveExtent2020,
        GmwLayerId.mangroveChange,
        GmwLayerId.monthlyMosaics,
      ],
      layers: {
        GmwLayerId.mangroveExtent: PersistedLayerState(
          enabled: true,
          opacity: 0.75,
        ),
      },
    );

    final container = ProviderContainer(
      overrides: [initialAppSessionProvider.overrideWithValue(legacySession)],
    );
    addTearDown(container.dispose);

    final state = container.read(mapStateProvider);
    expect(
      state.layerOrder[state.layerOrder.length - 2],
      GmwLayerId.tidalMarshes,
    );
    expect(state.layerOrder.last, GmwLayerId.sentinel2Cloudless);
    expect(state.layer(GmwLayerId.tidalMarshes).enabled, isFalse);
    expect(state.layer(GmwLayerId.sentinel2Cloudless).enabled, isFalse);
    expect(
      state.layer(GmwLayerId.sentinel2Cloudless).primaryPeriodValue,
      '2025',
    );
  });

  test(
    'persists and restores sentinel2Cloudless enabled state and selected year',
    () async {
      final tempDir = await Directory.systemTemp.createTemp('gmw_s2_session_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });
      final storage = MapSessionStorage(
        documentsDirectoryProvider: () async => tempDir,
      );

      final firstContainer = ProviderContainer();
      addTearDown(firstContainer.dispose);
      firstContainer.read(mapStateProvider.notifier)
        ..toggleLayer(GmwLayerId.sentinel2Cloudless)
        ..setLayerOpacity(GmwLayerId.sentinel2Cloudless, 0.65)
        ..setLayerPrimaryPeriod(GmwLayerId.sentinel2Cloudless, '2018');

      await storage.save(
        firstContainer.read(mapStateProvider).toPersistedSession(),
      );
      final loaded = await storage.load();
      expect(loaded, isNotNull);

      final secondContainer = ProviderContainer(
        overrides: [initialAppSessionProvider.overrideWithValue(loaded)],
      );
      addTearDown(secondContainer.dispose);
      final restored = secondContainer
          .read(mapStateProvider)
          .layer(GmwLayerId.sentinel2Cloudless);
      expect(restored.enabled, isTrue);
      expect(restored.opacity, closeTo(0.65, 1e-6));
      expect(restored.primaryPeriodValue, '2018');
    },
  );

  test('ignores removed mangroveAge2025 and yearsSinceLoss keys in legacy session JSON', () {
    final legacyJson = <String, Object?>{
      'version': 1,
      'activeAoi': {
        'id': _ecuadorAoi.id,
        'name': _ecuadorAoi.name,
        'lon': _ecuadorAoi.lon,
        'lat': _ecuadorAoi.lat,
        'defaultZoom': _ecuadorAoi.defaultZoom,
        'west': _ecuadorAoi.west,
        'south': _ecuadorAoi.south,
        'east': _ecuadorAoi.east,
        'north': _ecuadorAoi.north,
        'extentLabel': _ecuadorAoi.extentLabel,
        'netChangeLabel': _ecuadorAoi.netChangeLabel,
        'gainLabel': _ecuadorAoi.gainLabel,
        'lossLabel': _ecuadorAoi.lossLabel,
        'recentAlerts': _ecuadorAoi.recentAlerts,
      },
      'basemap': 'satellite',
      'activeSheetTab': 'layers',
      'layerOrder': [
        'deforestationAlerts',
        'mangroveExtent',
        'mangroveAge2025',
        'yearsSinceLoss',
        'tidalMarshes',
      ],
      'layers': {
        'mangroveExtent': {'enabled': true, 'opacity': 0.8},
        'mangroveAge2025': {'enabled': true, 'opacity': 1.0},
        'yearsSinceLoss': {'enabled': true, 'opacity': 1.0},
      },
    };

    final restored = PersistedAppSession.fromJson(legacyJson);
    expect(restored, isNotNull);
    expect(restored.layerOrder, [
      GmwLayerId.deforestationAlerts,
      GmwLayerId.mangroveExtent,
      GmwLayerId.tidalMarshes,
    ]);
    expect(restored.layers.keys, [GmwLayerId.mangroveExtent]);
  });
}
