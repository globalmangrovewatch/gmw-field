import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gmw_mobile/core/connectivity/connectivity_service.dart';
import 'package:gmw_mobile/core/constants/gmw_aois.dart';
import 'package:gmw_mobile/core/theme/gmw_theme.dart';
import 'package:gmw_mobile/features/map/providers/change_animation_provider.dart';
import 'package:gmw_mobile/features/map/screens/map_screen.dart';
import 'package:gmw_mobile/features/map/services/change_animation_exporter.dart';
import 'package:gmw_mobile/features/map/services/change_animation_gif_composer.dart';
import 'package:gmw_mobile/features/map/services/gif_file_saver.dart';
import 'package:gmw_mobile/features/map/services/map_snapshot_bridge.dart';
import 'package:gmw_mobile/features/offline_packs/models/offline_pack.dart';
import 'package:gmw_mobile/features/offline_packs/providers/offline_packs_provider.dart';
import 'package:gmw_mobile/features/stats/providers/stats_provider.dart';
import 'package:image/image.dart' as img;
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

Uint8List _solidPng(int width, int height, int r, int g, int b, [int a = 255]) {
  final image = img.Image(width: width, height: height, numChannels: 4);
  img.fill(image, color: img.ColorRgba8(r, g, b, a));
  return Uint8List.fromList(img.encodePng(image));
}

/// Extracts Graphic Control Extension delay values (in 1/100 sec) from raw
/// GIF89a bytes in frame order.
List<int> _readGifGceDelaysCs(Uint8List bytes) {
  final delays = <int>[];
  for (var i = 0; i + 7 < bytes.length; i++) {
    if (bytes[i] == 0x21 && bytes[i + 1] == 0xF9 && bytes[i + 2] == 0x04) {
      final delay = bytes[i + 4] | (bytes[i + 5] << 8);
      delays.add(delay);
    }
  }
  return delays;
}

class _FakeMapSnapshotSource implements MapSnapshotSource {
  _FakeMapSnapshotSource({this.shouldThrow = false});

  final bool shouldThrow;
  final List<double?> capturedPixelRatios = <double?>[];
  int captureCount = 0;

  @override
  Size? get logicalSize => const Size(400, 300);

  @override
  double get devicePixelRatio => 1.0;

  @override
  Future<Uint8List?> takeSnapshot({double? pixelRatio}) async {
    capturedPixelRatios.add(pixelRatio);
    captureCount++;
    if (shouldThrow) {
      throw StateError('Simulated snapshot failure');
    }
    return _solidPng(
      400,
      300,
      (captureCount * 60) % 255,
      140,
      (220 - captureCount * 40).clamp(0, 255),
    );
  }

  @override
  Future<void> waitForNextRenderFrame({
    Duration timeout = const Duration(milliseconds: 300),
  }) async {}
}

