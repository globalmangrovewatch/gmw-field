import 'dart:math' as math;
import 'dart:typed_data';

import 'package:gmw_mobile/core/constants/gmw_aois.dart';
import 'package:gmw_mobile/features/map/models/map_layer_state.dart';
import 'package:gmw_mobile/features/map/providers/map_state_provider.dart';
import 'package:gmw_mobile/features/map/widgets/region_overview_panel.dart'
    show computeTightAlertsYMax, computeTightNetChangeAxisBounds;
import 'package:gmw_mobile/features/stats/models/aoi_stats_snapshot.dart';
import 'package:gmw_mobile/features/stats/services/report_map_cropper.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// Embedded TTF fonts used by [buildGmwPdfReport].
class PdfReportFonts {
  const PdfReportFonts({
    required this.regular,
    required this.bold,
    required this.mono,
  });

  final pw.Font regular;
  final pw.Font bold;
  final pw.Font mono;
}

/// Summary of an enabled map overlay layer for the PDF legend panel.
class PdfReportLegendLayer {
  const PdfReportLegendLayer({
    required this.id,
    required this.title,
    required this.periodSummary,
    required this.opacity,
  });

  final GmwLayerId id;
  final String title;
  final String periodSummary;
  final double opacity;
}

/// All inputs required to generate a single-page A4 portrait GMW PDF report.
class GmwPdfReportInput {
  const GmwPdfReportInput({
    required this.aoi,
    required this.stats,
    required this.squareMapPngBytes,
    required this.centerLat,
    required this.centerLon,
    required this.zoom,
    required this.bearingDegrees,
    required this.cropLogicalWidthDp,
    required this.basemapAttribution,
    required this.enabledLayers,
    required this.extentYearLabel,
    required this.netChangePeriodLabel,
    required this.alertsEnabled,
    required this.alertsSubtitle,
    required this.alertsPeriodLabel,
    required this.mosaicsEnabled,
    required this.sentinel2Enabled,
    required this.tidalMarshesEnabled,
    required this.basemap,
    required this.hasMapboxToken,
    required this.isOnline,
    required this.generatedAt,
    this.fonts,
  });

  final AreaOfInterest aoi;
  final AoiStatsSnapshot? stats;
  final Uint8List squareMapPngBytes;
  final double centerLat;
  final double centerLon;
  final double zoom;
  final double bearingDegrees;
  final double cropLogicalWidthDp;
  final String basemapAttribution;
  final List<PdfReportLegendLayer> enabledLayers;
  final String extentYearLabel;
  final String netChangePeriodLabel;
  final bool alertsEnabled;
  final String alertsSubtitle;
  final String alertsPeriodLabel;
  final bool mosaicsEnabled;
  final bool sentinel2Enabled;
  final bool tidalMarshesEnabled;
  final BasemapMode basemap;
  final bool hasMapboxToken;
  final bool isOnline;
  final DateTime generatedAt;
  final PdfReportFonts? fonts;
}

// Brand & neutral palette matching DESIGN.md.
const _cPrimary = PdfColor.fromInt(0xFF006A65);
const _cExtent2020 = PdfColor.fromInt(0xFF00C5BD);
const _cGain = PdfColor.fromInt(0xFFA6CB10);
const _cGainText = PdfColor.fromInt(0xFF6B8506);
const _cLoss = PdfColor.fromInt(0xFFEB6240);
const _cTidalMarsh = PdfColor.fromInt(0xFFC8A96A);
const _cOcean = PdfColor.fromInt(0xFF12689B);
const _cAlertYellow = PdfColor.fromInt(0xFFF5C400);
const _cAlertAmber = PdfColor.fromInt(0xFFD97706);
const _cAlertOrange = PdfColor.fromInt(0xFFEA580C);
const _cAlertRed = PdfColor.fromInt(0xFFDC2626);
const _cAlertMagenta = PdfColor.fromInt(0xFFA21CAF);

const _cInk = PdfColor.fromInt(0xFF0E1A1F);
const _cMuted = PdfColor.fromInt(0xFF52636A);
const _cNetLine = PdfColor.fromInt(0xFF2B2D2F);
const _cSurface = PdfColor.fromInt(0xFFF8FAFB);
const _cTileBg = PdfColor.fromInt(0xFFEDF2F4);
const _cTileBgSubtle = PdfColor.fromInt(0xFFF2F5F6);
const _cBorder = PdfColor.fromInt(0xFFD4DEE2);
const _cGrid = PdfColor.fromInt(0xFFE0E7EA);
const _cWhite = PdfColors.white;

const double _mapSquareSizePt = 385.0;

// Exact normalized 8-dot GMW mark geometry from GmwLogoMark (cx, cy, r).
const List<(double, double, double)> _gmwDots = [
  (0.50, 0.93, 0.056),
  (0.50, 0.10, 0.101),
  (0.18, 0.24, 0.090),
  (0.11, 0.50, 0.079),
  (0.30, 0.74, 0.067),
  (0.73, 0.74, 0.067),
  (0.82, 0.24, 0.090),
  (0.89, 0.50, 0.079),
];

