import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Native documents directory provider signature preserved for IO & VM tests.
typedef DocumentsDirectoryProvider = Future<Directory> Function();

/// Local filesystem UTF-8 key-value text store backed by the app documents dir.
class AppTextStore {
  AppTextStore({DocumentsDirectoryProvider? documentsDirectoryProvider})
    : _documentsDirectoryProvider =
          documentsDirectoryProvider ?? getApplicationDocumentsDirectory;

  final DocumentsDirectoryProvider _documentsDirectoryProvider;

  Future<File> _fileFor(String fileName) async {
    final docsDir = await _documentsDirectoryProvider();
    return File(p.join(docsDir.path, fileName));
  }

  Future<String?> read(String fileName) async {
    final file = await _fileFor(fileName);
    if (!await file.exists()) return null;
    return file.readAsString();
  }

  Future<void> write(
    String fileName,
    String contents, {
    bool atomic = false,
  }) async {
    final file = await _fileFor(fileName);
    final parent = file.parent;
    if (!await parent.exists()) {
      await parent.create(recursive: true);
    }
    if (!atomic) {
      await file.writeAsString(contents, flush: true);
      return;
    }
    final tmpFile = File('${file.path}.tmp');
    await tmpFile.writeAsString(contents, flush: true);
    try {
      await tmpFile.rename(file.path);
    } catch (_) {
      await file.writeAsString(contents, flush: true);
      if (await tmpFile.exists()) {
        await tmpFile.delete();
      }
    }
  }

  Future<void> delete(String fileName) async {
    final file = await _fileFor(fileName);
    if (await file.exists()) {
      await file.delete();
    }
  }
}
