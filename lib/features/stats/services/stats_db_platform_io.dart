import 'dart:io';

import 'package:flutter/services.dart';
import 'package:gmw_mobile/core/storage/app_text_store.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/common.dart';
import 'package:sqlite3/sqlite3.dart';

typedef StatsDbHandle = ({CommonDatabase db, String? path});

const String _statsSubdirectory = 'stats';
const String _dbFileName = 'gmw_stats.sqlite';

Future<StatsDbHandle> openBundledStatsDb({
  required AssetBundle assetBundle,
  required String bundledDbAsset,
  required String bundledDbUpdatedAt,
  DocumentsDirectoryProvider? documentsDirectoryProvider,
}) async {
  final docsDir =
      await (documentsDirectoryProvider ?? getApplicationDocumentsDirectory)();
  final statsDir = Directory(p.join(docsDir.path, _statsSubdirectory));
  if (!await statsDir.exists()) {
    await statsDir.create(recursive: true);
  }

  final dbFile = File(p.join(statsDir.path, _dbFileName));
  var needsBootstrap = !await dbFile.exists() || await dbFile.length() == 0;
  if (!needsBootstrap) {
    Database? probe;
    try {
      probe = sqlite3.open(dbFile.path, mode: OpenMode.readOnly);
      final rows = probe.select(
        "SELECT value FROM metadata WHERE key = 'updated_at'",
      );
      final existingUpdatedAt = rows.isNotEmpty
          ? (rows.first['value'] as String? ?? '')
          : '';
      if (existingUpdatedAt.compareTo(bundledDbUpdatedAt) < 0) {
        needsBootstrap = true;
      }
    } catch (_) {
      needsBootstrap = true;
    } finally {
      probe?.close();
    }
  }

  if (needsBootstrap) {
    final byteData = await assetBundle.load(bundledDbAsset);
    final bytes = byteData.buffer.asUint8List(
      byteData.offsetInBytes,
      byteData.lengthInBytes,
    );
    await dbFile.writeAsBytes(bytes, flush: true);
  }

  final db = sqlite3.open(dbFile.path, mode: OpenMode.readOnly);
  return (db: db, path: dbFile.path);
}

Future<StatsDbHandle> replaceStatsDbWithBytes({
  required Uint8List bytes,
  required CommonDatabase? currentDb,
  DocumentsDirectoryProvider? documentsDirectoryProvider,
}) async {
  final docsDir =
      await (documentsDirectoryProvider ?? getApplicationDocumentsDirectory)();
  final statsDir = Directory(p.join(docsDir.path, _statsSubdirectory));
  if (!await statsDir.exists()) {
    await statsDir.create(recursive: true);
  }

  final tmpFile = File(p.join(statsDir.path, '$_dbFileName.tmp'));
  final targetFile = File(p.join(statsDir.path, _dbFileName));
  await tmpFile.writeAsBytes(bytes, flush: true);

  // Validate the downloaded SQLite database before swapping.
  Database? probe;
  try {
    probe = sqlite3.open(tmpFile.path, mode: OpenMode.readOnly);
    final check = probe.select(
      "SELECT name FROM sqlite_master WHERE type='table' AND name='aois'",
    );
    if (check.isEmpty) {
      throw const FormatException('Downloaded SQLite DB missing aois table');
    }
  } catch (_) {
    probe?.close();
    if (await tmpFile.exists()) {
      await tmpFile.delete();
    }
    rethrow;
  }
  probe.close();

  // Close existing handle before replacing file on disk.
  currentDb?.close();

  if (await targetFile.exists()) {
    await targetFile.delete();
  }
  await tmpFile.rename(targetFile.path);

  final db = sqlite3.open(targetFile.path, mode: OpenMode.readOnly);
  return (db: db, path: targetFile.path);
}

int _tempDbCounter = 0;

/// Opens an arbitrary SQLite byte buffer (such as a `.gpkg` GeoPackage) in
/// read-only mode, executes [action], and cleans up temporary resources.
Future<T> withReadOnlySqliteBytes<T>(
  Uint8List bytes,
  T Function(CommonDatabase db) action,
) async {
  final uniqueId =
      '${DateTime.now().microsecondsSinceEpoch}_${_tempDbCounter++}';
  final tmpFile = File(p.join(Directory.systemTemp.path, 'gmw_$uniqueId.gpkg'));
  await tmpFile.writeAsBytes(bytes, flush: true);
  Database? db;
  try {
    db = sqlite3.open(tmpFile.path, mode: OpenMode.readOnly);
    return action(db);
  } finally {
    db?.close();
    if (await tmpFile.exists()) {
      await tmpFile.delete();
    }
  }
}
