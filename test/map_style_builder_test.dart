import 'dart:convert';

import 'package:flutter/painting.dart' show Color;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gmw_mobile/core/config/basemap_config.dart';
import 'package:gmw_mobile/core/connectivity/connectivity_service.dart';
import 'package:gmw_mobile/core/theme/gmw_tokens.dart';
import 'package:gmw_mobile/features/map/models/map_layer_state.dart';
import 'package:gmw_mobile/features/map/providers/change_animation_provider.dart';
import 'package:gmw_mobile/features/map/providers/map_state_provider.dart';
import 'package:gmw_mobile/features/map/services/map_style_builder.dart';
import 'package:gmw_mobile/features/map/widgets/gmw_map_canvas.dart';
import 'package:gmw_mobile/features/map/utils/month_period.dart';
import 'package:gmw_mobile/features/mosaics/models/planet_tfo_mosaic.dart';
import 'package:gmw_mobile/features/offline_packs/models/offline_pack.dart';
import 'package:gmw_mobile/features/portolan/models/portolan_catalog.dart';

void main() {
  const emptyGeoJson = '{"type":"FeatureCollection","features":[]}';
  const builder = MapStyleBuilder();

  test('builds separated basemap and overlay GeoJSON sources', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final state = container.read(mapStateProvider);
    const catalog = LocalDataCatalog(
      storageDirectoryPath: '/tmp/offline_packs',
      pmtilesSourceLayer: 'mangrove_extent',
      basemapGeoJson: emptyGeoJson,
      extentGeoJson: emptyGeoJson,
      changeGeoJson: emptyGeoJson,
      alertsGeoJson: emptyGeoJson,
      totalBytesOnDisk: 1024,
    );

    final decoded = jsonDecode(
      builder.buildStyleJson(catalog, state),
    ) as Map<String, Object?>;
    final sources = decoded['sources']! as Map<String, Object?>;

    expect(decoded['version'], 8);
    expect(
      sources.keys,
      containsAll([
        MapStyleBuilder.basemapSourceId,
        MapStyleBuilder.extentSourceId,
        MapStyleBuilder.changeSourceId,
        MapStyleBuilder.alertsSourceId,
      ]),
    );
    final extentSource =
        sources[MapStyleBuilder.extentSourceId]! as Map<String, Object?>;
    expect(extentSource['type'], 'geojson');
  });

  test(
    'uses pmtiles:// vector source when local .pmtiles archive is present',
    () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      container
          .read(mapStateProvider.notifier)
          .toggleLayer(GmwLayerId.mangroveChange);
      final state = container.read(mapStateProvider);

      const catalog = LocalDataCatalog(
        storageDirectoryPath: '/tmp/offline_packs',
        pmtilesUri:
            'pmtiles://file:///tmp/offline_packs/sundarbans_extent.pmtiles',
        pmtilesSourceLayer: 'mangrove_extent',
        basemapGeoJson: emptyGeoJson,
        extentGeoJson: emptyGeoJson,
        changeGeoJson: emptyGeoJson,
        alertsGeoJson: emptyGeoJson,
        totalBytesOnDisk: 2048,
      );

      final decoded = jsonDecode(
        builder.buildStyleJson(catalog, state),
      ) as Map<String, Object?>;
      final sources = decoded['sources']! as Map<String, Object?>;
      final extentSource =
          sources[MapStyleBuilder.extentSourceId]! as Map<String, Object?>;

      expect(extentSource['type'], 'vector');
      expect(
        extentSource['url'],
        'pmtiles://file:///tmp/offline_packs/sundarbans_extent.pmtiles',
      );

      final layers = (decoded['layers']! as List<Object?>)
          .cast<Map<String, Object?>>();
      final extentFill = layers.firstWhere(
        (layer) => layer['id'] == MapStyleBuilder.extentFillLayerId,
      );
      expect(extentFill['source-layer'], 'mangrove_extent');

      final changeLayer = layers.firstWhere(
        (layer) => layer['id'] == MapStyleBuilder.changeFillLayerId,
      );
      expect(
        (changeLayer['layout']! as Map<String, Object?>)['visibility'],
        'visible',
      );
    },
  );

  test('builds raster PMTiles source and raster layer when Portolan raster asset is online', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final state = container.read(mapStateProvider);
    const localCatalog = LocalDataCatalog(
      storageDirectoryPath: '/tmp/offline_packs',
      pmtilesSourceLayer: 'mangrove_extent',
      basemapGeoJson: emptyGeoJson,
      extentGeoJson: emptyGeoJson,
      changeGeoJson: emptyGeoJson,
      alertsGeoJson: emptyGeoJson,
      totalBytesOnDisk: 1024,
    );
    const portolan = PortolanCatalog(
      catalogUrl: 'https://gmw-sdi.s3.amazonaws.com/catalog.json',
      title: 'GMW S3',
      portolanVersion: '0.3.0',
      updatedAt: '2026-12-16T00:00:00Z',
      layers: {
        GmwLayerId.monthlyMosaics: PortolanLayerAsset(
          layerId: GmwLayerId.monthlyMosaics,
          title: 'Monthly Satellite Mosaics',
          tileType: PortolanTileType.raster,
          pmtilesUrl:
              'https://gmw-sdi.s3.amazonaws.com/layers/mosaics/planet.pmtiles',
          updatedAt: '2026-12-16T00:00:00Z',
          estimatedMbPerAoi: 28,
        ),
      },
    );

    final decoded = jsonDecode(
      builder.buildStyleJson(
        localCatalog,
        state,
        portolanCatalog: portolan,
        connectivity: ConnectivityStatus.online,
      ),
    ) as Map<String, Object?>;

    final sources = decoded['sources']! as Map<String, Object?>;
    final mosaicsSource =
        sources[MapStyleBuilder.mosaicsSourceId]! as Map<String, Object?>;
    expect(mosaicsSource['type'], 'raster');
    expect(
      mosaicsSource['url'],
      'pmtiles://https://gmw-sdi.s3.amazonaws.com/layers/mosaics/planet.pmtiles',
    );

    final layers = (decoded['layers']! as List<Object?>)
        .cast<Map<String, Object?>>();
    final mosaicsLayer = layers.firstWhere(
      (layer) => layer['id'] == MapStyleBuilder.mosaicsOverlayLayerId,
    );
    expect(mosaicsLayer['type'], 'raster');
  });

  test('uses months_since_alert step expression, switches extent year, and toggles online basemap', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    container
        .read(mapStateProvider.notifier)
        .setLayerPrimaryPeriod(GmwLayerId.mangroveExtent, '2020');
    final state = container.read(mapStateProvider);

    const localCatalog = LocalDataCatalog(
      storageDirectoryPath: '/tmp/offline_packs',
      pmtilesSourceLayer: 'mangrove_extent',
      basemapGeoJson: emptyGeoJson,
      extentGeoJson: emptyGeoJson,
      changeGeoJson: emptyGeoJson,
      alertsGeoJson: emptyGeoJson,
      totalBytesOnDisk: 1024,
    );
    const portolan = PortolanCatalog(
      catalogUrl: 'https://gmw-portolan-sdi.s3.us-west-2.amazonaws.com/PortolanData/catalog.json',
      title: 'GMW S3',
      portolanVersion: '0.3.0',
      updatedAt: '2026-12-16T00:00:00Z',
      layers: {
        GmwLayerId.mangroveExtent: PortolanLayerAsset(
          layerId: GmwLayerId.mangroveExtent,
          title: 'Mangrove Extent',
          tileType: PortolanTileType.vector,
          pmtilesUrl: 'https://gmw-portolan-sdi.s3.us-west-2.amazonaws.com/PortolanData/gmw-v4112/year=2025/gmw_v4112_2025_mng_ext_vec.pmtiles',
          sourceLayer: 'gmw_v4112_2025_mng_ext_vec',
          updatedAt: '2026-12-16T00:00:00Z',
          estimatedMbPerAoi: 42,
          yearlyPmtilesUrls: {
            2020: 'https://gmw-portolan-sdi.s3.us-west-2.amazonaws.com/PortolanData/gmw-v4112/year=2020/gmw_v4112_2020_mng_ext_vec.pmtiles',
            2025: 'https://gmw-portolan-sdi.s3.us-west-2.amazonaws.com/PortolanData/gmw-v4112/year=2025/gmw_v4112_2025_mng_ext_vec.pmtiles',
          },
          yearlySourceLayers: {
            2020: 'gmw_v4112_2020_mng_ext_vec',
            2025: 'gmw_v4112_2025_mng_ext_vec',
          },
        ),
        GmwLayerId.deforestationAlerts: PortolanLayerAsset(
          layerId: GmwLayerId.deforestationAlerts,
          title: 'Deforestation Alerts',
          tileType: PortolanTileType.vector,
          pmtilesUrl: 'https://gmw-portolan-sdi.s3.us-west-2.amazonaws.com/PortolanData/gmw-disturbance-alerts/gmw_disturbance_alerts.pmtiles',
          sourceLayer: 'gmw_disturbance_alerts',
          updatedAt: '2026-12-16T00:00:00Z',
          estimatedMbPerAoi: 6,
        ),
      },
    );

    final onlineDecoded = jsonDecode(
      builder.buildStyleJson(
        localCatalog,
        state,
        portolanCatalog: portolan,
        connectivity: ConnectivityStatus.online,
      ),
    ) as Map<String, Object?>;
    final onlineSources = onlineDecoded['sources']! as Map<String, Object?>;
    expect(
      onlineSources.containsKey(MapStyleBuilder.onlineBasemapSourceId),
      isTrue,
    );
    final extentSource =
        onlineSources[MapStyleBuilder.extentSourceId]! as Map<String, Object?>;
    expect(
      extentSource['url'],
      'pmtiles://https://gmw-portolan-sdi.s3.us-west-2.amazonaws.com/PortolanData/gmw-v4112/year=2020/gmw_v4112_2020_mng_ext_vec.pmtiles',
    );

    final onlineLayers = (onlineDecoded['layers']! as List<Object?>)
        .cast<Map<String, Object?>>();
    final extentFill = onlineLayers.firstWhere(
      (l) => l['id'] == MapStyleBuilder.extentFillLayerId,
    );
    expect(extentFill['source-layer'], 'gmw_v4112_2020_mng_ext_vec');

    final alertsLayer = onlineLayers.firstWhere(
      (l) => l['id'] == MapStyleBuilder.alertsCircleLayerId,
    );
    expect(alertsLayer['source-layer'], 'gmw_disturbance_alerts');
    final alertsColor =
        (alertsLayer['paint']! as Map<String, Object?>)['circle-color']!
            as List<Object?>;
    expect(alertsColor[0], 'step');
    expect(alertsColor[1], ['get', 'months_since_alert']);

    // Offline must omit the online raster basemap completely.
    final offlineDecoded = jsonDecode(
      builder.buildStyleJson(
        localCatalog,
        state,
        portolanCatalog: portolan,
        connectivity: ConnectivityStatus.offline,
      ),
    ) as Map<String, Object?>;
    final offlineSources = offlineDecoded['sources']! as Map<String, Object?>;
    expect(
      offlineSources.containsKey(MapStyleBuilder.onlineBasemapSourceId),
      isFalse,
    );
  });

  test('enforces Start Date <= End Date on Deforestation Alerts, syncs STAC bounds, and filters vector alerts', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final notifier = container.read(mapStateProvider.notifier);
    var alerts = container
        .read(mapStateProvider)
        .layer(GmwLayerId.deforestationAlerts);
    expect(alerts.primaryPeriodTitle, 'Start Date');
    expect(alerts.secondaryPeriodTitle, 'End Date');
    expect(alerts.primaryPeriodValue, 'Jan 2020');
    expect(alerts.secondaryPeriodValue, 'Oct 2026');
    expect(alerts.availablePrimaryPeriods.first, 'Oct 2026');
    expect(alerts.availablePrimaryPeriods.last, 'Jan 2020');

    // Dynamically sync from live STAC temporal extent (Jan 2019 – Nov 2026).
    notifier.syncAlertTemporalBounds(
      minMonth: const MonthYear(2019, 1),
      maxMonth: const MonthYear(2026, 11),
    );
    alerts = container
        .read(mapStateProvider)
        .layer(GmwLayerId.deforestationAlerts);
    expect(alerts.primaryPeriodValue, 'Jan 2019');
    expect(alerts.secondaryPeriodValue, 'Nov 2026');
    expect(alerts.availablePrimaryPeriods.first, 'Nov 2026');
    expect(alerts.availablePrimaryPeriods.last, 'Jan 2019');

    // Moving Start Date past End Date automatically clamps End Date up.
    notifier.setLayerSecondaryPeriod(
      GmwLayerId.deforestationAlerts,
      'Jun 2024',
    );
    notifier.setLayerPrimaryPeriod(GmwLayerId.deforestationAlerts, 'Jan 2026');
    alerts = container
        .read(mapStateProvider)
        .layer(GmwLayerId.deforestationAlerts);
    expect(alerts.primaryPeriodValue, 'Jan 2026');
    expect(alerts.secondaryPeriodValue, 'Jan 2026');

    // Attempting to pick an End Date before Start Date is clamped to Start Date.
    notifier.setLayerSecondaryPeriod(
      GmwLayerId.deforestationAlerts,
      'Mar 2022',
    );
    alerts = container
        .read(mapStateProvider)
        .layer(GmwLayerId.deforestationAlerts);
    expect(alerts.secondaryPeriodValue, 'Jan 2026');

    // Narrowed range attaches a months_since_alert filter on vector PMTiles.
    notifier.setLayerSecondaryPeriod(
      GmwLayerId.deforestationAlerts,
      'Oct 2026',
    );
    const localCatalog = LocalDataCatalog(
      storageDirectoryPath: '/tmp/offline_packs',
      pmtilesSourceLayer: 'mangrove_extent',
      basemapGeoJson: emptyGeoJson,
      extentGeoJson: emptyGeoJson,
      changeGeoJson: emptyGeoJson,
      alertsGeoJson: emptyGeoJson,
      totalBytesOnDisk: 1024,
    );
    const portolan = PortolanCatalog(
      catalogUrl: 'https://gmw-portolan-sdi.s3.us-west-2.amazonaws.com/PortolanData/catalog.json',
      title: 'GMW S3',
      portolanVersion: '0.3.0',
      updatedAt: '2026-12-16T00:00:00Z',
      layers: {
        GmwLayerId.deforestationAlerts: PortolanLayerAsset(
          layerId: GmwLayerId.deforestationAlerts,
          title: 'Deforestation Alerts',
          tileType: PortolanTileType.vector,
          pmtilesUrl: 'https://gmw-portolan-sdi.s3.us-west-2.amazonaws.com/PortolanData/gmw-disturbance-alerts/gmw_disturbance_alerts.pmtiles',
          sourceLayer: 'gmw_disturbance_alerts',
          temporalStart: '2019-01-30T23:00:00Z',
          temporalEnd: '2026-11-30T00:00:00Z',
          updatedAt: '2026-12-16T00:00:00Z',
          estimatedMbPerAoi: 6,
        ),
      },
    );

    final narrowedStyle = jsonDecode(
      builder.buildStyleJson(
        localCatalog,
        container.read(mapStateProvider),
        portolanCatalog: portolan,
        connectivity: ConnectivityStatus.online,
      ),
    ) as Map<String, Object?>;
    final narrowedAlerts = (narrowedStyle['layers']! as List<Object?>)
        .cast<Map<String, Object?>>()
        .firstWhere((l) => l['id'] == MapStyleBuilder.alertsCircleLayerId);
    expect(narrowedAlerts['filter'], [
      'all',
      [
        '>=',
        ['get', 'months_since_alert'],
        1,
      ],
      [
        '<=',
        ['get', 'months_since_alert'],
        10,
      ],
    ]);

    // Full range omits filter.
    notifier.setLayerPrimaryPeriod(GmwLayerId.deforestationAlerts, 'Jan 2019');
    notifier.setLayerSecondaryPeriod(
      GmwLayerId.deforestationAlerts,
      'Nov 2026',
    );
    final fullStyle = jsonDecode(
      builder.buildStyleJson(
        localCatalog,
        container.read(mapStateProvider),
        portolanCatalog: portolan,
        connectivity: ConnectivityStatus.online,
      ),
    ) as Map<String, Object?>;
    final fullAlerts = (fullStyle['layers']! as List<Object?>)
        .cast<Map<String, Object?>>()
        .firstWhere((l) => l['id'] == MapStyleBuilder.alertsCircleLayerId);
    expect(fullAlerts.containsKey('filter'), isFalse);
  });

  test('streams requested extent year online even when a local 2025 offline pack exists, and falls back to local pack offline', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    container
        .read(mapStateProvider.notifier)
        .setLayerPrimaryPeriod(GmwLayerId.mangroveExtent, '1985');
    final state = container.read(mapStateProvider);

    const localCatalog = LocalDataCatalog(
      storageDirectoryPath: '/tmp/offline_packs',
      pmtilesSourceLayer: 'mangrove_extent',
      basemapGeoJson: emptyGeoJson,
      extentGeoJson: emptyGeoJson,
      changeGeoJson: emptyGeoJson,
      alertsGeoJson: emptyGeoJson,
      totalBytesOnDisk: 1024,
    );
    const portolan = PortolanCatalog(
      catalogUrl: 'https://gmw-portolan-sdi.s3.us-west-2.amazonaws.com/PortolanData/catalog.json',
      title: 'GMW S3',
      portolanVersion: '0.3.0',
      updatedAt: '2026-12-16T00:00:00Z',
      layers: {
        GmwLayerId.mangroveExtent: PortolanLayerAsset(
          layerId: GmwLayerId.mangroveExtent,
          title: 'Mangrove Extent',
          tileType: PortolanTileType.vector,
          pmtilesUrl: 'https://gmw-portolan-sdi.s3.us-west-2.amazonaws.com/PortolanData/gmw-v4112/year=2025/gmw_v4112_2025_mng_ext_vec.pmtiles',
          sourceLayer: 'gmw_v4112_2025_mng_ext_vec',
          updatedAt: '2026-12-16T00:00:00Z',
          estimatedMbPerAoi: 42,
          yearlyPmtilesUrls: {
            1985: 'https://gmw-portolan-sdi.s3.us-west-2.amazonaws.com/PortolanData/gmw-v4112/year=1985/gmw_v4112_1985_mng_ext_vec.pmtiles',
            2025: 'https://gmw-portolan-sdi.s3.us-west-2.amazonaws.com/PortolanData/gmw-v4112/year=2025/gmw_v4112_2025_mng_ext_vec.pmtiles',
          },
          yearlySourceLayers: {
            1985: 'gmw_v4112_1985_mng_ext_vec',
            2025: 'gmw_v4112_2025_mng_ext_vec',
          },
        ),
      },
    );
    const localPack = {
      GmwLayerId.mangroveExtent:
          'pmtiles://file:///tmp/offline_packs/pack_bgd/mangroveExtent.pmtiles',
    };

    // Online: must stream 1985 from remote global S3, NOT the local 2025 pack.
    final onlineDecoded = jsonDecode(
      builder.buildStyleJson(
        localCatalog,
        state,
        portolanCatalog: portolan,
        localPackPmTiles: localPack,
        connectivity: ConnectivityStatus.online,
      ),
    ) as Map<String, Object?>;
    final onlineExtentSource =
        (onlineDecoded['sources']!
                as Map<String, Object?>)[MapStyleBuilder.extentSourceId]!
            as Map<String, Object?>;
    expect(
      onlineExtentSource['url'],
      'pmtiles://https://gmw-portolan-sdi.s3.us-west-2.amazonaws.com/PortolanData/gmw-v4112/year=1985/gmw_v4112_1985_mng_ext_vec.pmtiles',
    );
    final onlineExtentLayer = (onlineDecoded['layers']! as List<Object?>)
        .cast<Map<String, Object?>>()
        .firstWhere((l) => l['id'] == MapStyleBuilder.extentFillLayerId);
    expect(onlineExtentLayer['source-layer'], 'gmw_v4112_1985_mng_ext_vec');

    // Offline: must use local 2025 pack with its actual 2025 source-layer.
    final offlineDecoded = jsonDecode(
      builder.buildStyleJson(
        localCatalog,
        state,
        portolanCatalog: portolan,
        localPackPmTiles: localPack,
        connectivity: ConnectivityStatus.offline,
      ),
    ) as Map<String, Object?>;
    final offlineExtentSource =
        (offlineDecoded['sources']!
                as Map<String, Object?>)[MapStyleBuilder.extentSourceId]!
            as Map<String, Object?>;
    expect(
      offlineExtentSource['url'],
      'pmtiles://file:///tmp/offline_packs/pack_bgd/mangroveExtent.pmtiles',
    );
    final offlineExtentLayer = (offlineDecoded['layers']! as List<Object?>)
        .cast<Map<String, Object?>>()
        .firstWhere((l) => l['id'] == MapStyleBuilder.extentFillLayerId);
    expect(offlineExtentLayer['source-layer'], 'gmw_v4112_2025_mng_ext_vec');
  });

  test('renders 100% opacity as 1.0 and 0% opacity as 0.0 for vector fill layers, and supports reorderLayer', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final notifier = container.read(mapStateProvider.notifier);
    notifier.setLayerOpacity(GmwLayerId.mangroveExtent, 1.0);
    notifier.setLayerOpacity(GmwLayerId.mangroveChange, 0.0);

    final initialOrder = List<GmwLayerId>.from(
      container.read(mapStateProvider).layerOrder,
    );
    // Drag first item (index 0) to index 2 (onReorderItem passes final target index).
    notifier.reorderLayer(0, 2);
    final reordered = container.read(mapStateProvider).layerOrder;
    expect(reordered[2], initialOrder[0]);
    expect(reordered[0], initialOrder[1]);

    const localCatalog = LocalDataCatalog(
      storageDirectoryPath: '/tmp/offline_packs',
      pmtilesSourceLayer: 'mangrove_extent',
      basemapGeoJson: emptyGeoJson,
      extentGeoJson: emptyGeoJson,
      changeGeoJson: emptyGeoJson,
      alertsGeoJson: emptyGeoJson,
      totalBytesOnDisk: 1024,
    );

    final decoded = jsonDecode(
      builder.buildStyleJson(localCatalog, container.read(mapStateProvider)),
    ) as Map<String, Object?>;
    final layers = (decoded['layers']! as List<Object?>)
        .cast<Map<String, Object?>>();

    final extentFill = layers.firstWhere(
      (l) => l['id'] == MapStyleBuilder.extentFillLayerId,
    );
    expect((extentFill['paint']! as Map<String, Object?>)['fill-opacity'], 1.0);

    final changeFill = layers.firstWhere(
      (l) => l['id'] == MapStyleBuilder.changeFillLayerId,
    );
    expect((changeFill['paint']! as Map<String, Object?>)['fill-opacity'], 0.0);
  });

  test('resolves per-year local PMTiles offline and falls back cleanly for un-downloaded years', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    const localCatalog = LocalDataCatalog(
      storageDirectoryPath: '/tmp/offline_packs',
      pmtilesSourceLayer: 'mangrove_extent',
      basemapGeoJson: emptyGeoJson,
      extentGeoJson: emptyGeoJson,
      changeGeoJson: emptyGeoJson,
      alertsGeoJson: emptyGeoJson,
      totalBytesOnDisk: 1024,
    );

    const offlineSources = ResolvedOfflineSources(
      extentByYear: {
        2006: LocalPmTilesSource(
          uri: 'pmtiles://file:///tmp/offline_packs/country_BGD/extent_2006.pmtiles',
          sourceLayer: 'gmw_v4112_2006_mng_ext_vec',
        ),
        2025: LocalPmTilesSource(
          uri: 'pmtiles://file:///tmp/offline_packs/country_BGD/extent_2025.pmtiles',
          sourceLayer: 'gmw_v4112_2025_mng_ext_vec',
        ),
      },
      layers: {
        GmwLayerId.deforestationAlerts: LocalPmTilesSource(
          uri: 'pmtiles://file:///tmp/offline_packs/country_BGD/deforestationAlerts.pmtiles',
          sourceLayer: 'gmw_disturbance_alerts',
        ),
      },
    );

    // 1. Select 2006 offline -> resolves extent_2006.pmtiles & its source-layer.
    container
        .read(mapStateProvider.notifier)
        .setLayerPrimaryPeriod(GmwLayerId.mangroveExtent, '2006');
    final decoded2006 = jsonDecode(
      builder.buildStyleJson(
        localCatalog,
        container.read(mapStateProvider),
        offlineSources: offlineSources,
        connectivity: ConnectivityStatus.offline,
      ),
    ) as Map<String, Object?>;
    final src2006 =
        (decoded2006['sources']!
                as Map<String, Object?>)[MapStyleBuilder.extentSourceId]!
            as Map<String, Object?>;
    expect(
      src2006['url'],
      'pmtiles://file:///tmp/offline_packs/country_BGD/extent_2006.pmtiles',
    );
    final fill2006 = (decoded2006['layers']! as List<Object?>)
        .cast<Map<String, Object?>>()
        .firstWhere((l) => l['id'] == MapStyleBuilder.extentFillLayerId);
    expect(fill2006['source-layer'], 'gmw_v4112_2006_mng_ext_vec');

    // 2. Select 2025 offline -> resolves extent_2025.pmtiles & its source-layer.
    container
        .read(mapStateProvider.notifier)
        .setLayerPrimaryPeriod(GmwLayerId.mangroveExtent, '2025 (Latest)');
    final decoded2025 = jsonDecode(
      builder.buildStyleJson(
        localCatalog,
        container.read(mapStateProvider),
        offlineSources: offlineSources,
        connectivity: ConnectivityStatus.offline,
      ),
    ) as Map<String, Object?>;
    final src2025 =
        (decoded2025['sources']!
                as Map<String, Object?>)[MapStyleBuilder.extentSourceId]!
            as Map<String, Object?>;
    expect(
      src2025['url'],
      'pmtiles://file:///tmp/offline_packs/country_BGD/extent_2025.pmtiles',
    );
    final fill2025 = (decoded2025['layers']! as List<Object?>)
        .cast<Map<String, Object?>>()
        .firstWhere((l) => l['id'] == MapStyleBuilder.extentFillLayerId);
    expect(fill2025['source-layer'], 'gmw_v4112_2025_mng_ext_vec');

    // 3. Select un-downloaded year 1990 offline -> falls back cleanly to GeoJSON.
    container
        .read(mapStateProvider.notifier)
        .setLayerPrimaryPeriod(GmwLayerId.mangroveExtent, '1990');
    final decoded1990 = jsonDecode(
      builder.buildStyleJson(
        localCatalog,
        container.read(mapStateProvider),
        offlineSources: offlineSources,
        connectivity: ConnectivityStatus.offline,
      ),
    ) as Map<String, Object?>;
    final src1990 =
        (decoded1990['sources']!
                as Map<String, Object?>)[MapStyleBuilder.extentSourceId]!
            as Map<String, Object?>;
    expect(src1990['type'], 'geojson');
  });

  test('renders offline cached satellite basemap beneath overlays when offline, and uses ESRI Gray online basemaps', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    const localCatalog = LocalDataCatalog(
      storageDirectoryPath: '/tmp/offline_packs',
      pmtilesSourceLayer: 'mangrove_extent',
      basemapGeoJson: emptyGeoJson,
      extentGeoJson: emptyGeoJson,
      changeGeoJson: emptyGeoJson,
      alertsGeoJson: emptyGeoJson,
      totalBytesOnDisk: 1024,
    );

    const offlineSources = ResolvedOfflineSources(
      basemap: LocalPmTilesSource(
        uri: 'pmtiles://file:///tmp/offline_packs/country_GNB/basemap_satellite.pmtiles',
      ),
    );

    // Offline with cached basemap -> includes offline raster basemap beneath overlays.
    final offlineDecoded = jsonDecode(
      builder.buildStyleJson(
        localCatalog,
        container.read(mapStateProvider),
        offlineSources: offlineSources,
        connectivity: ConnectivityStatus.offline,
      ),
    ) as Map<String, Object?>;
    final offlineMapSources =
        offlineDecoded['sources']! as Map<String, Object?>;
    expect(
      offlineMapSources.containsKey(MapStyleBuilder.offlineBasemapSourceId),
      isTrue,
    );
    expect(
      offlineMapSources.containsKey(MapStyleBuilder.onlineBasemapSourceId),
      isFalse,
    );
    final offlineLayers = (offlineDecoded['layers']! as List<Object?>)
        .cast<Map<String, Object?>>();
    final basemapIdx = offlineLayers.indexWhere(
      (l) => l['id'] == MapStyleBuilder.offlineBasemapLayerId,
    );
    final extentIdx = offlineLayers.indexWhere(
      (l) => l['id'] == MapStyleBuilder.extentFillLayerId,
    );
    expect(basemapIdx, greaterThanOrEqualTo(0));
    expect(basemapIdx, lessThan(extentIdx));

    // Online Light basemap -> uses non-watermarked ESRI Light Gray Canvas.
    container.read(mapStateProvider.notifier).setBasemap(BasemapMode.light);
    final onlineLight = jsonDecode(
      builder.buildStyleJson(
        localCatalog,
        container.read(mapStateProvider),
        offlineSources: offlineSources,
        connectivity: ConnectivityStatus.online,
      ),
    ) as Map<String, Object?>;
    final lightSrc =
        (onlineLight['sources']!
                as Map<String, Object?>)[MapStyleBuilder.onlineBasemapSourceId]!
            as Map<String, Object?>;
    expect(
      (lightSrc['tiles']! as List<Object?>).first,
      contains('World_Light_Gray_Base'),
    );
  });

  test('builds raster PMTiles layers with nearest resampling for yearsSinceLoss, mangroveAge2025, and hue-shifted tidalMarshes (online & offline)', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    const localCatalog = LocalDataCatalog(
      storageDirectoryPath: '/tmp/offline_packs',
      pmtilesSourceLayer: 'mangrove_extent',
      basemapGeoJson: emptyGeoJson,
      extentGeoJson: emptyGeoJson,
      changeGeoJson: emptyGeoJson,
      alertsGeoJson: emptyGeoJson,
      totalBytesOnDisk: 1024,
    );

    const remoteCatalog = PortolanCatalog(
      catalogUrl: 'https://example.org/PortolanData/catalog.json',
      title: 'GMW',
      portolanVersion: '0.3.0',
      updatedAt: '2026-12-18T00:00:00Z',
      layers: {
        GmwLayerId.tidalMarshes: PortolanLayerAsset(
          layerId: GmwLayerId.tidalMarshes,
          title: 'Tidal Marshes',
          tileType: PortolanTileType.raster,
          pmtilesUrl: 'https://example.org/marshes.pmtiles',
          updatedAt: '2026-12-18T00:00:00Z',
          estimatedMbPerAoi: 16,
        ),
      },
    );

    container
        .read(mapStateProvider.notifier)
        .toggleLayer(GmwLayerId.tidalMarshes);

    final onlineStyle = jsonDecode(
      builder.buildStyleJson(
        localCatalog,
        container.read(mapStateProvider),
        portolanCatalog: remoteCatalog,
        connectivity: ConnectivityStatus.online,
      ),
    ) as Map<String, Object?>;

    final sources = onlineStyle['sources']! as Map<String, Object?>;
    expect(
      (sources[MapStyleBuilder.tidalMarshesSourceId]!
          as Map<String, Object?>)['url'],
      'pmtiles://https://example.org/marshes.pmtiles',
    );

    final layers = (onlineStyle['layers']! as List<Object?>)
        .cast<Map<String, Object?>>();
    final marshLayer = layers.firstWhere(
      (l) => l['id'] == MapStyleBuilder.tidalMarshesLayerId,
    );

    expect(marshLayer['type'], 'raster');
    final marshPaint = marshLayer['paint']! as Map<String, Object?>;
    expect(marshPaint['raster-resampling'], 'nearest');
    expect(marshPaint['raster-hue-rotate'], 304.0);
    expect(marshPaint['raster-saturation'], 0.0);
    expect(marshPaint['raster-brightness-min'], 0.2);
    expect(marshPaint['raster-brightness-max'], 1.0);

    // Offline without remote catalog: local raster packs still resolve as raster!
    const offlineRasterSources = ResolvedOfflineSources(
      layers: {
        GmwLayerId.tidalMarshes: LocalPmTilesSource(
          uri: 'pmtiles://file:///tmp/offline_packs/country_BGD/tidalMarshes.pmtiles',
        ),
      },
    );
    final offlineStyle = jsonDecode(
      builder.buildStyleJson(
        localCatalog,
        container.read(mapStateProvider),
        offlineSources: offlineRasterSources,
        connectivity: ConnectivityStatus.offline,
      ),
    ) as Map<String, Object?>;
    final offlineSourcesMap = offlineStyle['sources']! as Map<String, Object?>;
    expect(
      (offlineSourcesMap[MapStyleBuilder.tidalMarshesSourceId]!
          as Map<String, Object?>)['type'],
      'raster',
    );
  });

  test('uses Mapbox Satellite online when token is configured, and falls back to EOX 2025 when token is absent', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    const localCatalog = LocalDataCatalog(
      storageDirectoryPath: '/tmp/offline_packs',
      pmtilesSourceLayer: 'mangrove_extent',
      basemapGeoJson: emptyGeoJson,
      extentGeoJson: emptyGeoJson,
      changeGeoJson: emptyGeoJson,
      alertsGeoJson: emptyGeoJson,
      totalBytesOnDisk: 1024,
    );

    const mapboxBuilder = MapStyleBuilder(
      basemapConfig: BasemapConfig(
        mapboxAccessToken: 'pk.test_token_123',
        mapboxSatelliteStyle: 'mapbox://styles/mapbox/satellite-streets-v12',
      ),
    );
    final withToken = jsonDecode(
      mapboxBuilder.buildStyleJson(
        localCatalog,
        container.read(mapStateProvider),
        connectivity: ConnectivityStatus.online,
      ),
    ) as Map<String, Object?>;
    final mapboxSrc =
        (withToken['sources']!
                as Map<String, Object?>)[MapStyleBuilder.onlineBasemapSourceId]!
            as Map<String, Object?>;
    expect(
      (mapboxSrc['tiles']! as List<Object?>).first,
      'https://api.mapbox.com/styles/v1/mapbox/satellite-streets-v12/tiles/256/{z}/{x}/{y}@2x?access_token=pk.test_token_123',
    );

    const noTokenBuilder = MapStyleBuilder(basemapConfig: BasemapConfig());
    final withoutToken = jsonDecode(
      noTokenBuilder.buildStyleJson(
        localCatalog,
        container.read(mapStateProvider),
        connectivity: ConnectivityStatus.online,
      ),
    ) as Map<String, Object?>;
    final eoxSrc =
        (withoutToken['sources']!
                as Map<String, Object?>)[MapStyleBuilder.onlineBasemapSourceId]!
            as Map<String, Object?>;
    expect(
      (eoxSrc['tiles']! as List<Object?>).first,
      contains('s2cloudless-2025_3857'),
    );
  });

  test('renders Protomaps white & black vector basemaps online and offline beneath GMW overlays', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final sampleWhite = jsonEncode({
      'version': 8,
      'glyphs': 'https://example.org/fonts/{fontstack}/{range}.pbf',
      'sprite': 'https://example.org/sprites/v4/white',
      'layers': [
        {
          'id': 'background',
          'type': 'background',
          'paint': {'background-color': '#ffffff'},
        },
        {
          'id': 'water',
          'type': 'fill',
          'source': 'protomaps',
          'source-layer': 'water',
          'paint': {'fill-color': '#e0e0e0'},
        },
      ],
    });
    final sampleBlack = jsonEncode({
      'version': 8,
      'glyphs': 'https://example.org/fonts/{fontstack}/{range}.pbf',
      'sprite': 'https://example.org/sprites/v4/black',
      'layers': [
        {
          'id': 'background',
          'type': 'background',
          'paint': {'background-color': '#000000'},
        },
      ],
    });

    final localCatalog = LocalDataCatalog(
      storageDirectoryPath: '/tmp/offline_packs',
      pmtilesSourceLayer: 'mangrove_extent',
      basemapGeoJson: emptyGeoJson,
      extentGeoJson: emptyGeoJson,
      changeGeoJson: emptyGeoJson,
      alertsGeoJson: emptyGeoJson,
      protomapsWhiteStyleJson: sampleWhite,
      protomapsBlackStyleJson: sampleBlack,
      totalBytesOnDisk: 1024,
    );

    const remoteCatalog = PortolanCatalog(
      catalogUrl: 'https://example.org/PortolanData/catalog.json',
      title: 'GMW',
      portolanVersion: '0.3.0',
      updatedAt: '2026-12-18T00:00:00Z',
      layers: {},
      basemapAsset: PortolanBasemapAsset(
        pmtilesUrl: 'https://example.org/protomaps_basemap_z13.pmtiles',
        updatedAt: '2026-12-18T00:00:00Z',
      ),
    );

    // 1. Light mode online -> Protomaps White vector PMTiles beneath GMW overlays.
    container.read(mapStateProvider.notifier).setBasemap(BasemapMode.light);
    final onlineLight = jsonDecode(
      builder.buildStyleJson(
        localCatalog,
        container.read(mapStateProvider),
        portolanCatalog: remoteCatalog,
        connectivity: ConnectivityStatus.online,
      ),
    ) as Map<String, Object?>;
    expect(
      onlineLight['glyphs'],
      'https://example.org/fonts/{fontstack}/{range}.pbf',
    );
    expect(onlineLight['sprite'], 'https://example.org/sprites/v4/white');
    final onlineSources = onlineLight['sources']! as Map<String, Object?>;
    final protoSrc =
        onlineSources[MapStyleBuilder.protomapsSourceId]!
            as Map<String, Object?>;
    expect(protoSrc['type'], 'vector');
    expect(
      protoSrc['url'],
      'pmtiles://https://example.org/protomaps_basemap_z13.pmtiles',
    );
    final lightLayers = (onlineLight['layers']! as List<Object?>)
        .cast<Map<String, Object?>>();
    final waterIdx = lightLayers.indexWhere((l) => l['id'] == 'water');
    final extentIdx = lightLayers.indexWhere(
      (l) => l['id'] == MapStyleBuilder.extentFillLayerId,
    );
    expect(waterIdx, greaterThanOrEqualTo(0));
    expect(waterIdx, lessThan(extentIdx));

    // 2. Dark mode offline with cached basemap_vector.pmtiles -> uses local file URI.
    container.read(mapStateProvider.notifier).setBasemap(BasemapMode.dark);
    const offlineVec = ResolvedOfflineSources(
      vectorBasemap: LocalPmTilesSource(
        uri: 'pmtiles://file:///tmp/offline_packs/country_BGD/basemap_vector.pmtiles',
      ),
    );
    final offlineDark = jsonDecode(
      builder.buildStyleJson(
        localCatalog,
        container.read(mapStateProvider),
        offlineSources: offlineVec,
        connectivity: ConnectivityStatus.offline,
      ),
    ) as Map<String, Object?>;
    expect(offlineDark['sprite'], 'https://example.org/sprites/v4/black');
    final offlineProtoSrc =
        (offlineDark['sources']!
                as Map<String, Object?>)[MapStyleBuilder.protomapsSourceId]!
            as Map<String, Object?>;
    expect(
      offlineProtoSrc['url'],
      'pmtiles://file:///tmp/offline_packs/country_BGD/basemap_vector.pmtiles',
    );
  });

  test('renders live Planet TFO monthly mosaic tiles when online with API key and updates when month changes', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    const localCatalog = LocalDataCatalog(
      storageDirectoryPath: '/tmp/offline_packs',
      pmtilesSourceLayer: 'mangrove_extent',
      basemapGeoJson: emptyGeoJson,
      extentGeoJson: emptyGeoJson,
      changeGeoJson: emptyGeoJson,
      alertsGeoJson: emptyGeoJson,
      totalBytesOnDisk: 1024,
    );

    const planetMosaics = [
      PlanetTfoMosaic(
        name: 'planet_medres_visual_2026-11_mosaic',
        label: 'Nov 2026',
        firstAcquired: '2026-11-01T00:00:00.000Z',
        lastAcquired: '2026-12-01T00:00:00.000Z',
      ),
      PlanetTfoMosaic(
        name: 'planet_medres_visual_2026-10_mosaic',
        label: 'Oct 2026',
        firstAcquired: '2026-10-01T00:00:00.000Z',
        lastAcquired: '2026-11-01T00:00:00.000Z',
      ),
    ];

    container.read(mapStateProvider.notifier)
      ..syncAvailableMosaics(planetMosaics)
      ..toggleLayer(GmwLayerId.monthlyMosaics);

    const planetBuilder = MapStyleBuilder(
      basemapConfig: BasemapConfig(planetTfoApiKey: 'PLAK_TEST_KEY'),
    );

    final novStyle = jsonDecode(
      planetBuilder.buildStyleJson(
        localCatalog,
        container.read(mapStateProvider),
        planetMosaics: planetMosaics,
        connectivity: ConnectivityStatus.online,
      ),
    ) as Map<String, Object?>;
    final novSrc =
        (novStyle['sources']!
                as Map<String, Object?>)[MapStyleBuilder.mosaicsSourceId]!
            as Map<String, Object?>;
    expect(novSrc['type'], 'raster');
    expect(
      (novSrc['tiles']! as List<Object?>).first,
      'https://tiles.planet.com/basemaps/v1/planet-tiles/planet_medres_visual_2026-11_mosaic/gmap/{z}/{x}/{y}.png?api_key=PLAK_TEST_KEY',
    );

    // Switch to Oct 2026 -> tile URL updates immediately.
    container
        .read(mapStateProvider.notifier)
        .setLayerPrimaryPeriod(GmwLayerId.monthlyMosaics, 'Oct 2026');
    final octStyle = jsonDecode(
      planetBuilder.buildStyleJson(
        localCatalog,
        container.read(mapStateProvider),
        planetMosaics: planetMosaics,
        connectivity: ConnectivityStatus.online,
      ),
    ) as Map<String, Object?>;
    final octSrc =
        (octStyle['sources']!
                as Map<String, Object?>)[MapStyleBuilder.mosaicsSourceId]!
            as Map<String, Object?>;
    expect(
      (octSrc['tiles']! as List<Object?>).first,
      'https://tiles.planet.com/basemaps/v1/planet-tiles/planet_medres_visual_2026-10_mosaic/gmap/{z}/{x}/{y}.png?api_key=PLAK_TEST_KEY',
    );

    // Offline without local PMTiles -> no fake GeoJSON mosaic overlay emitted.
    final offlineStyle = jsonDecode(
      planetBuilder.buildStyleJson(
        localCatalog,
        container.read(mapStateProvider),
        planetMosaics: planetMosaics,
        connectivity: ConnectivityStatus.offline,
      ),
    ) as Map<String, Object?>;
    final offlineLayers = (offlineStyle['layers']! as List<Object?>)
        .cast<Map<String, Object?>>();
    expect(
      offlineLayers.any(
        (l) => l['id'] == MapStyleBuilder.mosaicsOverlayLayerId,
      ),
      isFalse,
    );
  });

  test('builds dynamic 41-year slice filter & Gain/Loss colors for Mangrove Net Change vector PMTiles', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    const localCatalog = LocalDataCatalog(
      storageDirectoryPath: '/tmp/offline_packs',
      pmtilesSourceLayer: 'mangrove_extent',
      basemapGeoJson: emptyGeoJson,
      extentGeoJson: emptyGeoJson,
      changeGeoJson: emptyGeoJson,
      alertsGeoJson: emptyGeoJson,
      totalBytesOnDisk: 1024,
    );

    const changeCatalog = PortolanCatalog(
      catalogUrl: 'https://gmw-portolan-sdi.s3.us-west-2.amazonaws.com/PortolanData/catalog.json',
      title: 'GMW',
      portolanVersion: '0.3.0',
      updatedAt: '2026-12-19T00:00:00Z',
      layers: {
        GmwLayerId.mangroveChange: PortolanLayerAsset(
          layerId: GmwLayerId.mangroveChange,
          title: 'Mangrove Net Change',
          tileType: PortolanTileType.vector,
          pmtilesUrl: 'https://gmw-portolan-sdi.s3.us-west-2.amazonaws.com/PortolanData/gmw-v4112-change/gmw_v4112_change.pmtiles',
          sourceLayer: 'mangrove_change',
          estimatedMbPerAoi: 20,
          updatedAt: '2026-12-19T00:00:00Z',
        ),
      },
    );

    final notifier = container.read(mapStateProvider.notifier);
    notifier.toggleLayer(GmwLayerId.mangroveChange);
    notifier.setLayerPrimaryPeriod(GmwLayerId.mangroveChange, '1985');
    notifier.setLayerSecondaryPeriod(GmwLayerId.mangroveChange, '2025');

    final style1985 = jsonDecode(
      builder.buildStyleJson(
        localCatalog,
        container.read(mapStateProvider),
        portolanCatalog: changeCatalog,
        connectivity: ConnectivityStatus.online,
      ),
    ) as Map<String, Object?>;
    final changeSrc =
        (style1985['sources']!
                as Map<String, Object?>)[MapStyleBuilder.changeSourceId]!
            as Map<String, Object?>;
    expect(changeSrc['type'], 'vector');
    expect(
      changeSrc['url'],
      'pmtiles://https://gmw-portolan-sdi.s3.us-west-2.amazonaws.com/PortolanData/gmw-v4112-change/gmw_v4112_change.pmtiles',
    );

    final layer1985 = (style1985['layers']! as List<Object?>)
        .cast<Map<String, Object?>>()
        .firstWhere((l) => l['id'] == MapStyleBuilder.changeFillLayerId);
    expect(layer1985['source-layer'], 'mangrove_change');
    expect(layer1985['filter'], [
      '!=',
      [
        'slice',
        ['get', 'm'],
        0,
        1,
      ],
      [
        'slice',
        ['get', 'm'],
        40,
        41,
      ],
    ]);
    expect((layer1985['paint']! as Map<String, Object?>)['fill-color'], [
      'case',
      [
        'all',
        [
          '==',
          [
            'slice',
            ['get', 'm'],
            0,
            1,
          ],
          '0',
        ],
        [
          '==',
          [
            'slice',
            ['get', 'm'],
            40,
            41,
          ],
          '1',
        ],
      ],
      '#A6CB10',
      '#EB6240',
    ]);

    // Switch to 2000 -> 2020 and confirm slice indices update to 15..16 and 35..36.
    notifier.setLayerPrimaryPeriod(GmwLayerId.mangroveChange, '2000');
    notifier.setLayerSecondaryPeriod(GmwLayerId.mangroveChange, '2020');
    final style2000 = jsonDecode(
      builder.buildStyleJson(
        localCatalog,
        container.read(mapStateProvider),
        portolanCatalog: changeCatalog,
        connectivity: ConnectivityStatus.online,
      ),
    ) as Map<String, Object?>;
    final layer2000 = (style2000['layers']! as List<Object?>)
        .cast<Map<String, Object?>>()
        .firstWhere((l) => l['id'] == MapStyleBuilder.changeFillLayerId);
    expect(layer2000['filter'], [
      '!=',
      [
        'slice',
        ['get', 'm'],
        15,
        16,
      ],
      [
        'slice',
        ['get', 'm'],
        35,
        36,
      ],
    ]);
  });

  test('generates year-parameterized EOX Sentinel-2 Cloudless WMTS URLs (2018–2025) with clamping', () {
    expect(BasemapConfig.eoxAvailableYears, [
      '2025',
      '2024',
      '2023',
      '2022',
      '2021',
      '2020',
      '2019',
      '2018',
    ]);
    expect(
      BasemapConfig.eoxSatelliteTileUrl(2025),
      'https://tiles.maps.eox.at/wmts/1.0.0/s2cloudless-2025_3857/default/GoogleMapsCompatible/{z}/{y}/{x}.jpg',
    );
    expect(
      BasemapConfig.eoxSatelliteTileUrl(2018),
      'https://tiles.maps.eox.at/wmts/1.0.0/s2cloudless-2018_3857/default/GoogleMapsCompatible/{z}/{y}/{x}.jpg',
    );
    expect(
      BasemapConfig.eoxSatelliteTileUrl(2015),
      BasemapConfig.eoxSatelliteTileUrl(2018),
    );
    expect(
      BasemapConfig.eoxSatelliteTileUrl(2030),
      BasemapConfig.eoxSatelliteTileUrl(2025),
    );
  });

  test('renders keyless EOX Sentinel-2 Cloudless overlay online, updates on year change, hides during animation, and omits offline', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    const localCatalog = LocalDataCatalog(
      storageDirectoryPath: '/tmp/offline_packs',
      pmtilesSourceLayer: 'mangrove_extent',
      basemapGeoJson: emptyGeoJson,
      extentGeoJson: emptyGeoJson,
      changeGeoJson: emptyGeoJson,
      alertsGeoJson: emptyGeoJson,
      totalBytesOnDisk: 1024,
    );

    const keylessBuilder = MapStyleBuilder(basemapConfig: BasemapConfig());
    final notifier = container.read(mapStateProvider.notifier)
      ..toggleLayer(GmwLayerId.sentinel2Cloudless);

    final style2025 = jsonDecode(
      keylessBuilder.buildStyleJson(
        localCatalog,
        container.read(mapStateProvider),
        connectivity: ConnectivityStatus.online,
      ),
    ) as Map<String, Object?>;
    final src2025 =
        (style2025['sources']!
                as Map<String, Object?>)[MapStyleBuilder.sentinel2SourceId]!
            as Map<String, Object?>;
    expect(src2025['type'], 'raster');
    expect(src2025['maxzoom'], 14);
    expect(
      (src2025['tiles']! as List<Object?>).first,
      BasemapConfig.eoxSatelliteTileUrl(2025),
    );
    final layer2025 = (style2025['layers']! as List<Object?>)
        .cast<Map<String, Object?>>()
        .firstWhere((l) => l['id'] == MapStyleBuilder.sentinel2OverlayLayerId);
    expect(
      (layer2025['layout']! as Map<String, Object?>)['visibility'],
      'visible',
    );

    // Switch year to 2018 -> tile URL updates immediately.
    notifier.setLayerPrimaryPeriod(GmwLayerId.sentinel2Cloudless, '2018');
    final style2018 = jsonDecode(
      keylessBuilder.buildStyleJson(
        localCatalog,
        container.read(mapStateProvider),
        connectivity: ConnectivityStatus.online,
      ),
    ) as Map<String, Object?>;
    final src2018 =
        (style2018['sources']!
                as Map<String, Object?>)[MapStyleBuilder.sentinel2SourceId]!
            as Map<String, Object?>;
    expect(
      (src2018['tiles']! as List<Object?>).first,
      BasemapConfig.eoxSatelliteTileUrl(2018),
    );

    // Hidden while change animation is active.
    final animStyle = jsonDecode(
      keylessBuilder.buildStyleJson(
        localCatalog,
        container.read(mapStateProvider),
        connectivity: ConnectivityStatus.online,
        animation: const ChangeAnimationState(
          isActive: true,
          startYear: 2015,
          endYear: 2025,
          currentYear: 2020,
        ),
      ),
    ) as Map<String, Object?>;
    final animLayer = (animStyle['layers']! as List<Object?>)
        .cast<Map<String, Object?>>()
        .firstWhere((l) => l['id'] == MapStyleBuilder.sentinel2OverlayLayerId);
    expect(
      (animLayer['layout']! as Map<String, Object?>)['visibility'],
      'none',
    );

    // Offline without local PMTiles -> source and layer omitted.
    final offlineStyle = jsonDecode(
      keylessBuilder.buildStyleJson(
        localCatalog,
        container.read(mapStateProvider),
        connectivity: ConnectivityStatus.offline,
      ),
    ) as Map<String, Object?>;
    expect(
      (offlineStyle['sources']! as Map<String, Object?>).containsKey(
        MapStyleBuilder.sentinel2SourceId,
      ),
      isFalse,
    );
    expect(
      (offlineStyle['layers']! as List<Object?>)
          .cast<Map<String, Object?>>()
          .any((l) => l['id'] == MapStyleBuilder.sentinel2OverlayLayerId),
      isFalse,
    );
  });

  test('uses #006A65 for 30m Mangrove Extent, #00C5BD for 10m Mangrove Extent 2020, and Warm Sand #C8A96A for Tidal Marshes', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    const localCatalog = LocalDataCatalog(
      storageDirectoryPath: '/tmp/offline_packs',
      pmtilesSourceLayer: 'mangrove_extent',
      basemapGeoJson: emptyGeoJson,
      extentGeoJson: emptyGeoJson,
      changeGeoJson: emptyGeoJson,
      alertsGeoJson: emptyGeoJson,
      totalBytesOnDisk: 1024,
    );

    final style = jsonDecode(
      builder.buildStyleJson(localCatalog, container.read(mapStateProvider)),
    ) as Map<String, Object?>;
    final layers = (style['layers']! as List<Object?>)
        .cast<Map<String, Object?>>();

    Map<String, Object?> paintOf(String id) =>
        layers.firstWhere((l) => l['id'] == id)['paint']!
            as Map<String, Object?>;

    expect(paintOf(MapStyleBuilder.extentFillLayerId)['fill-color'], '#006A65');
    expect(
      paintOf(MapStyleBuilder.extentOutlineLayerId)['line-color'],
      '#006A65',
    );
    expect(
      paintOf(MapStyleBuilder.extent2020FillLayerId)['fill-color'],
      '#00C5BD',
    );
    expect(
      paintOf(MapStyleBuilder.extent2020OutlineLayerId)['line-color'],
      '#006A65',
    );
    expect(GmwColors.mangroveExtent, const Color(0xFF006A65));
    expect(GmwColors.mangroveExtent2020, const Color(0xFF00C5BD));
    expect(GmwColors.tidalMarsh, const Color(0xFFC8A96A));
  });

  test('in-place static change & alerts filter helpers and MapLayerConfig value equality', () {
    expect(
      MapStyleBuilder.buildStaticChangeFilter(startYear: 2000, endYear: 2020),
      [
        '!=',
        [
          'slice',
          ['get', 'm'],
          15,
          16,
        ],
        [
          'slice',
          ['get', 'm'],
          35,
          36,
        ],
      ],
    );
    expect(
      MapStyleBuilder.buildStaticChangeColorExpression(
        startYear: 2000,
        endYear: 2020,
      ),
      [
        'case',
        [
          'all',
          [
            '==',
            [
              'slice',
              ['get', 'm'],
              15,
              16,
            ],
            '0',
          ],
          [
            '==',
            [
              'slice',
              ['get', 'm'],
              35,
              36,
            ],
            '1',
          ],
        ],
        '#A6CB10',
        '#EB6240',
      ],
    );

    // Full alerts date range produces null filter (no-op clear).
    expect(
      MapStyleBuilder.buildAlertsDateFilter(
        portolanCatalog: null,
        startLabel: 'Jan 2020',
        endLabel: 'Oct 2026',
      ),
      isNull,
    );
    // Narrowed alerts date range produces exact months_since_alert bounds.
    expect(
      MapStyleBuilder.buildAlertsDateFilter(
        portolanCatalog: null,
        startLabel: 'Jan 2026',
        endLabel: 'Sep 2026',
      ),
      [
        'all',
        [
          '>=',
          ['get', 'months_since_alert'],
          1,
        ],
        [
          '<=',
          ['get', 'months_since_alert'],
          9,
        ],
      ],
    );

    const a = MapLayerConfig(
      id: GmwLayerId.mangroveExtent,
      title: 'Mangrove Extent',
      subtitle: 'GMW v4.1.12 1985 - 2025 (30m)',
      enabled: true,
      opacity: 1.0,
      primaryPeriodTitle: 'Year',
      primaryPeriodValue: '2025 (Latest)',
      availablePrimaryPeriods: ['2025 (Latest)', '2024'],
    );
    final b = a.copyWith(opacity: 1.0);
    final c = a.copyWith(opacity: 0.5);
    expect(a, equals(b));
    expect(a.hashCode, equals(b.hashCode));
    expect(a, isNot(equals(c)));
  });

  test('GmwMapCanvas.resolveEffectiveStyleConnectivity preserves loaded online style on offline drop unless active AOI has a downloaded pack', () {
    const emptyOffline = ResolvedOfflineSources();
    const nonEmptyOffline = ResolvedOfflineSources(
      extentByYear: {
        2025: LocalPmTilesSource(
          uri: 'pmtiles://file:///tmp/bgd_extent_2025.pmtiles',
          sourceLayer: 'gmw_v4112_2025',
        ),
      },
    );

    // Cold boot offline stays offline (no remote requests).
    expect(
      GmwMapCanvas.resolveEffectiveStyleConnectivity(
        connectivity: ConnectivityStatus.offline,
        hasLoadedOnlineStyle: false,
        offlineSources: emptyOffline,
        activeAoiHasOfflinePack: false,
      ),
      ConnectivityStatus.offline,
    );

    // Online -> offline with NO downloaded packs keeps online style & cache.
    expect(
      GmwMapCanvas.resolveEffectiveStyleConnectivity(
        connectivity: ConnectivityStatus.offline,
        hasLoadedOnlineStyle: true,
        offlineSources: emptyOffline,
        activeAoiHasOfflinePack: false,
      ),
      ConnectivityStatus.online,
    );

    // Online -> offline while viewing a non-downloaded country (even if
    // another country is downloaded) keeps online style & cache intact.
    expect(
      GmwMapCanvas.resolveEffectiveStyleConnectivity(
        connectivity: ConnectivityStatus.offline,
        hasLoadedOnlineStyle: true,
        offlineSources: nonEmptyOffline,
        activeAoiHasOfflinePack: false,
      ),
      ConnectivityStatus.online,
    );

    // Online -> offline while viewing a downloaded country switches to
    // local offline PMTiles cleanly.
    expect(
      GmwMapCanvas.resolveEffectiveStyleConnectivity(
        connectivity: ConnectivityStatus.offline,
        hasLoadedOnlineStyle: true,
        offlineSources: nonEmptyOffline,
        activeAoiHasOfflinePack: true,
      ),
      ConnectivityStatus.offline,
    );

    // Online always stays online.
    expect(
      GmwMapCanvas.resolveEffectiveStyleConnectivity(
        connectivity: ConnectivityStatus.online,
        hasLoadedOnlineStyle: true,
        offlineSources: nonEmptyOffline,
        activeAoiHasOfflinePack: true,
      ),
      ConnectivityStatus.online,
    );
  });
}
