import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gmw_mobile/core/connectivity/connectivity_service.dart';
import 'package:gmw_mobile/core/constants/gmw_aois.dart';
import 'package:gmw_mobile/core/theme/gmw_theme.dart';
import 'package:gmw_mobile/features/map/models/map_layer_state.dart';
import 'package:gmw_mobile/features/map/providers/change_animation_provider.dart';
import 'package:gmw_mobile/features/map/providers/map_state_provider.dart';
import 'package:gmw_mobile/features/map/screens/map_screen.dart';
import 'package:gmw_mobile/features/map/services/map_style_builder.dart';
import 'package:gmw_mobile/features/offline_packs/models/offline_pack.dart';
import 'package:gmw_mobile/features/offline_packs/providers/offline_packs_provider.dart';
import 'package:gmw_mobile/features/portolan/models/portolan_catalog.dart';
import 'package:gmw_mobile/features/portolan/services/portolan_catalog_service.dart';
import 'package:gmw_mobile/features/stats/providers/stats_provider.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

const _emptyGeoJson = '{"type":"FeatureCollection","features":[]}';

const _mockCatalog = LocalDataCatalog(
  storageDirectoryPath: '/tmp/offline_packs',
  pmtilesSourceLayer: 'mangrove_extent',
  basemapGeoJson: _emptyGeoJson,
  extentGeoJson: _emptyGeoJson,
  changeGeoJson: _emptyGeoJson,
  alertsGeoJson: _emptyGeoJson,
  totalBytesOnDisk: 4096,
);

class _FakeOfflinePacksNotifier extends OfflinePacksNotifier {
  @override
  Future<List<OfflinePack>> build() async => const <OfflinePack>[];
}

void _assertValidSliceExpressions(Object? expr) {
  if (expr is! List<Object?>) return;
  if (expr.isNotEmpty && expr.first == 'slice') {
    expect(expr.length, 4, reason: 'slice must have 4 elements: $expr');
    final start = expr[2]! as int;
    final end = expr[3]! as int;
    expect(start, greaterThanOrEqualTo(0), reason: 'start < 0 in $expr');
    expect(end, lessThanOrEqualTo(41), reason: 'end > 41 in $expr');
    expect(start, lessThan(end), reason: 'empty/inverted slice in $expr');
  }
  for (final child in expr) {
    _assertValidSliceExpressions(child);
  }
}