/// Builds a strictly single-page A4 portrait PDF report for the active AOI.
Future<Uint8List> buildGmwPdfReport(GmwPdfReportInput input) async {
  final regular = input.fonts?.regular ?? pw.Font.helvetica();
  final bold = input.fonts?.bold ?? pw.Font.helveticaBold();
  final mono = input.fonts?.mono ?? pw.Font.courier();

  final doc = pw.Document(
    title: 'Global Mangrove Watch — ${input.aoi.name} Report',
    author: 'Global Mangrove Watch Field',
    subject: 'Mangrove Extent, Net Change & Disturbance Alerts',
    theme: pw.ThemeData.withFont(
      base: regular,
      bold: bold,
      fontFallback: [regular],
    ),
  );

  final mapImage = pw.MemoryImage(input.squareMapPngBytes);
  final scaleSpec = computeMapScaleBar(
    lat: input.centerLat,
    zoom: input.zoom,
    cropLogicalWidthDp: input.cropLogicalWidthDp > 0
        ? input.cropLogicalWidthDp
        : 390.0,
    renderedMapWidthPt: _mapSquareSizePt,
    maxBarWidthPt: 76.0,
  );

  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      build: (context) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          _buildHeader(input, bold: bold, regular: regular),
          pw.SizedBox(height: 6),
          pw.Container(height: 1.2, color: _cPrimary),
          pw.SizedBox(height: 10),
          pw.SizedBox(
            height: _mapSquareSizePt,
            child: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                pw.Container(
                  width: _mapSquareSizePt,
                  height: _mapSquareSizePt,
                  decoration: pw.BoxDecoration(
                    border: pw.Border.all(color: _cBorder, width: 0.75),
                    borderRadius: pw.BorderRadius.circular(4),
                  ),
                  child: pw.ClipRRect(
                    horizontalRadius: 3.5,
                    verticalRadius: 3.5,
                    child: pw.Image(
                      mapImage,
                      width: _mapSquareSizePt,
                      height: _mapSquareSizePt,
                      fit: pw.BoxFit.cover,
                    ),
                  ),
                ),
                pw.SizedBox(width: 10),
                pw.Expanded(
                  child: _buildMapSidebar(
                    input,
                    scaleSpec: scaleSpec,
                    bold: bold,
                    regular: regular,
                    mono: mono,
                  ),
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 10),
          pw.Expanded(
            child: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                pw.Expanded(
                  flex: 1,
                  child: _buildExtentCard(input, bold: bold, regular: regular),
                ),
                pw.SizedBox(width: 8),
                pw.Expanded(
                  flex: 2,
                  child: _buildNetChangeCard(
                    input,
                    bold: bold,
                    regular: regular,
                  ),
                ),
                pw.SizedBox(width: 8),
                pw.Expanded(
                  flex: 2,
                  child: input.alertsEnabled
                      ? _buildAlertsCard(input, bold: bold, regular: regular)
                      : pw.SizedBox(),
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 8),
          _buildFooter(input, regular: regular, bold: bold),
        ],
      ),
    ),
  );

  return doc.save();
}

pw.Widget _buildHeader(
  GmwPdfReportInput input, {
  required pw.Font bold,
  required pw.Font regular,
}) {
  final periodParts = <String>[
    'Extent: ${input.extentYearLabel}',
    'Net Change: ${input.netChangePeriodLabel}',
    if (input.alertsEnabled) 'Alerts: ${input.alertsPeriodLabel}',
  ];

  final dt = input.generatedAt;
  final dateStr =
      '${dt.year.toString().padLeft(4, '0')}-'
      '${dt.month.toString().padLeft(2, '0')}-'
      '${dt.day.toString().padLeft(2, '0')} '
      '${dt.hour.toString().padLeft(2, '0')}:'
      '${dt.minute.toString().padLeft(2, '0')}';

  return pw.Row(
    crossAxisAlignment: pw.CrossAxisAlignment.center,
    children: [
      pw.Container(
        width: 28,
        height: 28,
        decoration: pw.BoxDecoration(
          color: _cExtent2020,
          borderRadius: pw.BorderRadius.circular(6),
        ),
        padding: const pw.EdgeInsets.all(4),
        child: pw.CustomPaint(
          size: const PdfPoint(20, 20),
          painter: (canvas, size) {
            canvas.setFillColor(_cWhite);
            for (final (cx, cy, r) in _gmwDots) {
              canvas.drawEllipse(
                cx * size.x,
                (1.0 - cy) * size.y,
                r * size.x,
                r * size.y,
              );
              canvas.fillPath();
            }
          },
        ),
      ),
      pw.SizedBox(width: 9),
      pw.Expanded(
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              input.aoi.name,
              maxLines: 1,
              style: pw.TextStyle(font: bold, fontSize: 15, color: _cInk),
            ),
            pw.SizedBox(height: 1),
            pw.Text(
              periodParts.join('  ·  '),
              maxLines: 1,
              style: pw.TextStyle(font: regular, fontSize: 7.5, color: _cMuted),
            ),
          ],
        ),
      ),
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.end,
        children: [
          pw.Text(
            'Global Mangrove Watch',
            style: pw.TextStyle(font: bold, fontSize: 8.5, color: _cPrimary),
          ),
          pw.SizedBox(height: 1),
          pw.Text(
            'Generated $dateStr',
            style: pw.TextStyle(font: regular, fontSize: 7, color: _cMuted),
          ),
        ],
      ),
    ],
  );
}

