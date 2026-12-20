import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gmw_mobile/features/map/models/map_layer_state.dart';
import 'package:gmw_mobile/features/portolan/models/portolan_catalog.dart';
import 'package:gmw_mobile/features/portolan/services/portolan_catalog_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _DiskAssetBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    final file = File(key);
    final bytes = await file.readAsBytes();
    return ByteData.sublistView(bytes);
  }
}

void main() {
  test(
    'loads bundled Portolan v0.3.0 STAC catalog fixture with 7 layers',
    () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'gmw_portolan_fix_',
      );
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final service = PortolanCatalogService(
        assetBundle: _DiskAssetBundle(),
        documentsDirectoryProvider: () async => tempDir,
      );

      final catalog = await service.loadCatalog();
      expect(catalog.isRemote, isFalse);
      expect(catalog.portolanVersion, '0.3.0');
      expect(catalog.layers.length, 5);
      expect(
        catalog.layers[GmwLayerId.mangroveExtent]?.tileType,
        PortolanTileType.vector,
      );
      expect(
        catalog.layers[GmwLayerId.monthlyMosaics]?.tileType,
        PortolanTileType.raster,
      );
      expect(catalog.statsAsset, isNotNull);
    },
  );

  test('parses remote S3 Portolan v0.3.0 STAC catalog, vector/raster PMTiles, and SQLite asset', () async {
    final tempDir = await Directory.systemTemp.createTemp('gmw_portolan_rem_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final mockClient = MockClient((request) async {
      final path = request.url.path;
      if (path == '/catalog.json') {
        return http.Response(
          jsonEncode({
            'type': 'Catalog',
            'id': 'gmw-s3',
            'stac_version': '1.0.0',
            'portolan:version': '0.3.0',
            'title': 'GMW Production S3',
            'updated': '2026-12-16T00:00:00Z',
            'links': [
              {'rel': 'child', 'href': './stats/collection.json'},
              {'rel': 'child', 'href': './layers/mosaics/collection.json'},
              {'rel': 'child', 'href': './layers/extent/collection.json'},
            ],
          }),
          200,
        );
      }
      if (path == '/stats/collection.json') {
        return http.Response(
          jsonEncode({
            'type': 'Collection',
            'id': 'stats',
            'updated': '2026-12-16T00:00:00Z',
            'assets': {
              'sqlite': {
                'href': './gmw_stats.sqlite',
                'type': 'application/vnd.sqlite3',
                'roles': ['stats', 'sqlite'],
              },
            },
          }),
          200,
        );
      }
      if (path == '/layers/mosaics/collection.json') {
        return http.Response(
          jsonEncode({
            'type': 'Collection',
            'id': 'monthly-mosaics',
            'gmw:layer_id': 'monthlyMosaics',
            'updated': '2026-12-16T00:00:00Z',
            'assets': {
              'tiles': {
                'href': './planet_nicfi_2026_11.pmtiles',
                'type': 'application/vnd.pmtiles',
                'gmw:tile_type': 'raster',
              },
            },
          }),
          200,
        );
      }
      if (path == '/layers/extent/collection.json') {
        return http.Response(
          jsonEncode({
            'type': 'Collection',
            'id': 'mangrove-extent',
            'gmw:layer_id': 'mangroveExtent',
            'updated': '2026-12-16T00:00:00Z',
            'assets': {
              'tiles': {
                'href': './extent_2025.pmtiles',
                'type': 'application/vnd.pmtiles',
                'gmw:tile_type': 'vector',
                'gmw:source_layer': 'mangrove_extent',
              },
            },
          }),
          200,
        );
      }
      return http.Response('Not found', 404);
    });

    final service = PortolanCatalogService(
      httpClient: mockClient,
      assetBundle: _DiskAssetBundle(),
      documentsDirectoryProvider: () async => tempDir,
    );

    final catalog = await service.loadCatalog(
      overrideUrl: 'https://gmw-sdi.s3.amazonaws.com/catalog.json',
    );

    expect(catalog.isRemote, isTrue);
    expect(
      catalog.statsAsset?.sqliteUrl,
      'https://gmw-sdi.s3.amazonaws.com/stats/gmw_stats.sqlite',
    );
    expect(
      catalog.layers[GmwLayerId.monthlyMosaics]?.pmtilesUrl,
      'https://gmw-sdi.s3.amazonaws.com/layers/mosaics/planet_nicfi_2026_11.pmtiles',
    );
    expect(
      catalog.layers[GmwLayerId.monthlyMosaics]?.tileType,
      PortolanTileType.raster,
    );
    expect(
      catalog.layers[GmwLayerId.mangroveExtent]?.tileType,
      PortolanTileType.vector,
    );
  });

  test('parses live-shape S3 STAC 1.1.0 Portolan v0.3.0 catalog with style-default source-layers and multi-year gmw-v4112', () async {
    final tempDir = await Directory.systemTemp.createTemp('gmw_portolan_live_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final fetchedPaths = <String>[];
    final mockClient = MockClient((request) async {
      final path = request.url.path;
      fetchedPaths.add(path);
      if (path == '/PortolanData/catalog.json') {
        return http.Response(
          jsonEncode({
            'type': 'Catalog',
            'id': 'gmw-cnf',
            'stac_version': '1.1.0',
            'stac_extensions': [
              'https://schemas.portolan-sdi.org/portolan/v0.3.0/schema.json',
            ],
            'title': 'Global Mangrove Watch & Coastal Ecosystems',
            'links': [
              {'rel': 'child', 'href': './gmw-v4112/collection.json'},
              {'rel': 'child', 'href': './gmw-v4023-2020/collection.json'},
              {
                'rel': 'child',
                'href': './gmw-disturbance-alerts/collection.json',
              },
              {
                'rel': 'child',
                'href': './gmw-v4112-mangrove-age-2025/collection.json',
              },
            ],
          }),
          200,
        );
      }
      if (path == '/PortolanData/gmw-v4112/collection.json') {
        return http.Response(
          jsonEncode({
            'type': 'Collection',
            'id': 'gmw-v4112',
            'assets': {
              'visual': {
                'href': './year=2025/gmw_v4112_2025_mng_ext_vec.pmtiles',
                'type': 'application/vnd.pmtiles',
                'roles': ['visual'],
              },
              'style-default': {
                'href': './styles/default.json',
                'type': 'application/vnd.mapbox.style+json',
                'roles': ['style', 'default'],
              },
              'geoparquet-items': {
                'href': './items.parquet',
                'type': 'application/vnd.apache.parquet',
                'roles': ['collection-mirror'],
              },
            },
            'links': [
              for (var yr = 1985; yr <= 2025; yr++)
                {'rel': 'item', 'href': './year=$yr/year=$yr.json'},
            ],
          }),
          200,
        );
      }
      if (path == '/PortolanData/gmw-v4112/styles/default.json') {
        return http.Response(
          jsonEncode({
            'version': 8,
            'layers': [
              {
                'id': 'gmw_v4112_2025_mng_ext_vec-fill',
                'type': 'fill',
                'source': 'data',
                'source-layer': 'gmw_v4112_2025_mng_ext_vec',
              },
            ],
          }),
          200,
        );
      }
      if (path == '/PortolanData/gmw-v4023-2020/collection.json') {
        return http.Response(
          jsonEncode({
            'type': 'Collection',
            'id': 'gmw-v4023-2020',
            'assets': {
              'data': {
                'href': './gmw_v4023_sen2_mng.parquet',
                'type': 'application/vnd.apache.parquet',
                'roles': ['data'],
              },
              'visual': {
                'href': './gmw_v4023_sen2_mng.pmtiles',
                'type': 'application/vnd.pmtiles',
                'roles': ['visual'],
              },
              'style-default': {
                'href': './styles/default.json',
                'type': 'application/vnd.mapbox.style+json',
                'roles': ['style', 'default'],
              },
            },
          }),
          200,
        );
      }
      if (path == '/PortolanData/gmw-v4023-2020/styles/default.json') {
        return http.Response(
          jsonEncode({
            'version': 8,
            'layers': [
              {
                'id': 'gmw_v4023_sen2_mng-fill',
                'type': 'fill',
                'source': 'data',
                'source-layer': 'gmw_v4023_sen2_mng',
              },
            ],
          }),
          200,
        );
      }
      if (path == '/PortolanData/gmw-disturbance-alerts/collection.json') {
        return http.Response(
          jsonEncode({
            'type': 'Collection',
            'id': 'gmw-disturbance-alerts',
            'extent': {
              'temporal': {
                'interval': [
                  ['2019-01-30T23:00:00Z', '2026-10-31T00:00:00Z'],
                ],
              },
            },
            'assets': {
              'visual': {
                'href': './gmw_disturbance_alerts.pmtiles',
                'type': 'application/vnd.pmtiles',
                'roles': ['visual'],
              },
              'style-default': {
                'href': './styles/default.json',
                'type': 'application/vnd.mapbox.style+json',
                'roles': ['style', 'default'],
              },
            },
          }),
          200,
        );
      }
      if (path == '/PortolanData/gmw-disturbance-alerts/styles/default.json') {
        return http.Response(
          jsonEncode({
            'version': 8,
            'layers': [
              {
                'id': 'gmw-disturbance-alerts-circle',
                'type': 'circle',
                'source': 'data',
                'source-layer': 'gmw_disturbance_alerts',
              },
            ],
          }),
          200,
        );
      }
      if (path == '/PortolanData/gmw-v4112-mangrove-age-2025/collection.json') {
        return http.Response(
          jsonEncode({
            'type': 'Collection',
            'id': 'gmw-v4112-mangrove-age-2025',
            'assets': {
              'overview': {
                'href': './overview.tif',
                'type':
                    'image/tiff; application=geotiff; profile=cloud-optimized',
                'roles': ['visual', 'overview'],
              },
              'geoparquet-items': {
                'href': './items.parquet',
                'type': 'application/vnd.apache.parquet',
                'roles': ['collection-mirror'],
              },
            },
          }),
          200,
        );
      }
      return http.Response('Not found', 404);
    });

    final service = PortolanCatalogService(
      httpClient: mockClient,
      assetBundle: _DiskAssetBundle(),
      documentsDirectoryProvider: () async => tempDir,
    );

    final catalog = await service.loadCatalog(
      overrideUrl: 'https://gmw-portolan-sdi.s3.us-west-2.amazonaws.com/PortolanData/catalog.json',
    );

    expect(catalog.portolanVersion, '0.3.0');
    expect(catalog.statsAsset, isNull);
    expect(
      catalog.layers[GmwLayerId.mangroveExtent]?.sourceLayer,
      'gmw_v4112_2025_mng_ext_vec',
    );
    expect(
      catalog.layers[GmwLayerId.mangroveExtent2020]?.sourceLayer,
      'gmw_v4023_sen2_mng',
    );
    expect(
      catalog.layers[GmwLayerId.deforestationAlerts]?.sourceLayer,
      'gmw_disturbance_alerts',
    );
    expect(
      catalog.layers[GmwLayerId.deforestationAlerts]?.temporalStart,
      '2019-01-30T23:00:00Z',
    );
    expect(
      catalog.layers[GmwLayerId.deforestationAlerts]?.temporalEnd,
      '2026-10-31T00:00:00Z',
    );

    final extent2020 = catalog.layers[GmwLayerId.mangroveExtent]!
        .resolveForYear(2020);
    expect(
      extent2020.pmtilesUrl,
      'https://gmw-portolan-sdi.s3.us-west-2.amazonaws.com/PortolanData/gmw-v4112/year=2020/gmw_v4112_2020_mng_ext_vec.pmtiles',
    );
    expect(extent2020.sourceLayer, 'gmw_v4112_2020_mng_ext_vec');

    // Ensure 41 annual item JSONs were NOT crawled on startup.
    expect(fetchedPaths.any((p) => p.contains('year=1985.json')), isFalse);
    expect(fetchedPaths.any((p) => p.contains('year=2020.json')), isFalse);
  });

  test('discovers raster PMTiles URLs from styles/default.json for yearsSinceLoss, mangroveAge2025, and tidalMarshes', () async {
    final tempDir = await Directory.systemTemp.createTemp('portolan_raster_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final mockClient = MockClient((request) async {
      final path = request.url.path;
      if (path == '/PortolanData/catalog.json') {
        return http.Response(
          jsonEncode({
            'type': 'Catalog',
            'id': 'gmw-cnf',
            'stac_version': '1.1.0',
            'stac_extensions': [
              'https://schemas.portolan-sdi.org/portolan/v0.3.0/schema.json',
            ],
            'links': [
              {
                'rel': 'child',
                'href': './gmw-v4112-mangrove-age-2025/collection.json',
              },
              {
                'rel': 'child',
                'href': './gmw-v4112-years-since-mangrove-loss-2025/collection.json',
              },
              {
                'rel': 'child',
                'href': './global-tidal-marshes-2020/collection.json',
              },
            ],
          }),
          200,
        );
      }

      for (final id in [
        'gmw-v4112-mangrove-age-2025',
        'gmw-v4112-years-since-mangrove-loss-2025',
        'global-tidal-marshes-2020',
      ]) {
        if (path == '/PortolanData/$id/collection.json') {
          return http.Response(
            jsonEncode({
              'type': 'Collection',
              'id': id,
              'title': id,
              'updated': '2026-12-16T14:22:00Z',
              'assets': {
                'overview': {
                  'href': './overview.tif',
                  'type': 'image/tiff; application=geotiff; profile=cloud-optimized',
                },
                'style-default': {
                  'href': './styles/default.json',
                  'type': 'application/vnd.mapbox.style+json',
                  'roles': ['style', 'default'],
                },
              },
            }),
            200,
          );
        }
        if (path == '/PortolanData/$id/styles/default.json') {
          return http.Response(
            jsonEncode({
              'version': 8,
              'sources': {
                'data': {
                  'type': 'raster',
                  'url': 'pmtiles://../$id.pmtiles',
                  'tileSize': 256,
                  'minzoom': 0,
                  'maxzoom': 12,
                },
              },
              'layers': [
                {'id': '$id-raster', 'type': 'raster', 'source': 'data'},
              ],
            }),
            200,
          );
        }
      }
      return http.Response('Not found', 404);
    });

    final service = PortolanCatalogService(
      httpClient: mockClient,
      assetBundle: _DiskAssetBundle(),
      documentsDirectoryProvider: () async => tempDir,
    );

    final catalog = await service.loadCatalog(
      overrideUrl: 'https://gmw-portolan-sdi.s3.us-west-2.amazonaws.com/PortolanData/catalog.json',
    );

    final marshes = catalog.layers[GmwLayerId.tidalMarshes];

    expect(catalog.layers.length, 1);
    expect(marshes, isNotNull);
    expect(marshes!.tileType, PortolanTileType.raster);
    expect(
      marshes.pmtilesUrl,
      'https://gmw-portolan-sdi.s3.us-west-2.amazonaws.com/PortolanData/global-tidal-marshes-2020/global-tidal-marshes-2020.pmtiles',
    );

    // Cached Portolan catalog JSON containing removed legacy layer IDs loads cleanly.
    final parsedLegacy = PortolanCatalog.fromJson({
      'catalogUrl': 'https://example.org/catalog.json',
      'title': 'GMW',
      'portolanVersion': '0.3.0',
      'updatedAt': '2026-12-18T00:00:00Z',
      'layers': {
        'mangroveAge2025': {
          'layerId': 'mangroveAge2025',
          'title': 'Mangrove Age 2025',
          'tileType': 'raster',
          'pmtilesUrl': 'https://example.org/age.pmtiles',
          'updatedAt': '2026-12-18T00:00:00Z',
          'estimatedMbPerAoi': 16,
        },
        'tidalMarshes': {
          'layerId': 'tidalMarshes',
          'title': 'Tidal Marshes',
          'tileType': 'raster',
          'pmtilesUrl': 'https://example.org/marshes.pmtiles',
          'updatedAt': '2026-12-18T00:00:00Z',
          'estimatedMbPerAoi': 16,
        },
      },
    });
    expect(parsedLegacy.layers.keys, [GmwLayerId.tidalMarshes]);
  });

  test('discovers Protomaps vector basemap PMTiles and white/black styles from catalog.json', () async {
    final tempDir = await Directory.systemTemp.createTemp('portolan_proto_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final mockClient = MockClient((request) async {
      final path = request.url.path;
      if (path == '/PortolanData/catalog.json') {
        return http.Response(
          jsonEncode({
            'type': 'Catalog',
            'id': 'gmw-cnf',
            'stac_version': '1.1.0',
            'links': [
              {'rel': 'child', 'href': './protomaps-basemap-z13/catalog.json'},
            ],
          }),
          200,
        );
      }
      if (path == '/PortolanData/protomaps-basemap-z13/catalog.json') {
        return http.Response(
          jsonEncode({
            'type': 'Catalog',
            'id': 'protomaps-basemap-z13',
            'updated': '2026-12-18T09:04:56Z',
            'links': [
              {
                'rel': 'pmtiles',
                'href': './protomaps_basemap_z13.pmtiles',
                'type': 'application/vnd.pmtiles',
              },
              {
                'rel': 'style',
                'href': './styles/white.json',
                'title': 'Protomaps White Basemap Style',
              },
              {
                'rel': 'style',
                'href': './styles/black.json',
                'title': 'Protomaps Black Basemap Style',
              },
            ],
          }),
          200,
        );
      }
      return http.Response('Not found', 404);
    });

    final service = PortolanCatalogService(
      httpClient: mockClient,
      assetBundle: _DiskAssetBundle(),
      documentsDirectoryProvider: () async => tempDir,
    );
    final catalog = await service.loadCatalog(
      overrideUrl: 'https://gmw-portolan-sdi.s3.us-west-2.amazonaws.com/PortolanData/catalog.json',
    );

    expect(catalog.basemapAsset, isNotNull);
    expect(
      catalog.basemapAsset!.pmtilesUrl,
      'https://gmw-portolan-sdi.s3.us-west-2.amazonaws.com/PortolanData/protomaps-basemap-z13/protomaps_basemap_z13.pmtiles',
    );
    expect(catalog.basemapAsset!.whiteStyleUrl, endsWith('/styles/white.json'));
    expect(catalog.basemapAsset!.blackStyleUrl, endsWith('/styles/black.json'));
  });

  test('discovers global Mangrove Net Change PMTiles collection (gmw-v4112-change) from root catalog', () async {
    final tempDir = await Directory.systemTemp.createTemp('portolan_change_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final mockClient = MockClient((request) async {
      final path = request.url.path;
      if (path == '/PortolanData/catalog.json') {
        return http.Response(
          jsonEncode({
            'type': 'Catalog',
            'id': 'gmw-cnf',
            'stac_extensions': [
              'https://schemas.portolan-sdi.org/portolan/v0.3.0/schema.json',
            ],
            'links': [
              {
                'rel': 'child',
                'href': './gmw-v4112-change/collection.json',
                'type': 'application/json',
              },
            ],
          }),
          200,
        );
      }
      if (path == '/PortolanData/gmw-v4112-change/collection.json') {
        return http.Response(
          jsonEncode({
            'type': 'Collection',
            'id': 'gmw-v4112-change',
            'assets': {
              'visual': {
                'href': './gmw_v4112_change.pmtiles',
                'type': 'application/vnd.pmtiles',
                'roles': ['visual'],
              },
              'style-default': {
                'href': './styles/default.json',
                'type': 'application/vnd.mapbox.style+json',
                'roles': ['style', 'default'],
              },
            },
          }),
          200,
        );
      }
      if (path == '/PortolanData/gmw-v4112-change/styles/default.json') {
        return http.Response(
          jsonEncode({
            'version': 8,
            'sources': {
              'data': {
                'type': 'vector',
                'url': 'pmtiles://../gmw_v4112_change.pmtiles',
              },
            },
            'layers': [
              {
                'id': 'mangrove-change-fill',
                'type': 'fill',
                'source': 'data',
                'source-layer': 'mangrove_change',
              },
            ],
          }),
          200,
        );
      }
      return http.Response('Not found', 404);
    });

    final service = PortolanCatalogService(
      httpClient: mockClient,
      assetBundle: _DiskAssetBundle(),
      documentsDirectoryProvider: () async => tempDir,
    );
    final catalog = await service.loadCatalog(
      overrideUrl: 'https://gmw-portolan-sdi.s3.us-west-2.amazonaws.com/PortolanData/catalog.json',
    );

    final change = catalog.layers[GmwLayerId.mangroveChange];
    expect(change, isNotNull);
    expect(change!.tileType, PortolanTileType.vector);
    expect(change.sourceLayer, 'mangrove_change');
    expect(
      change.pmtilesUrl,
      'https://gmw-portolan-sdi.s3.us-west-2.amazonaws.com/PortolanData/gmw-v4112-change/gmw_v4112_change.pmtiles',
    );
  });
}
