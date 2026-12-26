import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:gmw_mobile/features/map/services/gif_save_outcome.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Writes the exported GIF to a temporary file and opens the native Android/iOS
/// share sheet so the user can save or share it.
Future<GifSaveOutcome> saveOrShareGif({
  required Uint8List bytes,
  required String fileName,
  Rect? sharePositionOrigin,
}) async {
  final dir = await getTemporaryDirectory();
  final file = File(p.join(dir.path, fileName));
  await file.writeAsBytes(bytes, flush: true);

  final result = await SharePlus.instance.share(
    ShareParams(
      files: [XFile(file.path, mimeType: 'image/gif', name: fileName)],
      subject: 'Global Mangrove Watch — Change Animation',
      sharePositionOrigin: sharePositionOrigin,
    ),
  );

  return GifSaveOutcome(
    savedLabel: fileName,
    didShare: result.status != ShareResultStatus.dismissed,
  );
}