pw.Widget _buildMapSidebar(
  GmwPdfReportInput input, {
  required MapScaleBarSpec scaleSpec,
  required pw.Font bold,
  required pw.Font regular,
  required pw.Font mono,
}) {
  final coordsText = formatCoordinatesLabel(
    lat: input.centerLat,
    lon: input.centerLon,
  );

  return pw.Container(
    padding: const pw.EdgeInsets.all(8),
    decoration: pw.BoxDecoration(
      color: _cSurface,
      borderRadius: pw.BorderRadius.circular(6),
      border: pw.Border.all(color: _cBorder, width: 0.75),
    ),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        pw.Text(
          'MAP DETAILS',
          style: pw.TextStyle(font: bold, fontSize: 6.5, color: _cMuted),
        ),
        pw.SizedBox(height: 6),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            _buildNorthArrow(input.bearingDegrees, bold: bold),
            pw.SizedBox(width: 10),
            pw.Expanded(
              child: _buildScaleBar(scaleSpec, bold: bold, regular: regular),
            ),
          ],
        ),
        pw.SizedBox(height: 8),
        pw.Text(
          'Center (lat, lon)',
          style: pw.TextStyle(font: regular, fontSize: 6.5, color: _cMuted),
        ),
        pw.SizedBox(height: 1),
        pw.Text(
          coordsText,
          style: pw.TextStyle(font: mono, fontSize: 7.5, color: _cInk),
        ),
        pw.SizedBox(height: 6),
        pw.Text(
          'Basemap',
          style: pw.TextStyle(font: regular, fontSize: 6.5, color: _cMuted),
        ),
        pw.SizedBox(height: 1),
        pw.Text(
          input.basemapAttribution,
          maxLines: 2,
          style: pw.TextStyle(font: regular, fontSize: 6.8, color: _cInk),
        ),
        pw.SizedBox(height: 8),
        pw.Container(height: 0.6, color: _cBorder),
        pw.SizedBox(height: 8),
        pw.Text(
          'ACTIVE LAYERS',
          style: pw.TextStyle(font: bold, fontSize: 6.5, color: _cMuted),
        ),
        pw.SizedBox(height: 6),
        if (input.enabledLayers.isEmpty)
          pw.Text(
            'No overlay layers enabled',
            style: pw.TextStyle(font: regular, fontSize: 7, color: _cMuted),
          )
        else
          for (var i = 0; i < input.enabledLayers.length; i++) ...[
            _buildLegendRow(
              input.enabledLayers[i],
              bold: bold,
              regular: regular,
            ),
            if (i < input.enabledLayers.length - 1) pw.SizedBox(height: 6),
          ],
      ],
    ),
  );
}

pw.Widget _buildNorthArrow(double bearingDegrees, {required pw.Font bold}) {
  return pw.Column(
    mainAxisSize: pw.MainAxisSize.min,
    children: [
      pw.Text(
        'N',
        style: pw.TextStyle(font: bold, fontSize: 6.5, color: _cInk),
      ),
      pw.SizedBox(height: 1),
      pw.CustomPaint(
        size: const PdfPoint(22, 22),
        painter: (canvas, size) {
          final cx = size.x / 2.0;
          final cy = size.y / 2.0;
          final rad = bearingDegrees * math.pi / 180.0;
          final sinA = math.sin(rad);
          final cosA = math.cos(rad);

          PdfPoint rot(double dx, double dy) =>
              PdfPoint(cx + dx * cosA - dy * sinA, cy + dx * sinA + dy * cosA);

          final tipN = rot(0, 9.5);
          final tipS = rot(0, -9.5);
          final left = rot(-4.0, 0);
          final right = rot(4.0, 0);

          // North half (red)
          canvas
            ..setFillColor(_cAlertRed)
            ..moveTo(tipN.x, tipN.y)
            ..lineTo(right.x, right.y)
            ..lineTo(left.x, left.y)
            ..closePath()
            ..fillPath();

          // South half (slate)
          canvas
            ..setFillColor(_cMuted)
            ..moveTo(tipS.x, tipS.y)
            ..lineTo(right.x, right.y)
            ..lineTo(left.x, left.y)
            ..closePath()
            ..fillPath();

          // Center pivot
          canvas
            ..setFillColor(_cWhite)
            ..drawEllipse(cx, cy, 1.5, 1.5)
            ..fillPath();
        },
      ),
    ],
  );
}

pw.Widget _buildScaleBar(
  MapScaleBarSpec spec, {
  required pw.Font bold,
  required pw.Font regular,
}) {
  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    mainAxisSize: pw.MainAxisSize.min,
    children: [
      pw.Text(
        'Scale (approx.)',
        style: pw.TextStyle(font: regular, fontSize: 6.2, color: _cMuted),
      ),
      pw.SizedBox(height: 3),
      pw.CustomPaint(
        size: PdfPoint(spec.widthPt, 6),
        painter: (canvas, size) {
          canvas
            ..setStrokeColor(_cInk)
            ..setLineWidth(1.0)
            ..moveTo(0, 5)
            ..lineTo(0, 1)
            ..lineTo(size.x, 1)
            ..lineTo(size.x, 5)
            ..strokePath();
          // Alternating half-bar fill for crisp cartographic look
          canvas
            ..setFillColor(_cInk)
            ..drawRect(0, 1, size.x / 2, 2.2)
            ..fillPath();
        },
      ),
      pw.SizedBox(height: 2),
      pw.Text(
        spec.label,
        style: pw.TextStyle(font: bold, fontSize: 7, color: _cInk),
      ),
    ],
  );
}

