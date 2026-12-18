import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gmw_mobile/core/config/basemap_config.dart';
import 'package:gmw_mobile/features/mosaics/models/planet_tfo_mosaic.dart';
import 'package:gmw_mobile/features/mosaics/services/planet_tfo_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;

void main() {
  test('parses monthly & biannual Planet TFO visual mosaics, skips analytic, follows pagination, and caches without API key', () async {
    final tempDir = await Directory.systemTemp.createTemp('planet_tfo_test_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    var pageCalls = 0;
    final mockClient = MockClient((request) async {
      pageCalls++;
      if (pageCalls == 1) {
        return http.Response(
          jsonEncode({
            'mosaics': [
              {
                'name': 'planet_medres_normalized_analytic_2026-11_mosaic',
                'first_acquired': '2026-11-01T00:00:00.000Z',
                'last_acquired': '2026-12-01T00:00:00.000Z',
                'level': 15,
              },
              {
                'name': 'planet_medres_visual_2019-12_2020-05_mosaic',
                'first_acquired': '2019-12-01T00:00:00.000Z',
                'last_acquired': '2020-06-01T00:00:00.000Z',
                'level': 15,
              },
              {
                'name': 'planet_medres_visual_2026-10_mosaic',
                'first_acquired': '2026-10-01T00:00:00.000Z',
                'last_acquired': '2026-11-01T00:00:00.000Z',
                'level': 15,
              },
            ],
            '_links': {
              '_next': 'https://api.planet.com/basemaps/v1/mosaics?api_key=PLAK_TEST_SECRET&page=2',
            },
          }),
          200,
        );
      }
      return http.Response(
        jsonEncode({
          'mosaics': [
            {
              'name': 'planet_medres_visual_2026-11_mosaic',
              'first_acquired': '2026-11-01T00:00:00.000Z',
              'last_acquired': '2026-12-01T00:00:00.000Z',
              'level': 15,
            },
          ],
          '_links': <String, Object?>{},
        }),
        200,
      );
    });

    const config = BasemapConfig(planetTfoApiKey: 'PLAK_TEST_SECRET');
    final service = PlanetTfoService(
      httpClient: mockClient,
      documentsDirectoryProvider: () async => tempDir,
      basemapConfig: config,
    );

    final mosaics = await service.loadMosaics();
    expect(pageCalls, 2);
    expect(mosaics.length, 3);
    // Newest first!
    expect(mosaics[0].label, 'Nov 2026');
    expect(mosaics[0].name, 'planet_medres_visual_2026-11_mosaic');
    expect(mosaics[0].isMonthly, isTrue);
    expect(mosaics[1].label, 'Oct 2026');
    expect(mosaics[2].label, 'Dec 2019–May 2020');
    expect(mosaics[2].isMonthly, isFalse);

    // Cache file must exist and NEVER contain the API key.
    final cacheFile = File(
      p.join(tempDir.path, 'planet_tfo_mosaics_cache.json'),
    );
    expect(await cacheFile.exists(), isTrue);
    final cacheRaw = await cacheFile.readAsString();
    expect(cacheRaw, isNot(contains('PLAK_TEST_SECRET')));

    // Offline fallback reads the cached metadata cleanly.
    final offlineService = PlanetTfoService(
      httpClient: MockClient(
        (_) async => throw const SocketException('offline'),
      ),
      documentsDirectoryProvider: () async => tempDir,
      basemapConfig: config,
    );
    final cached = await offlineService.loadMosaics();
    expect(cached.length, 3);
    expect(cached.first.label, 'Nov 2026');

    expect(
      PlanetTfoMosaic.mosaicNameFromLabel('Nov 2026'),
      'planet_medres_visual_2026-11_mosaic',
    );
  });

  test(
    'returns empty list without network calls when PLANET_TFO_API_KEY is unset',
    () async {
      var called = false;
      final service = PlanetTfoService(
        httpClient: MockClient((_) async {
          called = true;
          return http.Response('{}', 200);
        }),
        basemapConfig: const BasemapConfig(),
      );
      expect(await service.loadMosaics(), isEmpty);
      expect(called, isFalse);
    },
  );
}
