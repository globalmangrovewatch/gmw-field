import 'dart:isolate';
import 'dart:typed_data';

import 'package:gmw_mobile/features/stats/services/report_map_cropper.dart';

/// Runs PNG 1:1 center-crop and resize on a background isolate on mobile/desktop.
Future<Uint8List> cropAndResizeMapToSquareAsync(
  Uint8List pngBytes, {
  int targetSize = 1024,
}) {
  return Isolate.run(
    () => cropAndResizeMapToSquare(pngBytes, targetSize: targetSize),
  );
}
