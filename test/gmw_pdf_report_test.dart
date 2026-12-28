import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gmw_mobile/core/constants/gmw_aois.dart';
import 'package:gmw_mobile/core/theme/gmw_theme.dart';
import 'package:gmw_mobile/features/map/models/map_layer_state.dart';
import 'package:gmw_mobile/features/map/widgets/region_overview_panel.dart';
import 'package:gmw_mobile/features/stats/providers/stats_provider.dart';
import 'package:gmw_mobile/features/stats/services/gmw_pdf_report_builder.dart';
import 'package:gmw_mobile/features/stats/services/gmw_stats_database.dart';
import 'package:gmw_mobile/features/stats/services/report_map_cropper.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:pdf/widgets.dart' as pw;

class _DiskAssetBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    final bytes = await File(key).readAsBytes();
    return ByteData.sublistView(bytes);
  }
}

Uint8List _makeTestPng(int width, int height) {
  final image = img.Image(width: width, height: height);
  // Fill outer border teal and center square lime so crop centering is verifiable.
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final isCenter =
          (x - width / 2).abs() < width * 0.15 &&
          (y - height / 2).abs() < height * 0.15;
      if (isCenter) {
        image.setPixelRgba(x, y, 166, 203, 16, 255);
      } else {
        image.setPixelRgba(x, y, 0, 106, 101, 255);
      }
    }
  }
  return Uint8List.fromList(img.encodePng(image));
}

Future<PdfReportFonts> _loadDiskFonts() async {
  ByteData load(String path) =>
      ByteData.sublistView(File(path).readAsBytesSync());
  return PdfReportFonts(
    regular: pw.Font.ttf(load('assets/fonts/OpenSans-Regular.ttf')),
    bold: pw.Font.ttf(load('assets/fonts/OpenSans-Bold.ttf')),
    mono: pw.Font.ttf(load('assets/fonts/SpaceMono-Regular.ttf')),
  );
}

int _countPdfPages(Uint8List pdfBytes) {
  final content = latin1.decode(pdfBytes);
  return RegExp(r'/Type\s*/Page(?!s)\b').allMatches(content).length;
}

