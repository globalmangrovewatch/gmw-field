import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:gmw_mobile/features/stats/services/report_save_outcome.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Writes the PDF report to a temporary file and opens the native Android/iOS
/// share sheet so the user can save or share it.
Future<ReportSaveOutcome> saveOrSharePdfReport({
  required Uint8List bytes,
  required String fileName,
  required String countryName,
  Rect? sharePositionOrigin,
}) async {
  final dir = await getTemporaryDirectory();
  final file = File(p.join(dir.path, fileName));
  await file.writeAsBytes(bytes, flush: true);

  final result = await SharePlus.instance.share(
    ShareParams(
      files: [XFile(file.path, mimeType: 'application/pdf', name: fileName)],
      subject: 'Global Mangrove Watch — $countryName Report',
      sharePositionOrigin: sharePositionOrigin,
    ),
  );

  return ReportSaveOutcome(
    savedLabel: fileName,
    didShare: result.status != ShareResultStatus.dismissed,
  );
}
