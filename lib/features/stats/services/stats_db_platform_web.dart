import 'package:flutter/services.dart';
import 'package:gmw_mobile/core/storage/app_text_store.dart';
import 'package:sqlite3/wasm.dart';
import 'package:web/web.dart' as web;

typedef StatsDbHandle = ({CommonDatabase db, String? path});

const String _vfsDbPath = '/gmw_stats.sqlite';
const String _vfsTmpPath = '/gmw_stats_tmp.sqlite';

WasmSqlite3? _cachedSqlite;
InMemoryFileSystem? _cachedVfs;
String? _loadedBundledAssetVersion;

Future<(WasmSqlite3, InMemoryFileSystem)> _ensureWasmSqlite() async {
  if (_cachedSqlite != null && _cachedVfs != null) {
    return (_cachedSqlite!, _cachedVfs!);
  }
  final baseUri = Uri.parse(web.document.baseURI);
  final wasmUri = baseUri.resolve('sqlite3.wasm');
  final sqlite = await WasmSqlite3.loadFromUrl(wasmUri);
  final vfs = InMemoryFileSystem();
  sqlite.registerVirtualFileSystem(vfs, makeDefault: true);
  _cachedSqlite = sqlite;
  _cachedVfs = vfs;
  return (sqlite, vfs);
}

void _writeVfsFile(InMemoryFileSystem vfs, String path, Uint8List bytes) {
  vfs.xDelete(path, 0);
  final opened = vfs.xOpen(
    Sqlite3Filename(path),
    SqlFlag.SQLITE_OPEN_CREATE | SqlFlag.SQLITE_OPEN_READWRITE,
  );
  try {
    opened.file.xWrite(bytes, 0);
  } finally {
    opened.file.xClose();
  }
}

Future<StatsDbHandle> openBundledStatsDb({
  required AssetBundle assetBundle,
  required String bundledDbAsset,
  required String bundledDbUpdatedAt,
  DocumentsDirectoryProvider? documentsDirectoryProvider,
}) async {
  final (sqlite, vfs) = await _ensureWasmSqlite();
  final assetVersion = '$bundledDbAsset@$bundledDbUpdatedAt';
  if (_loadedBundledAssetVersion != assetVersion) {
    final byteData = await assetBundle.load(bundledDbAsset);
    final bytes = byteData.buffer.asUint8List(
      byteData.offsetInBytes,
      byteData.lengthInBytes,
    );
    _writeVfsFile(vfs, _vfsDbPath, bytes);
    _loadedBundledAssetVersion = assetVersion;
  }
  final db = sqlite.open(_vfsDbPath, mode: OpenMode.readOnly);
  return (db: db, path: 'wasm://$_vfsDbPath');
}

Future<StatsDbHandle> replaceStatsDbWithBytes({
  required Uint8List bytes,
  required CommonDatabase? currentDb,
  DocumentsDirectoryProvider? documentsDirectoryProvider,
}) async {
  final (sqlite, vfs) = await _ensureWasmSqlite();
  _writeVfsFile(vfs, _vfsTmpPath, bytes);

  CommonDatabase? probe;
  try {
    probe = sqlite.open(_vfsTmpPath, mode: OpenMode.readOnly);
    final check = probe.select(
      "SELECT name FROM sqlite_master WHERE type='table' AND name='aois'",
    );
    if (check.isEmpty) {
      throw const FormatException('Downloaded SQLite DB missing aois table');
    }
  } catch (_) {
    probe?.close();
    vfs.xDelete(_vfsTmpPath, 0);
    rethrow;
  }
  probe.close();
  vfs.xDelete(_vfsTmpPath, 0);

  currentDb?.close();
  _writeVfsFile(vfs, _vfsDbPath, bytes);
  _loadedBundledAssetVersion = null;
  final db = sqlite.open(_vfsDbPath, mode: OpenMode.readOnly);
  return (db: db, path: 'wasm://$_vfsDbPath');
}

int _tempVfsCounter = 0;

/// Opens an arbitrary SQLite byte buffer (such as a `.gpkg` GeoPackage) in
/// read-only mode via the cached `sqlite3.wasm` VFS, executes [action], and
/// deletes the temporary VFS entry.
Future<T> withReadOnlySqliteBytes<T>(
  Uint8List bytes,
  T Function(CommonDatabase db) action,
) async {
  final (sqlite, vfs) = await _ensureWasmSqlite();
  final vfsPath =
      '/gpkg_${DateTime.now().microsecondsSinceEpoch}_${_tempVfsCounter++}.gpkg';
  _writeVfsFile(vfs, vfsPath, bytes);
  CommonDatabase? db;
  try {
    db = sqlite.open(vfsPath, mode: OpenMode.readOnly);
    return action(db);
  } finally {
    db?.close();
    vfs.xDelete(vfsPath, 0);
  }
}
