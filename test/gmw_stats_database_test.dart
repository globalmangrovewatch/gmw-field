import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gmw_mobile/core/constants/gmw_aois.dart';
import 'package:gmw_mobile/core/models/geo_bbox.dart';
import 'package:gmw_mobile/core/theme/gmw_theme.dart';
import 'package:gmw_mobile/features/map/models/map_layer_state.dart';
import 'package:gmw_mobile/features/map/providers/map_state_provider.dart';
import 'package:gmw_mobile/features/map/widgets/gmw_map_canvas.dart';
import 'package:gmw_mobile/features/map/widgets/region_overview_panel.dart';
import 'package:gmw_mobile/features/mosaics/models/planet_tfo_mosaic.dart';
import 'package:gmw_mobile/features/stats/providers/stats_provider.dart';
import 'package:gmw_mobile/features/stats/services/gmw_stats_database.dart';
import 'package:maplibre/maplibre.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

class _DiskAssetBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    final file = File(key);
    final bytes = await file.readAsBytes();
    return ByteData.sublistView(bytes);
  }
}

void main() {
  test('opens GMW v4.1.12 gmw_stats.sqlite with 7 countries and returns exact extent & change stats', () async {
    final tempDir = await Directory.systemTemp.createTemp('gmw_sqlite_test_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final db = GmwStatsDatabase(
      documentsDirectoryProvider: () async => tempDir,
      assetBundle: _DiskAssetBundle(),
    );
    await db.initialize();
    addTearDown(db.close);

    expect(db.isOpen, isTrue);
    expect(db.getMetadata('portolan_spec'), '0.3.0');
    expect(db.getMetadata('dataset'), 'GMW v4.1.12 (corrected area)');

    final allAois = db.searchAois('');
    expect(allAois, hasLength(130));
    expect(allAois.first.id, 'GLOBAL');
    expect(allAois.first.name, 'Global');
    expect(allAois.first.category, 'Global');
    final names = allAois.map((a) => a.name).toList();
    expect(
      names,
      containsAll([
        'Global',
        'Australia',
        'Bangladesh',
        'Brazil',
        'Ecuador',
        'Fiji',
        'Guinea-Bissau',
        'Indonesia',
        'Kuwait',
        'Mexico',
        'Mozambique',
        'Nigeria',
        'Senegal',
        'Thailand',
      ]),
    );
    final countryAois = allAois.where((a) => a.id != 'GLOBAL').toList();
    expect(countryAois, hasLength(129));
    expect(countryAois.every((a) => a.category == 'Country'), isTrue);

    // Verify Global aggregated stats match the sum of all 129 countries.
    final global2025 = db.getStatsForAoi(
      aoiId: 'GLOBAL',
      extentYear: 2025,
      netChangeStartYear: 1985,
      netChangeEndYear: 2025,
      alertRefMonth: 'Jan 2019',
      alertTargetMonth: 'Oct 2026',
    );
    expect(global2025, isNotNull);
    expect(global2025!.extentAreaHa, closeTo(14728364.3, 1.0));
    expect(global2025.extentLower95Ha, closeTo(13737101.7, 1.0));
    expect(global2025.extentUpper95Ha, closeTo(16142241.7, 1.0));
    expect(global2025.netChangeHa, closeTo(47719.0, 1.0));
    expect(global2025.gainHa, closeTo(2034021.2, 1.0));
    expect(global2025.lossHa, closeTo(-1986302.1, 1.0));
    expect(global2025.totalAlerts, 1078582);

    // Verify antimeridian country (Fiji) has sane Pacific coordinates and
    // countries without change workbooks (Kuwait) still return extent stats cleanly.
    final fiji = db.getAoiById('FJI')!;
    expect(fiji.lon, greaterThan(170.0));
    final kuwaitStats = db.getStatsForAoi(
      aoiId: 'KWT',
      extentYear: 2025,
      netChangeStartYear: 2015,
      netChangeEndYear: 2025,
      alertRefMonth: 'Jan 2019',
      alertTargetMonth: 'Oct 2026',
    );
    expect(kuwaitStats, isNotNull);
    expect(kuwaitStats!.extentAreaHa, greaterThanOrEqualTo(0.0));

    final brazilStats = db.getStatsForAoi(
      aoiId: 'BRA',
      extentYear: 2025,
      netChangeStartYear: 2015,
      netChangeEndYear: 2025,
      alertRefMonth: 'Jan 2019',
      alertTargetMonth: 'Oct 2026',
    );
    expect(brazilStats, isNotNull);
    expect(brazilStats!.extentAreaHa, greaterThan(500000));
    expect(brazilStats.totalAlerts, greaterThan(0));

    final senegalMatches = db.searchAois('SEN');
    expect(senegalMatches, hasLength(1));
    expect(senegalMatches.first.id, 'SEN');

    // Indonesia: 1985 vs 2025 extent, 1985->2025 & 1985->2020 (un-shifted) change
    final idn2025 = db.getStatsForAoi(
      aoiId: 'IDN',
      extentYear: 2025,
      netChangeStartYear: 1985,
      netChangeEndYear: 2025,
      alertRefMonth: 'Jan 2026',
      alertTargetMonth: 'Oct 2026',
    );
    final idn1985 = db.getStatsForAoi(
      aoiId: 'IDN',
      extentYear: 1985,
      netChangeStartYear: 2015,
      netChangeEndYear: 2025,
      alertRefMonth: 'Jan 2026',
      alertTargetMonth: 'Oct 2026',
    );
    final idn2020 = db.getStatsForAoi(
      aoiId: 'IDN',
      extentYear: 2020,
      netChangeStartYear: 1985,
      netChangeEndYear: 2020,
      alertRefMonth: 'Jan 2026',
      alertTargetMonth: 'Oct 2026',
    );

    expect(idn2025, isNotNull);
    expect(idn1985, isNotNull);
    expect(idn2020, isNotNull);

    expect(idn2025!.extentAreaHa, closeTo(3146543.55, 0.1));
    expect(idn1985!.extentAreaHa, closeTo(3350915.55, 0.1));
    expect(idn2025.gainHa, closeTo(322636.11, 0.1));
    expect(idn2025.lossHa, closeTo(-527008.11, 0.1));
    expect(idn2025.gainHa + idn2025.lossHa, closeTo(idn2025.netChangeHa, 0.01));
    expect(
      idn2025.netChangeHa,
      closeTo(idn2025.extentAreaHa - idn1985.extentAreaHa, 0.5),
    );
    // Verify un-shifted 1985->2020 matches extent[2020] - extent[1985]
    expect(
      idn2020!.netChangeHa,
      closeTo(idn2020.extentAreaHa - idn1985.extentAreaHa, 0.5),
    );
    expect(idn2025.medianAgeYears, isNull);
    expect(idn2025.formattedMedianAge, '—');

    // Senegal & Bangladesh spot checks
    final sen2025 = db.getStatsForAoi(
      aoiId: 'SEN',
      extentYear: 2025,
      netChangeStartYear: 1985,
      netChangeEndYear: 2025,
      alertRefMonth: 'Jan 2026',
      alertTargetMonth: 'Oct 2026',
    );
    expect(sen2025!.extentAreaHa, closeTo(158428.88, 0.1));
    expect(sen2025.netChangeHa, closeTo(34942.96, 0.2));

    final bgd2025 = db.getStatsForAoi(
      aoiId: 'BGD',
      extentYear: 2025,
      netChangeStartYear: 2015,
      netChangeEndYear: 2025,
      alertRefMonth: 'Jan 2019',
      alertTargetMonth: 'Oct 2026',
    );
    expect(bgd2025!.extentAreaHa, closeTo(428101.36, 0.1));
    expect(bgd2025.netChangeHa, closeTo(-760.56, 0.2));
    expect(bgd2025.totalAlerts, 60038);
    expect(bgd2025.alertAgeBuckets, [40258, 12360, 4271, 485, 2664]);
    expect(bgd2025.alertMonthlySeries, hasLength(94));
    expect(bgd2025.alertMonthlySeries.first.year, 2019);
    expect(bgd2025.alertMonthlySeries.first.month, 1);
    expect(bgd2025.alertMonthlySeries.last.year, 2026);
    expect(bgd2025.alertMonthlySeries.last.month, 10);
    expect(
      bgd2025.alertMonthlySeries.fold<int>(0, (sum, p) => sum + p.count),
      bgd2025.totalAlerts,
    );

    // Narrowing alerts to Jan 2026 - Oct 2026 excludes all >24m alerts.
    final bgd2026Only = db.getStatsForAoi(
      aoiId: 'BGD',
      extentYear: 2025,
      netChangeStartYear: 2015,
      netChangeEndYear: 2025,
      alertRefMonth: 'Jan 2026',
      alertTargetMonth: 'Oct 2026',
    );
    expect(bgd2026Only!.totalAlerts, greaterThan(0));
    expect(bgd2026Only.totalAlerts, lessThan(bgd2025.totalAlerts));
    expect(bgd2026Only.alertAgeBuckets[0], 0);
    expect(bgd2026Only.alertMonthlySeries, hasLength(10));

    // Indonesia full-range alert count check.
    final idnFullAlerts = db.getStatsForAoi(
      aoiId: 'IDN',
      extentYear: 2025,
      netChangeStartYear: 1985,
      netChangeEndYear: 2025,
      alertRefMonth: 'Jan 2019',
      alertTargetMonth: 'Oct 2026',
    );
    expect(idnFullAlerts!.totalAlerts, 136413);
  });

  test('automatically upgrades a stale on-disk prototype DB when bundled DB is newer', () async {
    final tempDir = await Directory.systemTemp.createTemp('gmw_sqlite_upg_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final statsDir = Directory(p.join(tempDir.path, 'stats'));
    await statsDir.create(recursive: true);
    final staleFile = File(p.join(statsDir.path, 'gmw_stats.sqlite'));
    final staleDb = sqlite3.open(staleFile.path);
    staleDb.execute(
      'CREATE TABLE metadata (key TEXT PRIMARY KEY, value TEXT NOT NULL);',
    );
    staleDb.execute(
      "INSERT INTO metadata (key, value) VALUES ('updated_at', '2026-12-12T00:00:00Z');",
    );
    staleDb.close();

    final db = GmwStatsDatabase(
      documentsDirectoryProvider: () async => tempDir,
      assetBundle: _DiskAssetBundle(),
    );
    await db.initialize();
    addTearDown(db.close);

    expect(db.getMetadata('updated_at'), GmwStatsDatabase.bundledDbUpdatedAt);
    expect(db.searchAois(''), hasLength(130));
  });

  test('all 129 countries have 2025 coastal mangrove bboxes with antimeridian handling and coastal camera targeting', () async {
    final tempDir = await Directory.systemTemp.createTemp('gmw_bbox_test_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final db = GmwStatsDatabase(
      documentsDirectoryProvider: () async => tempDir,
      assetBundle: _DiskAssetBundle(),
    );
    await db.initialize();
    addTearDown(db.close);

    expect(db.getMetadata('mangrove_bbox_source'), 'GMW v4.1.12 (2025)');
    final allAois = db.searchAois('');
    expect(allAois, hasLength(130));
    final countryAois = allAois.where((a) => a.category == 'Country').toList();
    expect(countryAois, hasLength(129));
    for (final aoi in countryAois) {
      expect(aoi.hasMangroveBbox, isTrue, reason: '${aoi.id} missing bbox');
    }

    // Angola centroid is inland (>17°E); mangrove bbox is strictly coastal (<14°E).
    final ago = db.getAoiById('AGO')!;
    expect(ago.lon, greaterThan(17.0));
    expect(ago.navigationCenter.lon, lessThan(14.0));
    expect(ago.navigationBbox.east, lessThan(14.5));

    // Brazil full bbox extends inland past -70°W; mangrove bbox stays coastal.
    final bra = db.getAoiById('BRA')!;
    expect(bra.minLon!, lessThan(-70.0));
    expect(bra.navigationBbox.west, greaterThan(-53.0));

    // Fiji crosses the antimeridian (west > east) and builds a safe wrapped position update.
    final fji = db.getAoiById('FJI')!;
    expect(fji.navigationBbox.west, greaterThan(170.0));
    expect(fji.navigationBbox.east, lessThan(-170.0));
    expect(fji.navigationCenter.lon.abs(), greaterThan(175.0));

    final fjiUpdate = buildCameraUpdateForBounds(
      GeoBbox(
        west: fji.navigationBbox.west,
        south: fji.navigationBbox.south,
        east: fji.navigationBbox.east,
        north: fji.navigationBbox.north,
      ),
      padding: EdgeInsets.zero,
    );
    expect(fjiUpdate, isA<CameraUpdatePosition>());
    final pos = fjiUpdate as CameraUpdatePosition;
    expect(pos.center!.lon.abs(), greaterThan(175.0));
    expect(pos.zoom!, greaterThan(5.0));

    // Standard bbox uses CameraUpdateBounds.
    final agoUpdate = buildCameraUpdateForBounds(
      GeoBbox(
        west: ago.navigationBbox.west,
        south: ago.navigationBbox.south,
        east: ago.navigationBbox.east,
        north: ago.navigationBbox.north,
      ),
      padding: EdgeInsets.zero,
    );
    expect(agoUpdate, isA<CameraUpdateBounds>());

    // Serialization round-trip preserves mangrove bbox and legacy JSON falls back cleanly.
    final roundTripped = AreaOfInterest.fromJson(ago.toJson());
    expect(roundTripped.hasMangroveBbox, isTrue);
    expect(roundTripped.mangroveMinLon, ago.mangroveMinLon);
    expect(roundTripped.mangroveMaxLat, ago.mangroveMaxLat);

    final legacyJson = ago.toJson()
      ..remove('mangroveMinLon')
      ..remove('mangroveMinLat')
      ..remove('mangroveMaxLon')
      ..remove('mangroveMaxLat');
    final legacyAoi = AreaOfInterest.fromJson(legacyJson);
    expect(legacyAoi.hasMangroveBbox, isFalse);
    expect(legacyAoi.navigationBbox.west, ago.west);

    // selectAoi targets navigationBbox & navigationCenter; setUserLocation clears bounds.
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(mapStateProvider.notifier);
    notifier.selectAoi(ago);
    final afterSelect = container.read(mapStateProvider);
    expect(afterSelect.cameraTargetBounds, isNotNull);
    expect(afterSelect.cameraTargetBounds!.west, ago.navigationBbox.west);
    expect(afterSelect.cameraTargetBounds!.east, ago.navigationBbox.east);
    expect(
      container.read(mapCenterProvider)!.lon,
      closeTo(ago.navigationCenter.lon, 1e-4),
    );

    notifier.setUserLocation(lon: 13.23, lat: -8.84, zoom: 12.0);
    expect(container.read(mapStateProvider).cameraTargetBounds, isNull);

    // Camera padding stays strictly below map height/width even when viewport
    // shrinks (e.g. split-screen or soft keyboard).
    final shrunkPadding = computeCameraPaddingForViewport(
      viewportSize: const Size(411.0, 520.0),
      mediaPadding: const EdgeInsets.only(top: 50.0, bottom: 24.0),
    );
    expect(shrunkPadding.vertical, lessThanOrEqualTo(520.0 * 0.65 + 0.01));
    expect(shrunkPadding.horizontal, lessThanOrEqualTo(411.0 * 0.65 + 0.01));
    final tinyPadding = computeCameraPaddingForViewport(
      viewportSize: const Size(100.0, 80.0),
      mediaPadding: EdgeInsets.zero,
    );
    expect(tinyPadding, EdgeInsets.zero);
  });

  testWidgets(
    'RegionOverviewPanel shows real SQLite Extent and Net Change even when map layers are toggled OFF',
    (WidgetTester tester) async {
      final loaded = await tester.runAsync(() async {
        final tempDir = await Directory.systemTemp.createTemp('gmw_stats_ui_');
        final db = GmwStatsDatabase(
          documentsDirectoryProvider: () async => tempDir,
          assetBundle: _DiskAssetBundle(),
        );
        await db.initialize();
        final bgd = db.getAoiById('BGD')!;
        final snapshot = db.getStatsForAoi(
          aoiId: 'BGD',
          extentYear: 2025,
          netChangeStartYear: 1985,
          netChangeEndYear: 2025,
          alertRefMonth: 'Jan 2026',
          alertTargetMonth: 'Oct 2026',
        )!;
        db.close();
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
        return (bgd: bgd, snapshot: snapshot);
      });
      final bgd = loaded!.bgd;
      final snapshot = loaded.snapshot;

      final container = ProviderContainer(
        overrides: [
          activeAoiStatsProvider.overrideWith((ref) async => snapshot),
        ],
      );
      addTearDown(container.dispose);

      // Select Bangladesh and toggle Mangrove Extent OFF (Mangrove Net Change is already OFF).
      final notifier = container.read(mapStateProvider.notifier);
      notifier.selectAoi(bgd);
      notifier.toggleLayer(GmwLayerId.mangroveExtent);
      expect(
        container
            .read(mapStateProvider)
            .layer(GmwLayerId.mangroveExtent)
            .enabled,
        isFalse,
      );
      expect(
        container
            .read(mapStateProvider)
            .layer(GmwLayerId.mangroveChange)
            .enabled,
        isFalse,
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: GmwTheme.light(),
            home: const Scaffold(
              body: SingleChildScrollView(child: RegionOverviewPanel()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Bangladesh'), findsNothing);
      expect(find.text('Mangrove Extent'), findsNWidgets(2));
      expect(find.textContaining('Mangrove Extent ('), findsNothing);
      expect(find.text('Extent Year'), findsNothing);
      expect(find.text('95% Confidence Interval'), findsNothing);
      expect(find.byKey(const Key('stats_extent_value_box')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('stats_extent_value_box')),
          matching: find.text('428,101 ha'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('stats_extent_ci_lower_box')),
          matching: find.text('95% CI min'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('stats_extent_ci_upper_box')),
          matching: find.text('95% CI max'),
        ),
        findsOneWidget,
      );
      expect(find.text('GMW v4.1.12 1985 - 2025 (30m)'), findsNWidgets(2));
      expect(find.text('GMW Alerts 2019 - Oct-2026 (20m)'), findsOneWidget);
      expect(find.text('Net Change'), findsOneWidget);
      expect(find.text('Net Change %'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('stats_change_net_value_box')),
          matching: find.text('+4,099.5 ha'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('stats_change_net_pct_box')),
          matching: find.text('+0.97%'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('stats_change_gain_box')),
          matching: find.text('Gross Gain'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('stats_change_gain_box')),
          matching: find.text('+30,327.3 ha'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('stats_change_loss_box')),
          matching: find.text('Gross Loss'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('stats_change_loss_box')),
          matching: find.text('-26,227.8 ha'),
        ),
        findsOneWidget,
      );
      for (final label in [
        'Year',
        'Start Year',
        'End Year',
        'Start Date',
        'End Date',
      ]) {
        expect(find.text(label), findsOneWidget);
      }
      for (final key in const [
        Key('stats_extent_year_dropdown'),
        Key('stats_change_start_dropdown'),
        Key('stats_change_end_dropdown'),
        Key('stats_alerts_start_dropdown'),
        Key('stats_alerts_end_dropdown'),
      ]) {
        expect(find.byKey(key), findsOneWidget);
        expect(
          tester.getSize(find.byKey(key)).height,
          greaterThanOrEqualTo(48),
        );
      }
      // Year dropdown and Mangrove Extent value box sit on the same row with
      // matching top/bottom edges and matching labels directly above each box.
      final extentLabelRect = tester.getRect(find.text('Year'));
      final extentRowLabelRect = tester.getRect(
        find.text('Mangrove Extent').last,
      );
      final extentDropdownRect = tester.getRect(
        find.byKey(const Key('stats_extent_year_dropdown')),
      );
      final extentValueBoxRect = tester.getRect(
        find.byKey(const Key('stats_extent_value_box')),
      );
      final ciLowerRect = tester.getRect(
        find.byKey(const Key('stats_extent_ci_lower_box')),
      );
      final ciUpperRect = tester.getRect(
        find.byKey(const Key('stats_extent_ci_upper_box')),
      );
      final changeStartRect = tester.getRect(
        find.byKey(const Key('stats_change_start_dropdown')),
      );
      final alertsStartRect = tester.getRect(
        find.byKey(const Key('stats_alerts_start_dropdown')),
      );
      expect(
        extentDropdownRect.top,
        greaterThanOrEqualTo(extentLabelRect.bottom),
      );
      expect(
        extentValueBoxRect.top,
        greaterThanOrEqualTo(extentRowLabelRect.bottom),
      );
      expect(
        (extentRowLabelRect.top - extentLabelRect.top).abs(),
        lessThan(1.5),
      );
      expect(
        extentValueBoxRect.left,
        greaterThanOrEqualTo(extentDropdownRect.right),
      );
      expect(
        (extentValueBoxRect.top - extentDropdownRect.top).abs(),
        lessThan(1.5),
      );
      expect(
        (extentValueBoxRect.bottom - extentDropdownRect.bottom).abs(),
        lessThan(1.5),
      );
      expect(extentDropdownRect.width, closeTo(changeStartRect.width, 0.5));
      expect(extentDropdownRect.width, closeTo(alertsStartRect.width, 0.5));
      expect(extentValueBoxRect.width, closeTo(extentDropdownRect.width, 0.5));
      expect(ciLowerRect.width, closeTo(extentDropdownRect.width, 0.5));
      expect(ciUpperRect.width, closeTo(extentDropdownRect.width, 0.5));
      expect(ciLowerRect.top, greaterThan(extentValueBoxRect.bottom));
      expect(ciUpperRect.top, closeTo(ciLowerRect.top, 0.5));

      final netBoxRect = tester.getRect(
        find.byKey(const Key('stats_change_net_value_box')),
      );
      final netPctBoxRect = tester.getRect(
        find.byKey(const Key('stats_change_net_pct_box')),
      );
      final gainBoxRect = tester.getRect(
        find.byKey(const Key('stats_change_gain_box')),
      );
      final lossBoxRect = tester.getRect(
        find.byKey(const Key('stats_change_loss_box')),
      );
      expect(netBoxRect.top, greaterThanOrEqualTo(changeStartRect.bottom));
      expect(netPctBoxRect.left, greaterThanOrEqualTo(netBoxRect.right));
      expect((netPctBoxRect.top - netBoxRect.top).abs(), lessThan(1.5));
      expect((netPctBoxRect.bottom - netBoxRect.bottom).abs(), lessThan(1.5));
      expect(netBoxRect.width, closeTo(changeStartRect.width, 0.5));
      expect(netPctBoxRect.width, closeTo(changeStartRect.width, 0.5));
      expect(gainBoxRect.top, greaterThan(netBoxRect.bottom));
      expect(gainBoxRect.width, closeTo(changeStartRect.width, 0.5));
      expect(lossBoxRect.width, closeTo(changeStartRect.width, 0.5));

      expect(find.text('Mangrove Disturbance Alerts'), findsOneWidget);
      expect(find.text('Alerts by Detection Age'), findsNothing);
      expect(find.text('Total'), findsNothing);
      expect(find.text('Number of Alerts'), findsOneWidget);
      expect(find.byKey(const Key('stats_alerts_count_box')), findsOneWidget);
      final alertsCountRect = tester.getRect(
        find.byKey(const Key('stats_alerts_count_box')),
      );
      final chartRect = tester.getRect(
        find.byKey(const Key('alerts_timeseries_chart')),
      );
      expect(alertsCountRect.top, greaterThanOrEqualTo(alertsStartRect.bottom));
      expect(chartRect.top, greaterThan(alertsCountRect.bottom));
      expect(find.byKey(const Key('alerts_timeseries_chart')), findsOneWidget);
      for (final label in ['>24m', '12-24', '6-12', '3-6m', '<3m']) {
        expect(find.text(label), findsOneWidget);
      }

      // Country name and copy-coordinates header are no longer shown in the
      // Stats sheet (coordinates now live in the on-screen map pill).
      expect(find.text(loaded.bgd.name), findsNothing);
      expect(find.byKey(const Key('stats_center_coords')), findsNothing);
      expect(find.byKey(const Key('btn_copy_coords')), findsNothing);

      // Net Change legend sits below the chart and above Animate Change button.
      final netChartRect = tester.getRect(
        find.byKey(const Key('net_change_timeseries_chart')),
      );
      final netLegendRect = tester.getRect(
        find.byKey(const Key('net_change_chart_legend')),
      );
      final animateStatsRect = tester.getRect(
        find.byKey(const Key('btn_animate_change_stats')),
      );
      expect(netLegendRect.top, greaterThanOrEqualTo(netChartRect.bottom));
      expect(animateStatsRect.top, greaterThanOrEqualTo(netLegendRect.bottom));

      // Enable the remaining layers and verify every Stats card uses the
      // harmonized shorthand dataset + resolution subtitle convention.
      notifier.syncAvailableMosaics(const [
        PlanetTfoMosaic(
          name: 'planet_medres_visual_2026-11_mosaic',
          label: 'Nov 2026',
          firstAcquired: '2026-11-01T00:00:00Z',
          lastAcquired: '2026-12-01T00:00:00Z',
        ),
        PlanetTfoMosaic(
          name: 'planet_medres_visual_2026-10_mosaic',
          label: 'Oct 2026',
          firstAcquired: '2026-10-01T00:00:00Z',
          lastAcquired: '2026-11-01T00:00:00Z',
        ),
      ]);
      for (final id in const [
        GmwLayerId.mangroveExtent2020,
        GmwLayerId.monthlyMosaics,
        GmwLayerId.tidalMarshes,
        GmwLayerId.sentinel2Cloudless,
      ]) {
        notifier.toggleLayer(id);
      }
      await tester.pumpAndSettle();

      expect(find.text('GMW v4.1.12 1985 - 2025 (30m)'), findsNWidgets(2));
      expect(find.text('Mangrove Age in 2025'), findsNothing);
      expect(find.text('Years Since Mangrove Loss (2025)'), findsNothing);
      expect(find.text('GMW Alerts 2019 - Oct-2026 (20m)'), findsOneWidget);
      expect(find.text('GMW v4.0.23 2020 (10m)'), findsOneWidget);
      expect(find.byKey(const Key('stats_legend_extent_2020')), findsOneWidget);
      expect(
        find.text('Planet TFO (4.77m) · © Planet Labs PBC'),
        findsOneWidget,
      );
      expect(find.text('4.77m'), findsNothing);
      expect(find.text('Mosaic Month'), findsOneWidget);
      final mosaicDropdownFinder = find.byKey(
        const Key('stats_mosaics_month_dropdown'),
      );
      expect(mosaicDropdownFinder, findsOneWidget);
      expect(
        tester.getSize(mosaicDropdownFinder).height,
        greaterThanOrEqualTo(48),
      );
      final mosaicLabelRect = tester.getRect(find.text('Mosaic Month'));
      final mosaicDropdownRect = tester.getRect(mosaicDropdownFinder);
      expect(
        mosaicDropdownRect.top,
        greaterThanOrEqualTo(mosaicLabelRect.bottom),
      );
      expect(mosaicDropdownRect.width, closeTo(extentDropdownRect.width, 0.5));

      await tester.ensureVisible(mosaicDropdownFinder);
      await tester.pumpAndSettle();
      await tester.tap(mosaicDropdownFinder);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Oct 2026').last);
      await tester.pumpAndSettle();
      expect(
        container
            .read(mapStateProvider)
            .layer(GmwLayerId.monthlyMosaics)
            .primaryPeriodValue,
        'Oct 2026',
      );
      expect(find.text('Global Tidal Marshes 2020 (10m)'), findsOneWidget);
      expect(
        find.byKey(const Key('stats_legend_tidal_marshes')),
        findsOneWidget,
      );
      expect(find.text('10m'), findsNothing);

      // Verify Sentinel-2 Cloudless card appears last with synced Mosaic Year dropdown.
      expect(find.text('Sentinel-2 Cloudless'), findsOneWidget);
      expect(
        find.text('EOX Sentinel-2 Cloudless (10m) · 2018–2025'),
        findsOneWidget,
      );
      expect(find.text('Mosaic Year'), findsOneWidget);
      final s2DropdownFinder = find.byKey(
        const Key('stats_s2_cloudless_year_dropdown'),
      );
      await tester.ensureVisible(s2DropdownFinder);
      await tester.pumpAndSettle();
      await tester.tap(s2DropdownFinder);
      await tester.pumpAndSettle();
      await tester.drag(find.text('2023').last, const Offset(0, -250));
      await tester.pumpAndSettle();
      await tester.tap(find.text('2018').last);
      await tester.pumpAndSettle();
      expect(
        container
            .read(mapStateProvider)
            .layer(GmwLayerId.sentinel2Cloudless)
            .primaryPeriodValue,
        '2018',
      );
    },
  );

  testWidgets(
    'RegionOverviewPanel updates Mangrove extent in <year> row when Extent Year changes',
    (WidgetTester tester) async {
      final loaded = await tester.runAsync(() async {
        final tempDir = await Directory.systemTemp.createTemp('gmw_stats_yr_');
        final db = GmwStatsDatabase(
          documentsDirectoryProvider: () async => tempDir,
          assetBundle: _DiskAssetBundle(),
        );
        await db.initialize();
        final bgd = db.getAoiById('BGD')!;
        final snap2025 = db.getStatsForAoi(
          aoiId: 'BGD',
          extentYear: 2025,
          netChangeStartYear: 1985,
          netChangeEndYear: 2025,
          alertRefMonth: 'Jan 2026',
          alertTargetMonth: 'Oct 2026',
        )!;
        final snap2020 = db.getStatsForAoi(
          aoiId: 'BGD',
          extentYear: 2020,
          netChangeStartYear: 1985,
          netChangeEndYear: 2025,
          alertRefMonth: 'Jan 2026',
          alertTargetMonth: 'Oct 2026',
        )!;
        db.close();
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
        return (bgd: bgd, snap2025: snap2025, snap2020: snap2020);
      });

      final container = ProviderContainer(
        overrides: [
          activeAoiStatsProvider.overrideWith((ref) async {
            final yearStr =
                ref
                    .watch(mapStateProvider)
                    .layer(GmwLayerId.mangroveExtent)
                    .primaryPeriodValue ??
                '2025';
            final year = int.tryParse(yearStr.split(' ').first) ?? 2025;
            return year == 2020 ? loaded!.snap2020 : loaded!.snap2025;
          }),
        ],
      );
      addTearDown(container.dispose);

      container.read(mapStateProvider.notifier).selectAoi(loaded!.bgd);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: GmwTheme.light(),
            home: const Scaffold(
              body: SingleChildScrollView(child: RegionOverviewPanel()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byKey(const Key('stats_extent_value_box')),
          matching: find.text(loaded.snap2025.formattedExtent),
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('stats_extent_year_dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('2020').last);
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byKey(const Key('stats_extent_value_box')),
          matching: find.text(loaded.snap2020.formattedExtent),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'RegionOverviewPanel fits Indonesia 7-figure extent and 95% CI on narrow phones without overflow',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(720, 1600);
      tester.view.devicePixelRatio = 2.0; // 360x800 logical dp
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final loaded = await tester.runAsync(() async {
        final tempDir = await Directory.systemTemp.createTemp('gmw_stats_idn_');
        final db = GmwStatsDatabase(
          documentsDirectoryProvider: () async => tempDir,
          assetBundle: _DiskAssetBundle(),
        );
        await db.initialize();
        final idn = db.getAoiById('IDN')!;
        final snapshot = db.getStatsForAoi(
          aoiId: 'IDN',
          extentYear: 2025,
          netChangeStartYear: 1985,
          netChangeEndYear: 2025,
          alertRefMonth: 'Jan 2026',
          alertTargetMonth: 'Oct 2026',
        )!;
        db.close();
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
        return (idn: idn, snapshot: snapshot);
      });

      final container = ProviderContainer(
        overrides: [
          activeAoiStatsProvider.overrideWith((ref) async => loaded!.snapshot),
        ],
      );
      addTearDown(container.dispose);
      container.read(mapStateProvider.notifier).selectAoi(loaded!.idn);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: GmwTheme.light(),
            home: const Scaffold(
              body: SingleChildScrollView(
                padding: EdgeInsets.all(16),
                child: RegionOverviewPanel(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Indonesia'), findsNothing);
      expect(find.text('3,146,544 ha'), findsOneWidget);
      expect(find.text('2,934,772 ha'), findsOneWidget);
      expect(find.text('3,448,602 ha'), findsOneWidget);
      expect(find.text('95% CI min'), findsOneWidget);
      expect(find.text('95% CI max'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('stats_change_net_pct_box')),
          matching: find.text('-6.10%'),
        ),
        findsOneWidget,
      );

      // Verify Mangrove Net Change diverging bar + Net result line chart.
      final idnSeries = loaded.snapshot.netChangeYearlySeries;
      expect(idnSeries.length, 41);
      expect(idnSeries.first.year, 1985);
      expect(idnSeries.first.cumulativeNetHa, 0.0);
      expect(idnSeries.last.year, 2025);
      expect(
        idnSeries.last.cumulativeNetHa,
        closeTo(loaded.snapshot.netChangeHa, 0.01),
      );
      expect(idnSeries.any((p) => p.annualGainHa > 0), isTrue);
      expect(idnSeries.any((p) => p.annualLossHa < 0), isTrue);

      final chartFinder = find.byKey(const Key('net_change_timeseries_chart'));
      final legendFinder = find.byKey(const Key('net_change_chart_legend'));
      expect(chartFinder, findsOneWidget);
      expect(legendFinder, findsOneWidget);
      expect(
        find.descendant(of: legendFinder, matching: find.text('Gain')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: legendFinder, matching: find.text('Loss')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: legendFinder, matching: find.text('Net result')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: chartFinder, matching: find.text('ha')),
        findsOneWidget,
      );
    },
  );

  test('getStatsForAoi builds annual gain/loss & cumulative net change series for Bangladesh', () async {
    final tempDir = await Directory.systemTemp.createTemp('gmw_stats_bgd_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final db = GmwStatsDatabase(
      documentsDirectoryProvider: () async => tempDir,
      assetBundle: _DiskAssetBundle(),
    );
    await db.initialize();
    addTearDown(db.close);

    final bgd = db.getStatsForAoi(
      aoiId: 'BGD',
      extentYear: 2025,
      netChangeStartYear: 2015,
      netChangeEndYear: 2025,
      alertRefMonth: 'Jan 2020',
      alertTargetMonth: 'Oct 2026',
    )!;

    expect(bgd.netChangeYearlySeries.length, 11);
    expect(bgd.netChangeYearlySeries.first.year, 2015);
    expect(bgd.netChangeYearlySeries.first.annualGainHa, 0.0);
    expect(bgd.netChangeYearlySeries.first.annualLossHa, 0.0);
    expect(bgd.netChangeYearlySeries.first.cumulativeNetHa, 0.0);
    expect(bgd.netChangeYearlySeries.last.year, 2025);
    expect(
      bgd.netChangeYearlySeries.last.cumulativeNetHa,
      closeTo(bgd.netChangeHa, 0.01),
    );
    for (final point in bgd.netChangeYearlySeries.skip(1)) {
      expect(point.annualGainHa, greaterThanOrEqualTo(0.0));
      expect(point.annualLossHa, lessThanOrEqualTo(0.0));
    }
  });

  test(
    'tight dynamic y-axis bounds fit Net Change and Alerts peaks closely',
    () {
      // Indonesia 1985-2025: maxGain ~57.6k, minCum ~-263.8k -> +60k / -270k.
      final idnBounds = computeTightNetChangeAxisBounds(
        rawMin: -263794.2,
        rawMax: 57587.7,
      );
      expect(idnBounds.yMax, 60000.0);
      expect(idnBounds.yMin, -270000.0);

      // Bangladesh 2015-2025: maxCum ~3.19k, minLoss ~-4.0k -> +3,200 / -4,000.
      final bgdBounds = computeTightNetChangeAxisBounds(
        rawMin: -3995.3,
        rawMax: 3193.5,
      );
      expect(bgdBounds.yMax, 3200.0);
      expect(bgdBounds.yMin, -4000.0);

      // Disturbance Alerts tight peaks (Brazil, Bangladesh, Indonesia).
      expect(computeTightAlertsYMax(1078), 1100.0);
      expect(computeTightAlertsYMax(4034), 4100.0);
      expect(computeTightAlertsYMax(6589), 7000.0);
      expect(computeTightAlertsYMax(0), 10.0);
    },
  );
}
