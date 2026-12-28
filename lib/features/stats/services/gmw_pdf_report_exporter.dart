import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gmw_mobile/core/config/basemap_config.dart';
import 'package:gmw_mobile/core/connectivity/connectivity_service.dart';
import 'package:gmw_mobile/features/map/models/map_layer_state.dart';
import 'package:gmw_mobile/features/map/providers/map_state_provider.dart';
import 'package:gmw_mobile/features/map/services/map_snapshot_bridge.dart';
import 'package:gmw_mobile/features/offline_packs/providers/offline_packs_provider.dart';
import 'package:gmw_mobile/features/stats/providers/stats_provider.dart';
import 'package:gmw_mobile/features/stats/services/gmw_pdf_report_builder.dart';
import 'package:gmw_mobile/features/stats/services/report_file_saver.dart';
import 'package:gmw_mobile/features/stats/services/report_map_cropper_runner.dart';
import 'package:pdf/widgets.dart' as pw;

/// Tracks whether a PDF report export is currently running.
class ReportExportingNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void setExporting(bool value) {
    state = value;
  }
}

final reportExportingProvider = NotifierProvider<ReportExportingNotifier, bool>(
  ReportExportingNotifier.new,
);

/// Summary returned after a successful PDF report export.
class ReportExportResult {
  const ReportExportResult({required this.outcome, required this.sizeBytes});

  final ReportSaveOutcome outcome;
  final int sizeBytes;
}

/// Orchestrates live 1:1 map snapshot capture, single-page A4 PDF generation,
/// and cross-platform save/share.
class GmwPdfReportExporter {
  const GmwPdfReportExporter._();

  static const BasemapConfig _basemapConfig = BasemapConfig.fromEnvironment();
  static PdfReportFonts? _cachedFonts;

  static Future<PdfReportFonts> _loadFonts() async {
    final cached = _cachedFonts;
    if (cached != null) return cached;

    final regularData = await rootBundle.load(
      'assets/fonts/OpenSans-Regular.ttf',
    );
    final boldData = await rootBundle.load('assets/fonts/OpenSans-Bold.ttf');
    final monoData = await rootBundle.load(
      'assets/fonts/SpaceMono-Regular.ttf',
    );

    final fonts = PdfReportFonts(
      regular: pw.Font.ttf(regularData),
      bold: pw.Font.ttf(boldData),
      mono: pw.Font.ttf(monoData),
    );
    _cachedFonts = fonts;
    return fonts;
  }

