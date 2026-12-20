import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gmw_mobile/core/connectivity/connectivity_service.dart';
import 'package:gmw_mobile/core/constants/gmw_aois.dart';
import 'package:gmw_mobile/core/theme/gmw_theme.dart';
import 'package:gmw_mobile/features/map/screens/map_screen.dart';
import 'package:gmw_mobile/features/map/widgets/layers_panel.dart';
import 'package:gmw_mobile/features/map/widgets/region_overview_panel.dart';
import 'package:gmw_mobile/features/map/widgets/top_status_bar.dart';
import 'package:gmw_mobile/features/offline_packs/models/offline_pack.dart';
import 'package:gmw_mobile/features/offline_packs/providers/offline_packs_provider.dart';
import 'package:gmw_mobile/features/stats/providers/stats_provider.dart';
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

void main() {
  Widget buildTestApp(ProviderContainer container) {
    return UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: GmwTheme.light(),
        home: MapScreen(
          mapBuilder: (_, _) =>
              const SizedBox.expand(key: Key('mock_map_canvas')),
        ),
      ),
    );
  }

  ProviderContainer createContainer() {
    return ProviderContainer(
      overrides: [
        localDataCatalogProvider.overrideWith((ref) async => _mockCatalog),
        offlinePacksProvider.overrideWith(_FakeOfflinePacksNotifier.new),
        aoiSearchResultsProvider.overrideWith((ref) async => gmwSampleAois),
        activeAoiStatsProvider.overrideWith((ref) async => null),
        connectivityStatusProvider.overrideWith(
          (ref) => Stream<ConnectivityStatus>.value(ConnectivityStatus.online),
        ),
      ],
    );
  }

  testWidgets('narrow portrait (< 768 px) renders draggable bottom sheet', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0; // 540x1200 logical
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final container = createContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(buildTestApp(container));
    await tester.pumpAndSettle();

    expect(find.byType(DraggableScrollableSheet), findsOneWidget);
    expect(find.byKey(const Key('desktop_sidebar')), findsNothing);
    expect(find.byKey(const Key('btn_sidebar_toggle')), findsNothing);
    expect(find.byType(TopStatusBar), findsOneWidget);
    expect(find.byKey(const Key('fab_north_arrow')), findsOneWidget);
    expect(find.byKey(const Key('fab_gps_locate')), findsOneWidget);
  });

  testWidgets(
    'wide desktop (1280x800) renders collapsible 396 px left sidebar',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final container = createContainer();
      addTearDown(container.dispose);

      await tester.pumpWidget(buildTestApp(container));
      await tester.pumpAndSettle();

      final sidebarFinder = find.byKey(const Key('desktop_sidebar'));
      final toggleFinder = find.byKey(const Key('btn_sidebar_toggle'));

      expect(sidebarFinder, findsOneWidget);
      expect(toggleFinder, findsOneWidget);
      expect(find.byType(DraggableScrollableSheet), findsNothing);
      expect(find.byType(TopStatusBar), findsOneWidget);
      expect(find.byType(LayersPanel), findsOneWidget);
      expect(find.byKey(const Key('fab_north_arrow')), findsOneWidget);
      expect(find.byKey(const Key('fab_gps_locate')), findsOneWidget);

      final openRect = tester.getRect(sidebarFinder);
      expect(openRect.left, closeTo(16.0, 0.5));
      expect(openRect.width, closeTo(396.0, 0.5));

      // Switch to Stats tab inside the desktop sidebar.
      await tester.tap(find.byKey(const Key('sheet_tab_overview')));
      await tester.pumpAndSettle();
      expect(find.byType(RegionOverviewPanel), findsOneWidget);

      // Collapse sidebar off-screen, then re-expand.
      await tester.tap(toggleFinder);
      await tester.pumpAndSettle();
      final collapsedRect = tester.getRect(sidebarFinder);
      expect(collapsedRect.right, lessThanOrEqualTo(0.0));

      await tester.tap(toggleFinder);
      await tester.pumpAndSettle();
      final reopenedRect = tester.getRect(sidebarFinder);
      expect(reopenedRect.left, closeTo(16.0, 0.5));
    },
  );
}
