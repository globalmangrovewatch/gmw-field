import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gmw_mobile/core/connectivity/connectivity_service.dart';
import 'package:gmw_mobile/core/constants/gmw_aois.dart';
import 'package:gmw_mobile/core/theme/gmw_theme.dart';
import 'package:gmw_mobile/features/map/providers/change_animation_provider.dart';
import 'package:gmw_mobile/features/map/providers/map_state_provider.dart';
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

  test('formatCoordinatesLabel outputs signed 4-decimal lat, long degrees', () {
    expect(formatCoordinatesLabel(lat: 22.15, lon: 89.25), '22.1500, 89.2500');
    expect(
      formatCoordinatesLabel(lat: -3.45124, lon: -79.85016),
      '-3.4512, -79.8502',
    );
    expect(
      formatCoordinatesLabel(lat: -0.00001, lon: -0.00002),
      '0.0000, 0.0000',
    );
  });

  testWidgets(
    'mobile (390x844) renders right-aligned coordinate pill, copies 4-decimal coords, flashes center crosshair, and hides during animation',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      String? copiedText;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            final args = call.arguments as Map<dynamic, dynamic>;
            copiedText = args['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

      final container = createContainer();
      addTearDown(container.dispose);

      await tester.pumpWidget(buildTestApp(container));
      await tester.pumpAndSettle();

      final attrFinder = find.byKey(const Key('btn_map_attribution'));
      final copyFinder = find.byKey(const Key('btn_copy_coords'));
      final coordsTextFinder = find.byKey(const Key('map_center_coords'));

      expect(attrFinder, findsOneWidget);
      expect(copyFinder, findsOneWidget);
      expect(coordsTextFinder, findsOneWidget);

      final attrRect = tester.getRect(attrFinder);
      final coordsRect = tester.getRect(copyFinder);
      expect(coordsRect.right, greaterThan(attrRect.right));
      expect(coordsRect.left, greaterThanOrEqualTo(attrRect.right));
      expect(tester.takeException(), isNull);

      // Live update including fine 0.0002 deg pan step.
      container
          .read(mapCenterProvider.notifier)
          .update(lon: 101.2543, lat: -2.7518);
      await tester.pump();
      expect(tester.widget<Text>(coordsTextFinder).data, '-2.7518, 101.2543');
      container
          .read(mapCenterProvider.notifier)
          .update(lon: 101.2545, lat: -2.7516);
      await tester.pump();
      expect(tester.widget<Text>(coordsTextFinder).data, '-2.7516, 101.2545');

      // Tap Copy -> copies exact text and flashes centered crosshair.
      await tester.tap(copyFinder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(copiedText, '-2.7516, 101.2545');
      final crosshairFinder = find.byKey(const Key('map_copy_crosshair'));
      expect(crosshairFinder, findsOneWidget);
      final crosshairCenter = tester.getCenter(crosshairFinder);
      expect(crosshairCenter.dx, closeTo(195.0, 1.0));
      expect(crosshairCenter.dy, closeTo(422.0, 1.0));

      // Crosshair automatically disappears after timeout.
      await tester.pump(const Duration(milliseconds: 1600));
      await tester.pumpAndSettle();
      expect(crosshairFinder, findsNothing);

      // Both pills hide while Change Animation bar is active, then reappear.
      container
          .read(changeAnimationProvider.notifier)
          .startAnimation(startYear: 2015, endYear: 2025);
      await tester.pump();
      expect(find.byKey(const Key('change_animation_bar')), findsOneWidget);
      expect(attrFinder, findsNothing);
      expect(copyFinder, findsNothing);

      container.read(changeAnimationProvider.notifier).stopAnimation();
      await tester.pumpAndSettle();
      expect(attrFinder, findsOneWidget);
      expect(copyFinder, findsOneWidget);
    },
  );

  testWidgets(
    'desktop (1280x800) renders coordinate pill right of attribution without animation bar overlap',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final container = createContainer();
      addTearDown(container.dispose);

      await tester.pumpWidget(buildTestApp(container));
      await tester.pumpAndSettle();

      final attrFinder = find.byKey(const Key('btn_map_attribution'));
      final copyFinder = find.byKey(const Key('btn_copy_coords'));
      expect(attrFinder, findsOneWidget);
      expect(copyFinder, findsOneWidget);

      final attrRect = tester.getRect(attrFinder);
      final coordsRect = tester.getRect(copyFinder);
      expect(coordsRect.left, greaterThanOrEqualTo(attrRect.right));

      container
          .read(changeAnimationProvider.notifier)
          .startAnimation(startYear: 2015, endYear: 2025);
      await tester.pumpAndSettle();

      final barFinder = find.byKey(const Key('change_animation_bar'));
      expect(barFinder, findsOneWidget);
      final barRect = tester.getRect(barFinder);
      expect(barRect.overlaps(attrRect), isFalse);
      expect(barRect.overlaps(coordsRect), isFalse);

      container.read(changeAnimationProvider.notifier).stopAnimation();
      await tester.pumpAndSettle();
    },
  );
}
