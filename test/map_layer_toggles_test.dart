import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gmw_mobile/core/connectivity/connectivity_service.dart';
import 'package:gmw_mobile/core/constants/gmw_aois.dart';
import 'package:gmw_mobile/core/theme/gmw_theme.dart';
import 'package:gmw_mobile/features/map/models/map_layer_state.dart';
import 'package:gmw_mobile/features/map/providers/map_state_provider.dart';
import 'package:gmw_mobile/features/map/screens/map_screen.dart';
import 'package:gmw_mobile/features/offline_packs/models/offline_pack.dart';
import 'package:gmw_mobile/features/offline_packs/providers/offline_packs_provider.dart';
import 'package:gmw_mobile/features/stats/providers/stats_provider.dart';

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

void main() {
  Widget buildTestApp({required ProviderContainer container}) {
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

  testWidgets(
    'displays active AOI, Offline Ready pill, and toggles Mangrove Extent, Change, and Alerts',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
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
                Stream<ConnectivityStatus>.value(ConnectivityStatus.offline),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(buildTestApp(container: container));
      await tester.pumpAndSettle();

      // Verify stub map canvas, top AOI title, Offline pill, North Arrow, and GPS button
      // (with Layers and Download FABs removed from the map canvas).
      expect(find.byKey(const Key('mock_map_canvas')), findsOneWidget);
      expect(find.text('Global'), findsOneWidget);
      expect(find.text('Offline'), findsAtLeastNWidgets(1));
      expect(find.byKey(const Key('fab_north_arrow')), findsOneWidget);
      expect(find.byKey(const Key('fab_gps_locate')), findsOneWidget);
      expect(find.byKey(const Key('fab_layers')), findsNothing);
      expect(find.byKey(const Key('fab_offline_regions')), findsNothing);

      final northRect = tester.getRect(
        find.byKey(const Key('fab_north_arrow')),
      );
      final gpsRect = tester.getRect(find.byKey(const Key('fab_gps_locate')));
      expect(gpsRect.top, greaterThanOrEqualTo(northRect.bottom));
      expect(gpsRect.left, closeTo(northRect.left, 0.5));

      // Simulate rotated map bearing and verify tapping North Arrow resets to North-up.
      container.read(mapBearingProvider.notifier).update(45.0);
      await tester.pump();
      expect(container.read(mapBearingProvider), 45.0);
      final beforeResetId = container
          .read(mapStateProvider)
          .northResetRequestId;
      await tester.tap(find.byKey(const Key('fab_north_arrow')));
      await tester.pump();
      expect(container.read(mapBearingProvider), 0.0);
      expect(
        container.read(mapStateProvider).northResetRequestId,
        beforeResetId + 1,
      );

      // Expand the bottom sheet by dragging it upward so all layer toggles are reachable.
      await tester.drag(
        find.byKey(const Key('sheet_tab_layers')),
        const Offset(0, -450),
      );
      await tester.pumpAndSettle();

      // Verify 3-way basemap selector (Satellite / Light / Dark).
      expect(find.byKey(const Key('basemap_satellite')), findsOneWidget);
      expect(find.byKey(const Key('basemap_light')), findsOneWidget);
      expect(find.byKey(const Key('basemap_dark')), findsOneWidget);

      // 1. Toggle Mangrove Extent (starts ON -> OFF) and verify stacked Year selector.
      final extentSwitchFinder = find.byKey(
        const Key('layer_toggle_mangroveExtent'),
      );
      await tester.ensureVisible(extentSwitchFinder);
      await tester.pumpAndSettle();
      final extentYearDropdownFinder = find.byKey(
        const Key('layer_primary_period_mangroveExtent'),
      );
      await tester.ensureVisible(extentYearDropdownFinder);
      await tester.pumpAndSettle();
      final extentYearLabelRect = tester.getRect(find.text('Year'));
      final extentYearDropdownRect = tester.getRect(extentYearDropdownFinder);
      expect(
        extentYearDropdownRect.top,
        greaterThanOrEqualTo(extentYearLabelRect.bottom),
      );
      expect(
        (extentYearDropdownRect.left - extentYearLabelRect.left).abs(),
        lessThan(1.5),
      );
      await tester.ensureVisible(extentSwitchFinder);
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(extentSwitchFinder).value, isTrue);
      await tester.tap(extentSwitchFinder);
      await tester.pump();
      expect(tester.widget<Switch>(extentSwitchFinder).value, isFalse);
      expect(
        container
            .read(mapStateProvider)
            .layer(GmwLayerId.mangroveExtent)
            .enabled,
        isFalse,
      );

      // 2. Toggle Mangrove Change (starts OFF -> ON).
      final changeSwitchFinder = find.byKey(
        const Key('layer_toggle_mangroveChange'),
      );
      await tester.ensureVisible(changeSwitchFinder);
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(changeSwitchFinder).value, isFalse);
      await tester.tap(changeSwitchFinder);
      await tester.pump();
      expect(tester.widget<Switch>(changeSwitchFinder).value, isTrue);
      expect(
        container
            .read(mapStateProvider)
            .layer(GmwLayerId.mangroveChange)
            .enabled,
        isTrue,
      );

      // 3. Toggle Mangrove Disturbance Alerts (starts ON -> OFF).
      final alertsSwitchFinder = find.byKey(
        const Key('layer_toggle_deforestationAlerts'),
      );
      await tester.ensureVisible(alertsSwitchFinder);
      await tester.pumpAndSettle();
      expect(find.text('Mangrove Disturbance Alerts'), findsOneWidget);
      expect(find.text('GMW Alerts 2019 - Oct-2026 (20m)'), findsOneWidget);
      expect(find.text('Deforestation Alerts'), findsNothing);
      expect(tester.widget<Switch>(alertsSwitchFinder).value, isTrue);
      await tester.tap(alertsSwitchFinder);
      await tester.pump();
      expect(tester.widget<Switch>(alertsSwitchFinder).value, isFalse);
      expect(
        container
            .read(mapStateProvider)
            .layer(GmwLayerId.deforestationAlerts)
            .enabled,
        isFalse,
      );

      // Verify Mangrove Age & Years Since Loss are removed and Extent 2020 subtitle is harmonized.
      expect(find.text('Mangrove Age in 2025'), findsNothing);
      expect(find.text('Years Since Mangrove Loss (2025)'), findsNothing);
      final extent2020SwitchFinder = find.byKey(
        const Key('layer_toggle_mangroveExtent2020'),
      );
      await tester.ensureVisible(extent2020SwitchFinder);
      await tester.pumpAndSettle();
      expect(find.text('GMW v4.0.23 2020 (10m)'), findsOneWidget);

      // 4. Verify the requested default layer order in the Layers sheet.
      final defaultOrder = container.read(mapStateProvider).layerOrder;
      expect(defaultOrder, const [
        GmwLayerId.deforestationAlerts,
        GmwLayerId.mangroveChange,
        GmwLayerId.mangroveExtent,
        GmwLayerId.mangroveExtent2020,
        GmwLayerId.tidalMarshes,
        GmwLayerId.monthlyMosaics,
        GmwLayerId.sentinel2Cloudless,
      ]);
      final marshesSwitchFinder = find.byKey(
        const Key('layer_toggle_tidalMarshes'),
      );
      await tester.ensureVisible(marshesSwitchFinder);
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(marshesSwitchFinder).value, isFalse);
      expect(find.text('Tidal Marshes'), findsOneWidget);
      expect(find.text('Global Tidal Marshes 2020 (10m)'), findsOneWidget);
      expect(find.text('Tidal marsh habitat (10m, 2020)'), findsOneWidget);

      // 4b. Verify Sentinel-2 Cloudless is last by default with stacked Mosaic Year selector & EOX legend.
      final s2SwitchFinder = find.byKey(
        const Key('layer_toggle_sentinel2Cloudless'),
      );
      await tester.ensureVisible(s2SwitchFinder);
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(s2SwitchFinder).value, isFalse);
      expect(find.text('Sentinel-2 Cloudless'), findsOneWidget);
      expect(
        find.text('EOX Sentinel-2 Cloudless (10m) · 2018–2025'),
        findsOneWidget,
      );
      final s2YearDropdownFinder = find.byKey(
        const Key('layer_primary_period_sentinel2Cloudless'),
      );
      await tester.ensureVisible(s2YearDropdownFinder);
      await tester.pumpAndSettle();
      final s2LabelRect = tester.getRect(find.text('Mosaic Year'));
      final s2DropdownRect = tester.getRect(s2YearDropdownFinder);
      expect(s2DropdownRect.top, greaterThanOrEqualTo(s2LabelRect.bottom));
      expect(
        find.text('10m annual mosaic · © EOX / Sentinel-2 cloudless'),
        findsOneWidget,
      );
      await tester.ensureVisible(s2SwitchFinder);
      await tester.pumpAndSettle();
      await tester.tap(s2SwitchFinder);
      await tester.pump();
      expect(
        container
            .read(mapStateProvider)
            .layer(GmwLayerId.sentinel2Cloudless)
            .enabled,
        isTrue,
      );

      // 5. Switch to Download view via the bottom sheet's Download tab.
      final offlineTabFinder = find.byKey(const Key('sheet_tab_offline'));
      await tester.scrollUntilVisible(
        offlineTabFinder,
        -400,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: offlineTabFinder, matching: find.text('Download')),
        findsOneWidget,
      );
      await tester.tap(offlineTabFinder);
      await tester.pumpAndSettle();
      expect(find.text('Download'), findsOneWidget);
      expect(find.byKey(const Key('offline_empty_state')), findsOneWidget);
      expect(find.byKey(const Key('btn_download_country')), findsOneWidget);
    },
  );
}

class _FakeOfflinePacksNotifier extends OfflinePacksNotifier {
  @override
  Future<List<OfflinePack>> build() async => const <OfflinePack>[];
}