pw.Widget _buildLegendRow(
  PdfReportLegendLayer layer, {
  required pw.Font bold,
  required pw.Font regular,
}) {
  final opacityPct = '${(layer.opacity * 100).round()}%';
  final detail = layer.periodSummary.isNotEmpty
      ? '${layer.periodSummary} · $opacityPct'
      : opacityPct;

  return pw.Row(
    crossAxisAlignment: pw.CrossAxisAlignment.center,
    children: [
      pw.SizedBox(width: 24, child: _buildLayerSwatch(layer.id)),
      pw.SizedBox(width: 6),
      pw.Expanded(
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              layer.title,
              maxLines: 1,
              style: pw.TextStyle(font: bold, fontSize: 6.9, color: _cInk),
            ),
            pw.Text(
              detail,
              maxLines: 1,
              style: pw.TextStyle(font: regular, fontSize: 6.2, color: _cMuted),
            ),
          ],
        ),
      ),
    ],
  );
}

pw.Widget _buildLayerSwatch(GmwLayerId id) {
  pw.Widget pill(PdfColor color, {double width = 20, double height = 8}) =>
      pw.Container(
        width: width,
        height: height,
        decoration: pw.BoxDecoration(
          color: color,
          borderRadius: pw.BorderRadius.circular(4),
        ),
      );

  return switch (id) {
    GmwLayerId.mangroveExtent => pill(_cPrimary),
    GmwLayerId.mangroveExtent2020 => pill(_cExtent2020),
    GmwLayerId.mangroveChange => pw.Row(
      mainAxisSize: pw.MainAxisSize.min,
      children: [
        pill(_cGain, width: 9.5, height: 8),
        pw.SizedBox(width: 2),
        pill(_cLoss, width: 9.5, height: 8),
      ],
    ),
    GmwLayerId.deforestationAlerts => pw.Row(
      mainAxisSize: pw.MainAxisSize.min,
      children: [
        for (final c in const [
          _cAlertYellow,
          _cAlertAmber,
          _cAlertOrange,
          _cAlertRed,
          _cAlertMagenta,
        ]) ...[
          pw.Container(
            width: 3.6,
            height: 8,
            decoration: pw.BoxDecoration(color: c),
          ),
          if (c != _cAlertMagenta) pw.SizedBox(width: 0.8),
        ],
      ],
    ),
    GmwLayerId.tidalMarshes => pill(_cTidalMarsh),
    GmwLayerId.monthlyMosaics => pill(_cOcean),
    GmwLayerId.sentinel2Cloudless => pill(const PdfColor.fromInt(0xFF475569)),
  };
}

pw.Widget _buildExtentCard(
  GmwPdfReportInput input, {
  required pw.Font bold,
  required pw.Font regular,
}) {
  final stats = input.stats;
  final extentValue = stats?.formattedExtent ?? input.aoi.extentLabel;
  final ciMin = stats?.formattedExtentLower95 ?? '—';
  final ciMax = stats?.formattedExtentUpper95 ?? '—';

  return pw.Container(
    padding: const pw.EdgeInsets.all(7),
    decoration: pw.BoxDecoration(
      color: _cSurface,
      borderRadius: pw.BorderRadius.circular(6),
      border: pw.Border.all(color: _cBorder, width: 0.75),
    ),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        pw.Text(
          'Mangrove Extent',
          maxLines: 1,
          style: pw.TextStyle(font: bold, fontSize: 8.5, color: _cInk),
        ),
        pw.Text(
          'GMW v4.1.12\n1985 - 2025 (30m)',
          style: pw.TextStyle(font: regular, fontSize: 5.8, color: _cMuted),
        ),
        pw.SizedBox(height: 8),
        _metricBox(
          label: 'Year',
          value: input.extentYearLabel,
          valueColor: _cInk,
          bgColor: _cTileBg,
          bold: bold,
          regular: regular,
          valueFontSize: 10.5,
          padding: const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 7),
        ),
        pw.SizedBox(height: 8),
        _metricBox(
          label: 'Mangrove Extent',
          value: extentValue,
          valueColor: _cPrimary,
          bgColor: _cTileBg,
          bold: bold,
          regular: regular,
          valueFontSize: 10.5,
          padding: const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 7),
        ),
        pw.SizedBox(height: 8),
        _metricBox(
          label: '95% CI min',
          value: ciMin,
          valueColor: _cMuted,
          bgColor: _cTileBgSubtle,
          bold: regular,
          regular: regular,
          valueFontSize: 8.5,
          padding: const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 6),
        ),
        pw.SizedBox(height: 8),
        _metricBox(
          label: '95% CI max',
          value: ciMax,
          valueColor: _cMuted,
          bgColor: _cTileBgSubtle,
          bold: regular,
          regular: regular,
          valueFontSize: 8.5,
          padding: const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 6),
        ),
      ],
    ),
  );
}

