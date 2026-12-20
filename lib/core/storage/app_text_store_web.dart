import 'package:web/web.dart' as web;

/// Stub directory provider signature on Web so callers stay source-compatible
/// with IO constructors without importing `dart:io`.
typedef DocumentsDirectoryProvider = Future<Object> Function();

/// Browser `window.localStorage` UTF-8 text store with in-memory fallback.
class AppTextStore {
  AppTextStore({DocumentsDirectoryProvider? documentsDirectoryProvider});

  static const String _keyPrefix = 'gmw_field_';
  static final Map<String, String> _memoryFallback = <String, String>{};

  Future<String?> read(String fileName) async {
    try {
      return web.window.localStorage.getItem('$_keyPrefix$fileName') ??
          _memoryFallback[fileName];
    } catch (_) {
      return _memoryFallback[fileName];
    }
  }

  Future<void> write(
    String fileName,
    String contents, {
    bool atomic = false,
  }) async {
    _memoryFallback[fileName] = contents;
    try {
      web.window.localStorage.setItem('$_keyPrefix$fileName', contents);
    } catch (_) {
      // Fall back to in-memory storage if private mode / quota blocks writes.
    }
  }

  Future<void> delete(String fileName) async {
    _memoryFallback.remove(fileName);
    try {
      web.window.localStorage.removeItem('$_keyPrefix$fileName');
    } catch (_) {
      // Ignore cleanup errors.
    }
  }
}
