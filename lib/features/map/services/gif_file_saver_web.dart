import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';
import 'dart:ui';

import 'package:gmw_mobile/features/map/services/gif_save_outcome.dart';
import 'package:web/web.dart' as web;

/// Triggers an immediate browser download for the exported GIF file.
Future<GifSaveOutcome> saveOrShareGif({
  required Uint8List bytes,
  required String fileName,
  Rect? sharePositionOrigin,
}) async {
  final blob = web.Blob(
    <JSAny>[bytes.toJS].toJS,
    web.BlobPropertyBag(type: 'image/gif'),
  );
  final url = web.URL.createObjectURL(blob);
  final anchor = web.HTMLAnchorElement()
    ..href = url
    ..download = fileName
    ..style.display = 'none';

  web.document.body?.appendChild(anchor);
  anchor.click();
  anchor.remove();

  // Delay revoking the object URL so the browser finishes starting the download.
  Timer(const Duration(seconds: 1), () => web.URL.revokeObjectURL(url));

  return GifSaveOutcome(savedLabel: fileName, didShare: true);
}