pw.Widget _buildNetChangeCard(
  GmwPdfReportInput input, {
  required pw.Font bold,
  required pw.Font regular,
}) {
  final stats = input.stats;
  final netValue = stats?.formattedNetChange ?? input.aoi.netChangeLabel;
  final netPct = stats?.formattedNetChangePct ?? '—';
  final gainValue = stats?.formattedGain ?? input.aoi.gainLabel;
  final lossValue = stats?.formattedLoss ?? input.aoi.lossLabel;
  final isPositive = (stats?.netChangeHa ?? 0) >= 0;
  final netColor = isPositive ? _cGainText : _cLoss;
  final series = stats?.netChangeYearlySeries ?? const <NetChangeYearlyPoint>[];

  return pw.Container(
    padding: const pw.EdgeInsets.all(8),
    decoration: pw.BoxDecoration(
      color: _cSurface,
      borderRadius: pw.BorderRadius.circular(6),
      border: pw.Border.all(color: _cBorder, width: 0.75),
    ),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'Mangrove Net Change',
                    maxLines: 1,
                    style: pw.TextStyle(
                      font: bold,
                      fontSize: 8.5,
                      color: _cInk,
                    ),
                  ),
                  pw.Text(
                    'GMW v4.1.12 1985 - 2025 (30m)',
                    style: pw.TextStyle(
                      font: regular,
                      fontSize: 5.8,
                      color: _cMuted,
                    ),
                  ),
                ],
              ),
            ),
            _periodBadge(input.netChangePeriodLabel, regular: regular),
          ],
        ),
        pw.SizedBox(height: 6),
        pw.Row(
          children: [
            pw.Expanded(
              child: _metricBox(
                label: 'Net Change',
                value: netValue,
                valueColor: netColor,
                bgColor: _cTileBg,
                bold: bold,
                regular: regular,
                valueFontSize: 9.2,
              ),
            ),
            pw.SizedBox(width: 5),
            pw.Expanded(
              child: _metricBox(
                label: 'Net Change %',
                value: netPct,
                valueColor: netColor,
                bgColor: _cTileBg,
                bold: bold,
                regular: regular,
                valueFontSize: 9.2,
              ),
            ),
          ],
        ),
        pw.SizedBox(height: 4),
        pw.Row(
          children: [
            pw.Expanded(
              child: _metricBox(
                label: 'Gross Gain',
                value: gainValue,
                valueColor: _cGainText,
                bgColor: _cTileBgSubtle,
                bold: regular,
                regular: regular,
                valueFontSize: 7.5,
                padding: const pw.EdgeInsets.symmetric(
                  horizontal: 6,
                  vertical: 4,
                ),
              ),
            ),
            pw.SizedBox(width: 5),
            pw.Expanded(
              child: _metricBox(
                label: 'Gross Loss',
                value: lossValue,
                valueColor: _cLoss,
                bgColor: _cTileBgSubtle,
                bold: regular,
                regular: regular,
                valueFontSize: 7.5,
                padding: const pw.EdgeInsets.symmetric(
                  horizontal: 6,
                  vertical: 4,
                ),
              ),
            ),
          ],
        ),
        pw.SizedBox(height: 6),
        pw.Expanded(child: _buildNetChangeChart(series, regular: regular)),
        pw.SizedBox(height: 5),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.center,
          children: [
            _legendChip(
              pw.Container(
                width: 4,
                height: 8,
                decoration: pw.BoxDecoration(
                  color: _cGain,
                  borderRadius: pw.BorderRadius.circular(2),
                ),
              ),
              'Gain',
              regular: regular,
            ),
            pw.SizedBox(width: 10),
            _legendChip(
              pw.Container(
                width: 4,
                height: 8,
                decoration: pw.BoxDecoration(
                  color: _cLoss,
                  borderRadius: pw.BorderRadius.circular(2),
                ),
              ),
              'Loss',
              regular: regular,
            ),
            pw.SizedBox(width: 10),
            _legendChip(
              pw.Container(width: 9, height: 1.5, color: _cNetLine),
              'Net result',
              regular: regular,
            ),
          ],
        ),
      ],
    ),
  );
}

pw.Widget _buildAlertsCard(
  GmwPdfReportInput input, {
  required pw.Font bold,
  required pw.Font regular,
}) {
  final stats = input.stats;
  final totalAlerts = stats?.totalAlerts ?? input.aoi.recentAlerts;
  final series = stats?.alertMonthlySeries ?? const <AlertMonthlyPoint>[];

  return pw.Container(
    padding: const pw.EdgeInsets.all(8),
    decoration: pw.BoxDecoration(
      color: _cSurface,
      borderRadius: pw.BorderRadius.circular(6),
      border: pw.Border.all(color: _cBorder, width: 0.75),
    ),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'Mangrove Disturbance Alerts',
                    maxLines: 1,
                    style: pw.TextStyle(
                      font: bold,
                      fontSize: 8.1,
                      color: _cInk,
                    ),
                  ),
                  pw.Text(
                    input.alertsSubtitle,
                    maxLines: 1,
                    style: pw.TextStyle(
                      font: regular,
                      fontSize: 5.8,
                      color: _cMuted,
                    ),
                  ),
                ],
              ),
            ),
            _periodBadge(input.alertsPeriodLabel, regular: regular),
          ],
        ),
        pw.SizedBox(height: 6),
        _metricBox(
          label: 'Number of Alerts',
          value: _formatInt(totalAlerts),
          valueColor: _cAlertRed,
          bgColor: _cTileBg,
          bold: bold,
          regular: regular,
          valueFontSize: 10.5,
        ),
        pw.SizedBox(height: 6),
        pw.Expanded(child: _buildAlertsChart(series, regular: regular)),
        pw.SizedBox(height: 5),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            _legendChip(
              pw.Container(width: 6, height: 6, color: _cAlertYellow),
              '>24m',
              regular: regular,
            ),
            _legendChip(
              pw.Container(width: 6, height: 6, color: _cAlertAmber),
              '12-24',
              regular: regular,
            ),
            _legendChip(
              pw.Container(width: 6, height: 6, color: _cAlertOrange),
              '6-12',
              regular: regular,
            ),
            _legendChip(
              pw.Container(width: 6, height: 6, color: _cAlertRed),
              '3-6m',
              regular: regular,
            ),
            _legendChip(
              pw.Container(width: 6, height: 6, color: _cAlertMagenta),
              '<3m',
              regular: regular,
            ),
          ],
        ),
      ],
    ),
  );
}

