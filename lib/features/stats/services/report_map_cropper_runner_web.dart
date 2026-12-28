import 'dart:typed_data';

import 'package:gmw_mobile/features/stats/services/report_map_cropper.dart';

/// Yields to the browser event loop before running PNG 1:1 crop/resize on Web.
Future<Uint8List> cropAndResizeMapToSquareAsync(
  Uint8List pngBytes, {
  int targetSize = 1024,
}) async {
  await Future<void>.delayed(Duration.zero);
  return cropAndResizeMapToSquare(pngBytes, targetSize: targetSize);
}