void main() {
  test('PortolanCatalogService discovers gmw-v4112-stable into stableMangrovesAsset without polluting layers', () async {
    final tempDir = await Directory.systemTemp.createTemp('portolan_stable_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final client = MockClient((request) async {
      final url = request.url.toString();
      if (url.endsWith('/catalog.json')) {
        return http.Response(
          jsonEncode({
            'type': 'Catalog',
            'id': 'gmw-root',
            'title': 'GMW Test',
            'links': [
              {'rel': 'child', 'href': './gmw-v4112-stable/collection.json'},
            ],
          }),
          200,
        );
      }
      if (url.endsWith('/gmw-v4112-stable/collection.json')) {
        return http.Response(
          jsonEncode({
            'type': 'Collection',
            'id': 'gmw-v4112-stable',
            'title': 'GMW v4.1.12 Stable Mangroves (1985-2025)',
            'updated': '2026-12-20T00:00:00Z',
            'assets': {
              'style-default': {
                'href': './styles/default.json',
                'type': 'application/vnd.mapbox.style+json',
                'roles': ['style'],
              },
            },
          }),
          200,
        );
      }
      if (url.endsWith('/gmw-v4112-stable/styles/default.json')) {
        return http.Response(
          jsonEncode({
            'version': 8,
            'sources': {
              'data': {
                'type': 'vector',
                'url': 'pmtiles://../gmw_v4112_stable.pmtiles',
              },
            },
            'layers': [
              {
                'id': 'gmw-v4112-stable-fill',
                'type': 'fill',
                'source': 'data',
                'source-layer': 'gmw_v4112_stable',
              },
            ],
          }),
          200,
        );
      }
      return http.Response('Not found', 404);
    });

    final service = PortolanCatalogService(
      httpClient: client,
      documentsDirectoryProvider: () async => tempDir,
    );
    final catalog = await service.loadCatalog(
      overrideUrl: 'https://example.com/PortolanData/catalog.json',
    );

    expect(catalog.layers, isEmpty);
    expect(catalog.stableMangrovesAsset, isNotNull);
    expect(
      catalog.stableMangrovesAsset!.pmtilesUrl,
      'https://example.com/PortolanData/gmw-v4112-stable/gmw_v4112_stable.pmtiles',
    );
    expect(catalog.stableMangrovesAsset!.sourceLayer, 'gmw_v4112_stable');

    // Round-trip cache serialization.
    final roundTrip = PortolanCatalog.fromJson(catalog.toJson());
    expect(
      roundTrip.stableMangrovesAsset?.pmtilesUrl,
      catalog.stableMangrovesAsset?.pmtilesUrl,
    );
    expect(roundTrip.stableMangrovesAsset?.sourceLayer, 'gmw_v4112_stable');
  });

  test('MapStyleBuilder animation filter & color expressions never emit invalid slice bounds', () {
    const testPairs = [
      (1985, 1985),
      (1985, 1986),
      (1985, 1990),
      (1985, 2005),
      (1985, 2025),
      (2015, 2015),
      (2015, 2016),
      (2015, 2025),
      (2024, 2025),
    ];

    for (final (start, curr) in testPairs) {
      final filter = MapStyleBuilder.buildChangeAnimationFilter(
        startYear: start,
        currentYear: curr,
      );
      final color = MapStyleBuilder.buildChangeAnimationColorExpression(
        startYear: start,
        currentYear: curr,
      );
      expect(filter.first, 'in');
      expect(color.first, 'case');
      _assertValidSliceExpressions(filter);
      _assertValidSliceExpressions(color);
    }
  });

  test('MapStyleBuilder wires gmw_stable & animation layers and hides static layers while active', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final mapState = container.read(mapStateProvider);

    const portolan = PortolanCatalog(
      title: 'Test',
      portolanVersion: '0.3.0',
      updatedAt: '2026-12-20T00:00:00Z',
      layers: {
        GmwLayerId.mangroveChange: PortolanLayerAsset(
          layerId: GmwLayerId.mangroveChange,
          title: 'Change',
          tileType: PortolanTileType.vector,
          pmtilesUrl: 'https://example.com/gmw_v4112_change.pmtiles',
          sourceLayer: 'gmw_v4112_change',
          updatedAt: '2026-12-20T00:00:00Z',
          estimatedMbPerAoi: 12,
        ),
      },
      stableMangrovesAsset: PortolanStableMangrovesAsset(
        pmtilesUrl: 'https://example.com/gmw_v4112_stable.pmtiles',
        sourceLayer: 'gmw_v4112_stable',
        updatedAt: '2026-12-20T00:00:00Z',
      ),
    );

    const builder = MapStyleBuilder();
    final activeStyle = jsonDecode(
      builder.buildStyleJson(
        _mockCatalog,
        mapState,
        portolanCatalog: portolan,
        connectivity: ConnectivityStatus.online,
        animation: const ChangeAnimationState(
          isActive: true,
          isPlaying: true,
          startYear: 1985,
          endYear: 2025,
          currentYear: 2005,
        ),
      ),
    ) as Map<String, Object?>;

    final sources = activeStyle['sources']! as Map<String, Object?>;
    expect(sources.containsKey(MapStyleBuilder.stableSourceId), isTrue);

    final layers = (activeStyle['layers']! as List<Object?>)
        .cast<Map<String, Object?>>();
    Map<String, Object?> layerById(String id) =>
        layers.firstWhere((l) => l['id'] == id);

    expect(
      (layerById(MapStyleBuilder.animStableFillLayerId)['layout']!
          as Map<String, Object?>)['visibility'],
      'visible',
    );
    expect(
      (layerById(MapStyleBuilder.animChangeFillLayerId)['layout']!
          as Map<String, Object?>)['visibility'],
      'visible',
    );
    expect(
      (layerById(MapStyleBuilder.extentFillLayerId)['layout']!
          as Map<String, Object?>)['visibility'],
      'none',
    );
    expect(
      (layerById(MapStyleBuilder.changeFillLayerId)['layout']!
          as Map<String, Object?>)['visibility'],
      'none',
    );
    expect(
      (layerById(MapStyleBuilder.alertsCircleLayerId)['layout']!
          as Map<String, Object?>)['visibility'],
      'none',
    );

    // Closing animation restores static overlays (extent & alerts enabled by default).
    final restoredStyle = jsonDecode(
      builder.buildStyleJson(
        _mockCatalog,
        mapState,
        portolanCatalog: portolan,
        connectivity: ConnectivityStatus.online,
        animation: const ChangeAnimationState(isActive: false),
      ),
    ) as Map<String, Object?>;
    final restoredLayers = (restoredStyle['layers']! as List<Object?>)
        .cast<Map<String, Object?>>();
    Map<String, Object?> restoredById(String id) =>
        restoredLayers.firstWhere((l) => l['id'] == id);
    expect(
      (restoredById(MapStyleBuilder.extentFillLayerId)['layout']!
          as Map<String, Object?>)['visibility'],
      'visible',
    );
    expect(
      (restoredById(MapStyleBuilder.alertsCircleLayerId)['layout']!
          as Map<String, Object?>)['visibility'],
      'visible',
    );
    expect(
      (restoredById(MapStyleBuilder.animStableFillLayerId)['layout']!
          as Map<String, Object?>)['visibility'],
      'none',
    );
  });

  test('ChangeAnimationNotifier handles start, seek, speed, play/pause, syncBounds, and stop', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(changeAnimationProvider.notifier);

    expect(container.read(changeAnimationProvider).isActive, isFalse);

    notifier.startAnimation(startYear: 2010, endYear: 2020);
    var s = container.read(changeAnimationProvider);
    expect(s.isActive, isTrue);
    expect(s.isPlaying, isTrue);
    expect(s.startYear, 2010);
    expect(s.endYear, 2020);
    expect(s.currentYear, 2010);

    notifier.seekYear(2020);
    s = container.read(changeAnimationProvider);
    expect(s.isPlaying, isFalse);
    expect(s.currentYear, 2020);

    // Tapping Play at endYear restarts cleanly from startYear.
    notifier.togglePlayPause();
    s = container.read(changeAnimationProvider);
    expect(s.isPlaying, isTrue);
    expect(s.currentYear, 2010);

    notifier.cycleSpeed();
    expect(container.read(changeAnimationProvider).speedMultiplier, 2.0);
    notifier.cycleSpeed();
    expect(container.read(changeAnimationProvider).speedMultiplier, 1.0);

    notifier.syncBounds(startYear: 2015, endYear: 2025);
    s = container.read(changeAnimationProvider);
    expect(s.startYear, 2015);
    expect(s.endYear, 2025);
    expect(s.currentYear, 2015);

    notifier.stopAnimation();
    s = container.read(changeAnimationProvider);
    expect(s.isActive, isFalse);
    expect(s.isPlaying, isFalse);
  });

  testWidgets(
    'tapping Animate Change opens floating ChangeAnimationBar, scrubs year, and closes cleanly',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final container = ProviderContainer(
        overrides: [
          localDataCatalogProvider.overrideWith((ref) async => _mockCatalog),
          offlinePacksProvider.overrideWith(_FakeOfflinePacksNotifier.new),
          aoiSearchResultsProvider.overrideWith((ref) async => gmwSampleAois),
          activeAoiStatsProvider.overrideWith((ref) async => null),
          connectivityStatusProvider.overrideWith(
            (ref) =>
                Stream<ConnectivityStatus>.value(ConnectivityStatus.online),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: GmwTheme.light(),
            home: MapScreen(
              mapBuilder: (_, _) =>
                  const SizedBox.expand(key: Key('mock_map_canvas')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('change_animation_bar')), findsNothing);

      final animateBtn = find.byKey(const Key('btn_animate_change_layers'));
      await tester.ensureVisible(animateBtn);
      await tester.pumpAndSettle();
      await tester.tap(animateBtn);
      await tester.pump();

      expect(find.byKey(const Key('change_animation_bar')), findsOneWidget);
      expect(find.text('Change since 1985'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('anim_current_year_badge')),
          matching: find.text('1985'),
        ),
        findsOneWidget,
      );

      // Pause and scrub to 2022 via notifier/slider.
      container.read(changeAnimationProvider.notifier).seekYear(2022);
      await tester.pump();
      expect(
        find.descendant(
          of: find.byKey(const Key('anim_current_year_badge')),
          matching: find.text('2022'),
        ),
        findsOneWidget,
      );

      // Close animation bar.
      await tester.tap(find.byKey(const Key('btn_anim_close')));
      await tester.pump();
      expect(find.byKey(const Key('change_animation_bar')), findsNothing);
    },
  );

  testWidgets(
    'mobile portrait bottom sheet collapses cleanly on Animate Change and restores on Close',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final container = ProviderContainer(
        overrides: [
          localDataCatalogProvider.overrideWith((ref) async => _mockCatalog),
          offlinePacksProvider.overrideWith(_FakeOfflinePacksNotifier.new),
          aoiSearchResultsProvider.overrideWith((ref) async => gmwSampleAois),
          activeAoiStatsProvider.overrideWith((ref) async => null),
          connectivityStatusProvider.overrideWith(
            (ref) =>
                Stream<ConnectivityStatus>.value(ConnectivityStatus.online),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: GmwTheme.light(),
            home: MapScreen(
              mapBuilder: (_, _) =>
                  const SizedBox.expand(key: Key('mock_map_canvas')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Expand sheet before starting animation.
      await tester.drag(
        find.byKey(const Key('sheet_tab_layers')),
        const Offset(0, -320),
      );
      await tester.pumpAndSettle();
      final expandedTop = tester
          .getRect(find.byKey(const Key('sheet_tab_layers')))
          .top;

      // Start animation -> sheet collapses and stays clipped within bounds.
      container
          .read(changeAnimationProvider.notifier)
          .startAnimation(startYear: 2015, endYear: 2025);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('change_animation_bar')), findsOneWidget);
      final collapsedTop = tester
          .getRect(find.byKey(const Key('sheet_tab_layers')))
          .top;
      expect(collapsedTop, greaterThan(expandedTop + 100));

      // User drags sheet back up while animation is still active, then presses
      // Animate Change again -> sheet collapses again.
      await tester.drag(
        find.byKey(const Key('sheet_tab_layers')),
        const Offset(0, -320),
      );
      await tester.pumpAndSettle();
      final reExpandedTop = tester
          .getRect(find.byKey(const Key('sheet_tab_layers')))
          .top;
      expect(reExpandedTop, lessThan(collapsedTop - 100));

      container
          .read(changeAnimationProvider.notifier)
          .startAnimation(startYear: 2010, endYear: 2025);
      await tester.pumpAndSettle();
      final reCollapsedTop = tester
          .getRect(find.byKey(const Key('sheet_tab_layers')))
          .top;
      expect((reCollapsedTop - collapsedTop).abs(), lessThan(4));

      // Close animation -> sheet restores to its prior expanded position.
      await tester.tap(find.byKey(const Key('btn_anim_close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('change_animation_bar')), findsNothing);
      final restoredTop = tester
          .getRect(find.byKey(const Key('sheet_tab_layers')))
          .top;
      expect((restoredTop - expandedTop).abs(), lessThan(40));
    },
  );
}