  static Future<ReportExportResult> exportReport({
    required WidgetRef ref,
    Rect? sharePositionOrigin,
  }) async {
    final exportingNotifier = ref.read(reportExportingProvider.notifier);
    if (ref.read(reportExportingProvider)) {
      throw StateError('A report export is already in progress.');
    }

    final snapshotSource = ref.read(mapSnapshotBridgeProvider).source;
    if (snapshotSource == null) {
      throw StateError('Map view is not ready yet. Please try again.');
    }

    exportingNotifier.setExporting(true);
    try {
      final mapState = ref.read(mapStateProvider);
      final stats = ref.read(activeAoiStatsProvider).asData?.value;
      final liveCenter = ref.read(mapCenterProvider);
      final liveBearing = ref.read(mapBearingProvider);
      final liveZoom = ref.read(mapZoomProvider);
      final connectivity =
          ref.read(connectivityStatusProvider).asData?.value ??
          ConnectivityService.initialStatus;
      final offlineSources = ref.read(localPackPmTilesProvider).asData?.value;

      final pixelRatio = math.min(snapshotSource.devicePixelRatio, 2.0);
      final rawMapPng = await snapshotSource.takeSnapshot(
        pixelRatio: pixelRatio,
      );
      if (rawMapPng == null || rawMapPng.isEmpty) {
        throw StateError('Unable to capture the current map view.');
      }

      final squareMapPng = await cropAndResizeMapToSquareAsync(
        rawMapPng,
        targetSize: 1024,
      );
      final fonts = await _loadFonts();

      final logicalSize = snapshotSource.logicalSize;
      final cropLogicalWidthDp = logicalSize != null
          ? math.min(logicalSize.width, logicalSize.height)
          : 390.0;

      final isOnline = connectivity == ConnectivityStatus.online;
      final basemapAttr = _resolveBasemapAttribution(
        basemap: mapState.basemap,
        isOnline: isOnline,
        hasOfflineBasemap: offlineSources?.basemap != null,
        hasOfflineVectorBasemap: offlineSources?.vectorBasemap != null,
      );

      final extentLayer = mapState.layer(GmwLayerId.mangroveExtent);
      final changeLayer = mapState.layer(GmwLayerId.mangroveChange);
      final alertsLayer = mapState.layer(GmwLayerId.deforestationAlerts);
      final mosaicsLayer = mapState.layer(GmwLayerId.monthlyMosaics);
      final sentinel2Layer = mapState.layer(GmwLayerId.sentinel2Cloudless);
      final tidalLayer = mapState.layer(GmwLayerId.tidalMarshes);

      final showMonthlyMosaics = !kIsWeb || _basemapConfig.hasPlanetTfoApiKey;
      final enabledLayers = <PdfReportLegendLayer>[
        for (final id in mapState.layerOrder)
          if (mapState.layer(id).enabled &&
              (showMonthlyMosaics || id != GmwLayerId.monthlyMosaics))
            _buildLegendEntry(mapState.layer(id)),
      ];

      final extentYearLabel = _cleanYearLabel(
        extentLayer.primaryPeriodValue ??
            stats?.extentYear.toString() ??
            '2025',
      );
      final netChangePeriodLabel =
          '${changeLayer.primaryPeriodValue ?? stats?.netChangeStartYear ?? 1985} – '
          '${changeLayer.secondaryPeriodValue ?? stats?.netChangeEndYear ?? 2025}';
      final alertsPeriodLabel =
          '${alertsLayer.primaryPeriodValue ?? 'Jan 2020'} – '
          '${alertsLayer.secondaryPeriodValue ?? 'Oct 2026'}';

      final now = DateTime.now();
      final input = GmwPdfReportInput(
        aoi: mapState.activeAoi,
        stats: stats,
        squareMapPngBytes: squareMapPng,
        centerLat: liveCenter?.lat ?? mapState.activeAoi.lat,
        centerLon: liveCenter?.lon ?? mapState.activeAoi.lon,
        zoom: liveZoom ?? mapState.activeAoi.defaultZoom,
        bearingDegrees: liveBearing,
        cropLogicalWidthDp: cropLogicalWidthDp,
        basemapAttribution: basemapAttr,
        enabledLayers: enabledLayers,
        extentYearLabel: extentYearLabel,
        netChangePeriodLabel: netChangePeriodLabel,
        alertsEnabled: alertsLayer.enabled,
        alertsSubtitle: alertsLayer.subtitle,
        alertsPeriodLabel: alertsPeriodLabel,
        mosaicsEnabled: mosaicsLayer.enabled && showMonthlyMosaics,
        sentinel2Enabled: sentinel2Layer.enabled,
        tidalMarshesEnabled: tidalLayer.enabled,
        basemap: mapState.basemap,
        hasMapboxToken: _basemapConfig.hasMapboxToken,
        isOnline: isOnline,
        generatedAt: now,
        fonts: fonts,
      );

      final pdfBytes = await buildGmwPdfReport(input);
      final dateStamp =
          '${now.year.toString().padLeft(4, '0')}'
          '${now.month.toString().padLeft(2, '0')}'
          '${now.day.toString().padLeft(2, '0')}';
      final safeAoiId = mapState.activeAoi.id.toLowerCase().replaceAll(
        RegExp(r'[^a-z0-9_-]'),
        '_',
      );
      final fileName = 'gmw_report_${safeAoiId}_$dateStamp.pdf';

      final outcome = await saveOrSharePdfReport(
        bytes: pdfBytes,
        fileName: fileName,
        countryName: mapState.activeAoi.name,
        sharePositionOrigin: sharePositionOrigin,
      );

      return ReportExportResult(outcome: outcome, sizeBytes: pdfBytes.length);
    } finally {
      exportingNotifier.setExporting(false);
    }
  }

  static PdfReportLegendLayer _buildLegendEntry(MapLayerConfig config) {
    final periodSummary = switch (config.id) {
      GmwLayerId.mangroveExtent => _cleanYearLabel(
        config.primaryPeriodValue ?? '2025',
      ),
      GmwLayerId.mangroveExtent2020 => '2020',
      GmwLayerId.mangroveChange =>
        '${config.primaryPeriodValue ?? '1985'}–${config.secondaryPeriodValue ?? '2025'}',
      GmwLayerId.deforestationAlerts =>
        '${config.primaryPeriodValue ?? 'Jan 2020'}–${config.secondaryPeriodValue ?? 'Oct 2026'}',
      GmwLayerId.monthlyMosaics => config.primaryPeriodValue ?? 'Latest',
      GmwLayerId.tidalMarshes => '2020',
      GmwLayerId.sentinel2Cloudless =>
        config.primaryPeriodValue ?? '${BasemapConfig.eoxLatestYear}',
    };

    return PdfReportLegendLayer(
      id: config.id,
      title: config.title,
      periodSummary: periodSummary,
      opacity: config.opacity,
    );
  }

  static String _cleanYearLabel(String raw) =>
      raw.replaceAll(' (Latest)', '').trim();

  static String _resolveBasemapAttribution({
    required BasemapMode basemap,
    required bool isOnline,
    required bool hasOfflineBasemap,
    required bool hasOfflineVectorBasemap,
  }) {
    if (isOnline) {
      return switch (basemap) {
        BasemapMode.satellite =>
          _basemapConfig.hasMapboxToken
              ? '© Mapbox · © OSM'
              : 'EOxCloudless 2025 · Sentinel-2',
        BasemapMode.light || BasemapMode.dark => '© Protomaps · © OSM',
      };
    }
    if (basemap == BasemapMode.satellite && hasOfflineBasemap) {
      return 'EOxCloudless 2025 · Sentinel-2';
    }
    if ((basemap == BasemapMode.light || basemap == BasemapMode.dark) &&
        hasOfflineVectorBasemap) {
      return '© Protomaps · © OSM';
    }
    return 'Global Mangrove Watch';
  }
}