void main() {
  test('composeAndEncodeGif builds valid looping GIF89a with composited bar and expected frame delays', () {
    final mapFrames = [
      _solidPng(400, 300, 10, 120, 110),
      _solidPng(400, 300, 166, 203, 16),
      _solidPng(400, 300, 235, 98, 64),
    ];
    final barPng = _solidPng(320, 64, 24, 24, 28, 220);

    final encoded = composeAndEncodeGif(
      frames: [
        GifFramePayload(
          mapPngBytes: mapFrames[0],
          barPngBytes: barPng,
          durationMs: 550,
        ),
        GifFramePayload(
          mapPngBytes: mapFrames[1],
          barPngBytes: barPng,
          durationMs: 550,
        ),
        GifFramePayload(
          mapPngBytes: mapFrames[2],
          barPngBytes: barPng,
          durationMs: 3000,
        ),
      ],
      maxLongestEdge: 720,
    );

    expect(encoded.length, greaterThan(6));
    expect(String.fromCharCodes(encoded.sublist(0, 6)), 'GIF89a');

    final delays = _readGifGceDelaysCs(encoded);
    expect(delays, [55, 55, 300]);

    final decoded = img.decodeGif(encoded);
    expect(decoded, isNotNull);
    expect(decoded!.numFrames, 3);
    expect(decoded.width, 400);
    expect(decoded.height, 300);

    // Top-left map pixels differ across frames.
    final f0Top = decoded.frames[0].getPixel(10, 10);
    final f1Top = decoded.frames[1].getPixel(10, 10);
    final f2Top = decoded.frames[2].getPixel(10, 10);
    expect(f0Top.r != f1Top.r || f0Top.g != f1Top.g, isTrue);
    expect(f1Top.r != f2Top.r || f1Top.g != f2Top.g, isTrue);

    // Bottom-center shows the dark composited bar overlay instead of map green.
    final f1Bar = decoded.frames[1].getPixel(200, 260);
    expect(f1Bar.r, lessThan(80));
    expect(f1Bar.g, lessThan(80));
  });

  for (final viewport in [const Size(390, 844), const Size(1280, 800)]) {
    testWidgets(
      'ChangeAnimationBar places >=48dp export GIF button below endYear without overflow at ${viewport.width.toInt()}x${viewport.height.toInt()}',
      (WidgetTester tester) async {
        tester.view.physicalSize = viewport;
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

        container
            .read(changeAnimationProvider.notifier)
            .startAnimation(startYear: 2015, endYear: 2025);
        await tester.pumpAndSettle();

        final exportBtn = find.byKey(const Key('btn_anim_export_gif'));
        final endYearLabel = find.byKey(const Key('anim_end_year_label'));
        expect(exportBtn, findsOneWidget);
        expect(endYearLabel, findsOneWidget);

        final btnRect = tester.getRect(exportBtn);
        final endYearRect = tester.getRect(endYearLabel);

        expect(btnRect.width, greaterThanOrEqualTo(48));
        expect(btnRect.height, greaterThanOrEqualTo(48));
        expect(btnRect.top, greaterThanOrEqualTo(endYearRect.bottom - 4));
        expect((btnRect.right - endYearRect.right).abs(), lessThan(24));
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'exporting GIF captures all frames, saves GIF89a, resets progress, and restores currentYear',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final fakeSource = _FakeMapSnapshotSource();
      String? savedFileName;
      Uint8List? savedBytes;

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
          gifEncodeFnProvider.overrideWithValue(({
            required frames,
            int maxLongestEdge = 720,
            int samplingFactor = 15,
            void Function(int encodedCount, int totalCount)? onFrameEncoded,
            bool Function()? isCancelled,
          }) async {
            onFrameEncoded?.call(frames.length, frames.length);
            return composeAndEncodeGif(
              frames: frames,
              maxLongestEdge: maxLongestEdge,
              samplingFactor: samplingFactor,
            );
          }),
          gifFileSaverProvider.overrideWithValue(({
            required bytes,
            required fileName,
            sharePositionOrigin,
          }) async {
            savedFileName = fileName;
            savedBytes = bytes;
            return GifSaveOutcome(savedLabel: fileName, didShare: true);
          }),
        ],
      );
      addTearDown(container.dispose);
      container.read(mapSnapshotBridgeProvider).attach(fakeSource);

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

      container
          .read(changeAnimationProvider.notifier)
          .startAnimation(startYear: 2022, endYear: 2024);
      container.read(changeAnimationProvider.notifier).seekYear(2023);
      await tester.pumpAndSettle();

      await tester.runAsync(() async {
        await tester.tap(find.byKey(const Key('btn_anim_export_gif')));
        await tester.pump();
        for (
          var i = 0;
          i < 120 && container.read(changeAnimationExportProvider).isExporting;
          i++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 25));
          await tester.pump();
        }
      });
      await tester.pumpAndSettle();

      expect(fakeSource.captureCount, 3);
      expect(savedFileName, 'gmw_change_2022_2024.gif');
      expect(savedBytes, isNotNull);
      expect(String.fromCharCodes(savedBytes!.sublist(0, 6)), 'GIF89a');
      expect(_readGifGceDelaysCs(savedBytes!), [55, 55, 300]);
      expect(
        container.read(changeAnimationExportProvider).isExporting,
        isFalse,
      );
      expect(container.read(changeAnimationProvider).currentYear, 2023);
      expect(
        find.textContaining('Exported gmw_change_2022_2024.gif'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'export error resets export state, shows SnackBar, and restores original currentYear',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final fakeSource = _FakeMapSnapshotSource(shouldThrow: true);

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
      container.read(mapSnapshotBridgeProvider).attach(fakeSource);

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

      container
          .read(changeAnimationProvider.notifier)
          .startAnimation(startYear: 2022, endYear: 2024);
      container.read(changeAnimationProvider.notifier).seekYear(2023);
      await tester.pumpAndSettle();

      await tester.runAsync(() async {
        await tester.tap(find.byKey(const Key('btn_anim_export_gif')));
        await tester.pump();
        for (
          var i = 0;
          i < 60 && container.read(changeAnimationExportProvider).isExporting;
          i++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 25));
          await tester.pump();
        }
      });
      await tester.pumpAndSettle();

      expect(
        container.read(changeAnimationExportProvider).isExporting,
        isFalse,
      );
      expect(container.read(changeAnimationProvider).currentYear, 2023);
      expect(find.textContaining('GIF export failed:'), findsOneWidget);
    },
  );
}
