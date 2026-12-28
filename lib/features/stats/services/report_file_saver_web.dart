import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';
import 'dart:ui';

import 'package:gmw_mobile/features/stats/services/report_save_outcome.dart';
import 'package:web/web.dart' as web;

/// Triggers an immediate browser download for the exported PDF report.
Future<ReportSaveOutcome> saveOrSharePdfReport({
  required Uint8List bytes,
  required String fileName,
  required String countryName,
  Rect? sharePositionOrigin,
}) async {
  final blob = web.Blob(
    <JSAny>[bytes.toJS].toJS,
    web.BlobPropertyBag(type: 'application/pdf'),
  );
  final url = web.URL.createObjectURL(blob);
  final anchor = web.HTMLAnchorElement()
    ..href = url
    ..download = fileName
    ..style.display = 'none';

  web.document.body?.appendChild(anchor);
  anchor.click();
  anchor.remove();

  Timer(const Duration(seconds: 1), () => web.URL.revokeObjectURL(url));

  return ReportSaveOutcome(savedLabel: fileName, didShare: true);
}
