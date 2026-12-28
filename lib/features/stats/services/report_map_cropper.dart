import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Dimensions and human-readable label for a metric map scale bar on the PDF.
class MapScaleBarSpec {
  const MapScaleBarSpec({required this.label, required this.widthPt});

  final String label;
  final double widthPt;
}

/// Center-crops a map snapshot PNG to the largest possible 1:1 square and
/// resizes it cleanly to [targetSize]×[targetSize] PNG bytes.
Uint8List cropAndResizeMapToSquare(
  Uint8List pngBytes, {
  int targetSize = 1024,
}) {
  final decoded = img.decodePng(pngBytes);
  if (decoded == null) {
    throw StateError('Failed to decode map snapshot PNG.');
  }

  final side = math.min(decoded.width, decoded.height);
  final offsetX = (decoded.width - side) ~/ 2;
  final offsetY = (decoded.height - side) ~/ 2;

  final cropped = img.copyCrop(
    decoded,
    x: offsetX,
    y: offsetY,
    width: side,
    height: side,
  );
  final resized = side == targetSize
      ? cropped
      : img.copyResize(
          cropped,
          width: targetSize,
          height: targetSize,
          interpolation: img.Interpolation.linear,
        );

  return Uint8List.fromList(img.encodePng(resized));
}

/// Computes an approximate Web Mercator scale bar for a 1:1 square map crop
/// rendered at [renderedMapWidthPt] points wide on A4 paper.
MapScaleBarSpec computeMapScaleBar({
  required double lat,
  required double zoom,
  required double cropLogicalWidthDp,
  required double renderedMapWidthPt,
  double maxBarWidthPt = 78.0,
}) {
  const niceStepsMeters = <double>[
    10,
    20,
    50,
    100,
    200,
    500,
    1000,
    2000,
    5000,
    10000,
    20000,
    50000,
    100000,
    200000,
    500000,
    1000000,
    2000000,
    5000000,
  ];

  // MapLibre uses 512 px logical world tiles at zoom 0:
  // equatorial circumference / 512 = 40,075,016.686 / 512 = 78,271.516964 m/dp.
  final cosLat = math.cos(lat * math.pi / 180.0).abs().clamp(0.05, 1.0);
  final metersPerLogicalDp = 78271.516964 * cosLat / math.pow(2.0, zoom);
  final cropGroundMeters = cropLogicalWidthDp * metersPerLogicalDp;
  final metersPerPt = cropGroundMeters / renderedMapWidthPt;
  final maxMeters = maxBarWidthPt * metersPerPt;

  var chosenMeters = niceStepsMeters.first;
  for (final step in niceStepsMeters) {
    if (step <= maxMeters) {
      chosenMeters = step;
    } else {
      break;
    }
  }

  final rawWidth = metersPerPt > 0 ? chosenMeters / metersPerPt : maxBarWidthPt;
  final widthPt = rawWidth.clamp(18.0, maxBarWidthPt).toDouble();
  final label = chosenMeters < 1000
      ? '${chosenMeters.round()} m'
      : '${(chosenMeters / 1000).round()} km';

  return MapScaleBarSpec(label: label, widthPt: widthPt);
}