void main() {
  test('cropAndResizeMapToSquare center-crops landscape, portrait, and square PNGs', () {
    for (final (w, h) in [(400, 200), (200, 400), (300, 300)]) {
      final raw = _makeTestPng(w, h);
      final out = cropAndResizeMapToSquare(raw, targetSize: 256);
      final decoded = img.decodePng(out);
      expect(decoded, isNotNull);
      expect(decoded!.width, 256);
      expect(decoded.height, 256);

      // Center pixel must remain lime (166, 203, 16).
      final center = decoded.getPixel(128, 128);
      expect(center.r.round(), closeTo(166, 4));
      expect(center.g.round(), closeTo(203, 4));
      expect(center.b.round(), closeTo(16, 4));
    }
  });

  test('computeMapScaleBar returns valid metric labels and bounded widths', () {
    final z5 = computeMapScaleBar(
      lat: 0.0,
      zoom: 5.0,
      cropLogicalWidthDp: 390.0,
      renderedMapWidthPt: 344.0,
      maxBarWidthPt: 92.0,
    );
    expect(z5.label, endsWith(' km'));
    expect(z5.widthPt, inInclusiveRange(18.0, 92.0));

    final z14 = computeMapScaleBar(
      lat: 22.15,
      zoom: 14.0,
      cropLogicalWidthDp: 390.0,
      renderedMapWidthPt: 344.0,
      maxBarWidthPt: 92.0,
    );
    expect(z14.label.endsWith(' m') || z14.label.endsWith(' km'), isTrue);
    expect(z14.widthPt, inInclusiveRange(18.0, 92.0));
  });

  test(
    'buildGmwPdfReport produces strictly 1-page A4 PDF with Alerts ON and OFF',
    () async {
      final tempDir = await Directory.systemTemp.createTemp('gmw_pdf_test_');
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

      final stats = db.getStatsForAoi(
        aoiId: gmwDefaultBangladeshAoi.id,
        extentYear: 2025,
        netChangeStartYear: 1985,
        netChangeEndYear: 2025,
        alertRefMonth: '2020-01',
        alertTargetMonth: '2026-10',
      );
      expect(stats, isNotNull);

      final fonts = await _loadDiskFonts();
      final mapPng = _makeTestPng(600, 600);
      final generatedAt = DateTime(2026, 12, 28, 14, 30);

      final pdfOn = await buildGmwPdfReport(
        GmwPdfReportInput(
          aoi: stats!.aoi,
          stats: stats,
          squareMapPngBytes: mapPng,
          centerLat: 22.1523,
          centerLon: 89.2548,
          zoom: 8.2,
          bearingDegrees: 18.0,
          cropLogicalWidthDp: 390.0,
          basemapAttribution: '© Protomaps · © OSM',
          enabledLayers: const [
            PdfReportLegendLayer(
              id: GmwLayerId.deforestationAlerts,
              title: 'Mangrove Disturbance Alerts',
              periodSummary: 'Jan 2020–Oct 2026',
              opacity: 1.0,
            ),
            PdfReportLegendLayer(
              id: GmwLayerId.mangroveExtent,
              title: 'Mangrove Extent',
              periodSummary: '2025',
              opacity: 0.9,
            ),
            PdfReportLegendLayer(
              id: GmwLayerId.mangroveChange,
              title: 'Mangrove Net Change',
              periodSummary: '1985–2025',
              opacity: 1.0,
            ),
            PdfReportLegendLayer(
              id: GmwLayerId.tidalMarshes,
              title: 'Tidal Marshes',
              periodSummary: '2020',
              opacity: 0.75,
            ),
          ],
          extentYearLabel: '2025',
          netChangePeriodLabel: '1985 – 2025',
          alertsEnabled: true,
          alertsSubtitle: 'GMW Alerts 2019 - Oct-2026 (20m)',
          alertsPeriodLabel: 'Jan 2020 – Oct 2026',
          mosaicsEnabled: false,
          sentinel2Enabled: false,
          tidalMarshesEnabled: true,
          basemap: BasemapMode.light,
          hasMapboxToken: false,
          isOnline: true,
          generatedAt: generatedAt,
          fonts: fonts,
        ),
      );
      expect(latin1.decode(pdfOn.sublist(0, 5)), '%PDF-');
      expect(_countPdfPages(pdfOn), 1);

      final pdfOff = await buildGmwPdfReport(
        GmwPdfReportInput(
          aoi: stats.aoi,
          stats: stats,
          squareMapPngBytes: mapPng,
          centerLat: 22.1523,
          centerLon: 89.2548,
          zoom: 8.2,
          bearingDegrees: 0.0,
          cropLogicalWidthDp: 390.0,
          basemapAttribution: '© Protomaps · © OSM',
          enabledLayers: const [
            PdfReportLegendLayer(
              id: GmwLayerId.mangroveExtent,
              title: 'Mangrove Extent',
              periodSummary: '2025',
              opacity: 1.0,
            ),
            PdfReportLegendLayer(
              id: GmwLayerId.mangroveChange,
              title: 'Mangrove Net Change',
              periodSummary: '1985–2025',
              opacity: 1.0,
            ),
          ],
          extentYearLabel: '2025',
          netChangePeriodLabel: '1985 – 2025',
          alertsEnabled: false,
          alertsSubtitle: 'GMW Alerts 2019 - Oct-2026 (20m)',
          alertsPeriodLabel: 'Jan 2020 – Oct 2026',
          mosaicsEnabled: false,
          sentinel2Enabled: false,
          tidalMarshesEnabled: false,
          basemap: BasemapMode.light,
          hasMapboxToken: false,
          isOnline: true,
          generatedAt: generatedAt,
          fonts: fonts,
        ),
      );
      expect(latin1.decode(pdfOff.sublist(0, 5)), '%PDF-');
      expect(_countPdfPages(pdfOff), 1);

      // Write preview PDFs only when explicitly requested via env var.
      if (Platform.environment['GMW_WRITE_VERIFY_PDFS'] == '1') {
        await File('/tmp/gmw_pdf_verify_on.pdf').writeAsBytes(pdfOn);
        await File('/tmp/gmw_pdf_verify_off.pdf').writeAsBytes(pdfOff);
      }
    },
  );

  testWidgets(
    'RegionOverviewPanel renders Download Report button directly below subtitle',
    (WidgetTester tester) async {
      final container = ProviderContainer(
        overrides: [activeAoiStatsProvider.overrideWith((ref) async => null)],
      );
      addTearDown(container.dispose);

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

      final subtitleFinder = find.text('Analytics and reports');
      final buttonFinder = find.byKey(const Key('btn_download_report'));
      expect(subtitleFinder, findsOneWidget);
      expect(buttonFinder, findsOneWidget);
      expect(find.text('Download Report'), findsOneWidget);

      final subtitleRect = tester.getRect(subtitleFinder);
      final buttonRect = tester.getRect(buttonFinder);
      expect(buttonRect.top, greaterThanOrEqualTo(subtitleRect.bottom));
    },
  );
}