pw.Widget _buildNetChangeChart(
  List<NetChangeYearlyPoint> series, {
  required pw.Font regular,
}) {
  if (series.length < 2) {
    return pw.Container(
      alignment: pw.Alignment.center,
      decoration: pw.BoxDecoration(
        color: _cWhite,
        borderRadius: pw.BorderRadius.circular(4),
        border: pw.Border.all(color: _cBorder, width: 0.6),
      ),
      child: pw.Text(
        'No annual net-change series',
        style: pw.TextStyle(font: regular, fontSize: 6.5, color: _cMuted),
      ),
    );
  }

  var rawMax = 0.0;
  var rawMin = 0.0;
  for (final p in series) {
    rawMax = math.max(rawMax, math.max(p.annualGainHa, p.cumulativeNetHa));
    rawMin = math.min(rawMin, math.min(p.annualLossHa, p.cumulativeNetHa));
  }
  final bounds = computeTightNetChangeAxisBounds(
    rawMin: rawMin,
    rawMax: rawMax,
  );
  final yMax = bounds.yMax;
  final yMin = bounds.yMin;
  final ySpan = math.max(1.0, yMax - yMin);
  final useCompactK = math.max(yMax.abs(), yMin.abs()) >= 100000;

  return pw.Container(
    padding: const pw.EdgeInsets.fromLTRB(5, 5, 5, 4),
    decoration: pw.BoxDecoration(
      color: _cWhite,
      borderRadius: pw.BorderRadius.circular(4),
      border: pw.Border.all(color: _cBorder, width: 0.6),
    ),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Text(
            'ha',
            style: pw.TextStyle(font: regular, fontSize: 5.5, color: _cMuted),
          ),
        ),
        pw.SizedBox(height: 1),
        pw.Expanded(
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              pw.Expanded(
                child: pw.CustomPaint(
                  painter: (canvas, size) {
                    final zeroY =
                        ((0.0 - yMin) / ySpan).clamp(0.0, 1.0) * size.y;

                    // Horizontal dashed gridlines at yMax, 0, yMin.
                    for (final tick in [yMax, 0.0, yMin]) {
                      if (tick == yMax && yMax == 0.0) continue;
                      if (tick == yMin && yMin == 0.0) continue;
                      final y =
                          ((tick - yMin) / ySpan).clamp(0.0, 1.0) * size.y;
                      canvas
                        ..setStrokeColor(tick == 0.0 ? _cBorder : _cGrid)
                        ..setLineWidth(tick == 0.0 ? 0.7 : 0.5)
                        ..setLineDashPattern(const [2, 3])
                        ..moveTo(0, y)
                        ..lineTo(size.x, y)
                        ..strokePath();
                    }
                    canvas.setLineDashPattern(const []);

                    // Diverging annual bars.
                    final n = series.length;
                    final slot = size.x / n;
                    final barW = (slot * 0.88).clamp(1.2, 10.0);
                    final half = barW / 2.0;
                    double xFor(int i) =>
                        half + (i / (n - 1)) * math.max(1.0, size.x - barW);

                    for (var i = 1; i < n; i++) {
                      final p = series[i];
                      final cx = xFor(i);
                      if (p.annualGainHa > 0) {
                        final topY =
                            ((p.annualGainHa - yMin) / ySpan).clamp(0.0, 1.0) *
                            size.y;
                        canvas
                          ..setFillColor(_cGain)
                          ..drawRect(cx - half, zeroY, barW, topY - zeroY)
                          ..fillPath();
                      }
                      if (p.annualLossHa < 0) {
                        final botY =
                            ((p.annualLossHa - yMin) / ySpan).clamp(0.0, 1.0) *
                            size.y;
                        canvas
                          ..setFillColor(_cLoss)
                          ..drawRect(cx - half, botY, barW, zeroY - botY)
                          ..fillPath();
                      }
                    }

                    // Cumulative Net result line.
                    canvas
                      ..setStrokeColor(_cNetLine)
                      ..setLineWidth(1.2);
                    for (var i = 0; i < n; i++) {
                      final x = xFor(i);
                      final y =
                          ((series[i].cumulativeNetHa - yMin) / ySpan).clamp(
                            0.0,
                            1.0,
                          ) *
                          size.y;
                      if (i == 0) {
                        canvas.moveTo(x, y);
                      } else {
                        canvas.lineTo(x, y);
                      }
                    }
                    canvas.strokePath();
                  },
                ),
              ),
              pw.SizedBox(width: 4),
              pw.SizedBox(
                width: 28,
                child: pw.LayoutBuilder(
                  builder: (context, constraints) {
                    final h = constraints?.maxHeight ?? 120.0;
                    final zeroFrac = ((0.0 - yMin) / ySpan).clamp(0.0, 1.0);
                    final zeroBottom = (zeroFrac * h - 3.0)
                        .clamp(6.0, math.max(6.0, h - 12.0))
                        .toDouble();
                    return pw.Stack(
                      children: [
                        pw.Positioned(
                          right: 0,
                          top: 0,
                          child: pw.Text(
                            _formatCompactHa(yMax, useCompactK: useCompactK),
                            style: pw.TextStyle(
                              font: regular,
                              fontSize: 5.2,
                              color: _cMuted,
                            ),
                          ),
                        ),
                        if (yMax > 0 && yMin < 0)
                          pw.Positioned(
                            right: 0,
                            bottom: zeroBottom,
                            child: pw.Text(
                              '0',
                              style: pw.TextStyle(
                                font: regular,
                                fontSize: 5.2,
                                color: _cMuted,
                              ),
                            ),
                          ),
                        pw.Positioned(
                          right: 0,
                          bottom: 0,
                          child: pw.Text(
                            _formatCompactHa(yMin, useCompactK: useCompactK),
                            style: pw.TextStyle(
                              font: regular,
                              fontSize: 5.2,
                              color: _cMuted,
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        pw.SizedBox(height: 2),
        pw.Padding(
          padding: const pw.EdgeInsets.only(right: 32),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                '${series.first.year}',
                style: pw.TextStyle(
                  font: regular,
                  fontSize: 5.5,
                  color: _cMuted,
                ),
              ),
              pw.Text(
                '${series[series.length ~/ 2].year}',
                style: pw.TextStyle(
                  font: regular,
                  fontSize: 5.5,
                  color: _cMuted,
                ),
              ),
              pw.Text(
                '${series.last.year}',
                style: pw.TextStyle(
                  font: regular,
                  fontSize: 5.5,
                  color: _cMuted,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

pw.Widget _buildAlertsChart(
  List<AlertMonthlyPoint> series, {
  required pw.Font regular,
}) {
  if (series.isEmpty) {
    return pw.Container(
      alignment: pw.Alignment.center,
      decoration: pw.BoxDecoration(
        color: _cWhite,
        borderRadius: pw.BorderRadius.circular(4),
        border: pw.Border.all(color: _cBorder, width: 0.6),
      ),
      child: pw.Text(
        'No monthly alerts in range',
        style: pw.TextStyle(font: regular, fontSize: 6.5, color: _cMuted),
      ),
    );
  }

  var maxCount = 0;
  for (final p in series) {
    if (p.count > maxCount) maxCount = p.count;
  }
  final yMax = computeTightAlertsYMax(maxCount);
  final useCompactK = yMax >= 1000;

  String labelFor(AlertMonthlyPoint p) =>
      '${p.year}-${p.month.toString().padLeft(2, '0')}';

  return pw.Container(
    padding: const pw.EdgeInsets.fromLTRB(5, 6, 5, 4),
    decoration: pw.BoxDecoration(
      color: _cWhite,
      borderRadius: pw.BorderRadius.circular(4),
      border: pw.Border.all(color: _cBorder, width: 0.6),
    ),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        pw.Expanded(
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              pw.Expanded(
                child: pw.CustomPaint(
                  painter: (canvas, size) {
                    // Horizontal dashed gridlines at 100%, 50%, 0%.
                    for (final frac in [1.0, 0.5, 0.0]) {
                      final y = frac * size.y;
                      canvas
                        ..setStrokeColor(frac == 0.0 ? _cBorder : _cGrid)
                        ..setLineWidth(frac == 0.0 ? 0.7 : 0.5)
                        ..setLineDashPattern(
                          frac == 0.0 ? const [] : const [2, 3],
                        )
                        ..moveTo(0, y)
                        ..lineTo(size.x, y)
                        ..strokePath();
                    }
                    canvas.setLineDashPattern(const []);

                    final n = series.length;
                    final slot = size.x / n;
                    final barW = (slot * 0.82).clamp(1.0, 12.0);
                    final offset = (slot - barW) / 2.0;

                    for (var i = 0; i < n; i++) {
                      final p = series[i];
                      if (p.count <= 0) continue;
                      final h = (p.count / yMax).clamp(0.0, 1.0) * size.y;
                      canvas
                        ..setFillColor(_alertColorForAge(p.monthsSinceSnapshot))
                        ..drawRect(i * slot + offset, 0, barW, h)
                        ..fillPath();
                    }
                  },
                ),
              ),
              pw.SizedBox(width: 4),
              pw.SizedBox(
                width: 22,
                child: pw.Column(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text(
                      _formatCompactHa(yMax, useCompactK: useCompactK),
                      style: pw.TextStyle(
                        font: regular,
                        fontSize: 5.2,
                        color: _cMuted,
                      ),
                    ),
                    pw.Text(
                      _formatCompactHa(yMax / 2, useCompactK: useCompactK),
                      style: pw.TextStyle(
                        font: regular,
                        fontSize: 5.2,
                        color: _cMuted,
                      ),
                    ),
                    pw.Text(
                      '0',
                      style: pw.TextStyle(
                        font: regular,
                        fontSize: 5.2,
                        color: _cMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        pw.SizedBox(height: 2),
        pw.Padding(
          padding: const pw.EdgeInsets.only(right: 26),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                labelFor(series.first),
                style: pw.TextStyle(
                  font: regular,
                  fontSize: 5.2,
                  color: _cMuted,
                ),
              ),
              if (series.length > 2)
                pw.Text(
                  labelFor(series[series.length ~/ 2]),
                  style: pw.TextStyle(
                    font: regular,
                    fontSize: 5.2,
                    color: _cMuted,
                  ),
                ),
              pw.Text(
                labelFor(series.last),
                style: pw.TextStyle(
                  font: regular,
                  fontSize: 5.2,
                  color: _cMuted,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

pw.Widget _buildFooter(
  GmwPdfReportInput input, {
  required pw.Font regular,
  required pw.Font bold,
}) {
  final sources = <String>[
    'Global Mangrove Watch (GMW v4.1.12 & v4.0.23) · CC-BY-4.0.',
    if (input.basemap == BasemapMode.satellite &&
        input.hasMapboxToken &&
        input.isOnline)
      'Satellite: © Mapbox, © OpenStreetMap contributors, © Maxar.'
    else if (input.basemap == BasemapMode.satellite || input.sentinel2Enabled)
      'EOxCloudless (2018–2025): https://cloudless.eox.at by EOX IT Services GmbH (modified Copernicus Sentinel data) · CC BY-NC-SA 4.0.',
    if (input.basemap == BasemapMode.light || input.basemap == BasemapMode.dark) 'Basemap: Protomaps (BSD-3-Clause), © OpenStreetMap contributors (ODbL-1.0), Natural Earth.',
    if (input.mosaicsEnabled) 'Monthly Mosaics: © Planet Labs PBC — Planet Tropical Forest Observatory (Non-Commercial Use).',
    if (input.tidalMarshesEnabled)
      'Tidal Marshes: Global Tidal Marshes 2020 (10m).',
  ];

  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    children: [
      pw.Container(height: 0.5, color: _cBorder),
      pw.SizedBox(height: 4),
      pw.RichText(
        text: pw.TextSpan(
          style: pw.TextStyle(font: regular, fontSize: 6.0, color: _cMuted),
          children: [
            pw.TextSpan(
              text: 'Data Sources & Citations: ',
              style: pw.TextStyle(font: bold, fontSize: 6.0, color: _cInk),
            ),
            pw.TextSpan(text: sources.join(' ')),
          ],
        ),
      ),
    ],
  );
}

pw.Widget _metricBox({
  required String label,
  required String value,
  required PdfColor valueColor,
  required PdfColor bgColor,
  required pw.Font bold,
  required pw.Font regular,
  required double valueFontSize,
  pw.EdgeInsets padding = const pw.EdgeInsets.symmetric(
    horizontal: 7,
    vertical: 5,
  ),
}) {
  return pw.Container(
    padding: padding,
    decoration: pw.BoxDecoration(
      color: bgColor,
      borderRadius: pw.BorderRadius.circular(4),
    ),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      mainAxisSize: pw.MainAxisSize.min,
      children: [
        pw.Text(
          label,
          maxLines: 1,
          style: pw.TextStyle(font: regular, fontSize: 5.8, color: _cMuted),
        ),
        pw.SizedBox(height: 1.5),
        pw.Text(
          value,
          maxLines: 1,
          style: pw.TextStyle(
            font: bold,
            fontSize: valueFontSize,
            color: valueColor,
          ),
        ),
      ],
    ),
  );
}

pw.Widget _periodBadge(String text, {required pw.Font regular}) {
  return pw.Container(
    padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 2),
    decoration: pw.BoxDecoration(
      color: _cWhite,
      borderRadius: pw.BorderRadius.circular(3),
      border: pw.Border.all(color: _cBorder, width: 0.6),
    ),
    child: pw.Text(
      text,
      style: pw.TextStyle(font: regular, fontSize: 5.8, color: _cMuted),
    ),
  );
}

pw.Widget _legendChip(
  pw.Widget swatch,
  String label, {
  required pw.Font regular,
}) {
  return pw.Row(
    mainAxisSize: pw.MainAxisSize.min,
    children: [
      swatch,
      pw.SizedBox(width: 2.5),
      pw.Text(
        label,
        style: pw.TextStyle(font: regular, fontSize: 5.5, color: _cMuted),
      ),
    ],
  );
}

PdfColor _alertColorForAge(int monthsSinceSnapshot) {
  if (monthsSinceSnapshot >= 25) return _cAlertYellow;
  if (monthsSinceSnapshot >= 12) return _cAlertAmber;
  if (monthsSinceSnapshot >= 6) return _cAlertOrange;
  if (monthsSinceSnapshot >= 3) return _cAlertRed;
  return _cAlertMagenta;
}

String _formatCompactHa(double value, {required bool useCompactK}) {
  if (value.abs() < 1e-9) return '0';
  final neg = value < 0;
  final absVal = value.abs();
  final String body;
  if (useCompactK) {
    final k = absVal / 1000.0;
    body = (k - k.roundToDouble()).abs() < 0.01
        ? '${_formatInt(k.round())}k'
        : '${k.toStringAsFixed(1)}k';
  } else if (absVal >= 10) {
    body = _formatInt(absVal.round());
  } else {
    body = absVal.toStringAsFixed(0);
  }
  return neg ? '-$body' : body;
}

String _formatInt(int value) {
  final neg = value < 0;
  final s = value.abs().toString();
  final buf = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) {
      buf.write(',');
    }
    buf.write(s[i]);
  }
  return neg ? '-${buf.toString()}' : buf.toString();
}
