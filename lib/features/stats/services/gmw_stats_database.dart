import 'dart:io';

import 'package:flutter/services.dart';
import 'package:gmw_mobile/core/constants/gmw_aois.dart';
import 'package:gmw_mobile/features/map/utils/month_period.dart';
import 'package:gmw_mobile/features/stats/models/aoi_stats_snapshot.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

/// Offline SQLite reader for `gmw_stats.sqlite` (synced from Portolan SDI).
class GmwStatsDatabase {
  GmwStatsDatabase({
    Future<Directory> Function()? documentsDirectoryProvider,
    AssetBundle? assetBundle,
    http.Client? httpClient,
  }) : _documentsDirectoryProvider =
           documentsDirectoryProvider ?? getApplicationDocumentsDirectory,
       _assetBundle = assetBundle ?? rootBundle,
       _httpClient = httpClient ?? http.Client();

  static const String bundledDbAsset = 'assets/sample_data/gmw_stats.sqlite';
  static const String bundledDbUpdatedAt = '2026-12-18T12:00:00Z';
  static const String _statsSubdirectory = 'stats';
  static const String _dbFileName = 'gmw_stats.sqlite';

  final Future<Directory> Function() _documentsDirectoryProvider;
  final AssetBundle _assetBundle;
  final http.Client _httpClient;

  Database? _db;
  String? _dbPath;

  bool get isOpen => _db != null;
  String? get dbPath => _dbPath;

  /// Bootstraps `gmw_stats.sqlite` from bundled assets if absent, then opens it read-only.
  Future<void> initialize() async {
    if (_db != null) return;

    final docsDir = await _documentsDirectoryProvider();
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
      final byteData = await _assetBundle.load(bundledDbAsset);
      final bytes = byteData.buffer.asUint8List(
        byteData.offsetInBytes,
        byteData.lengthInBytes,
      );
      await dbFile.writeAsBytes(bytes, flush: true);
    }

    _dbPath = dbFile.path;
    _db = sqlite3.open(dbFile.path, mode: OpenMode.readOnly);
  }

  /// Downloads a newer `gmw_stats.sqlite` from Portolan S3, validates its schema,
  /// and atomically swaps it in.
  Future<bool> syncFromUrl(String sqliteUrl) async {
    final uri = Uri.parse(sqliteUrl);
    final response = await _httpClient
        .get(uri)
        .timeout(const Duration(seconds: 30));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException(
        'HTTP ${response.statusCode} downloading $sqliteUrl',
        uri: uri,
      );
    }

    final docsDir = await _documentsDirectoryProvider();
    final statsDir = Directory(p.join(docsDir.path, _statsSubdirectory));
    if (!await statsDir.exists()) {
      await statsDir.create(recursive: true);
    }

    final tmpFile = File(p.join(statsDir.path, '$_dbFileName.tmp'));
    final targetFile = File(p.join(statsDir.path, _dbFileName));
    await tmpFile.writeAsBytes(response.bodyBytes, flush: true);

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
    _db?.close();
    _db = null;

    if (await targetFile.exists()) {
      await targetFile.delete();
    }
    await tmpFile.rename(targetFile.path);

    _dbPath = targetFile.path;
    _db = sqlite3.open(targetFile.path, mode: OpenMode.readOnly);
    return true;
  }

  String? getMetadata(String key) {
    final db = _db;
    if (db == null) return null;
    final rows = db.select('SELECT value FROM metadata WHERE key = ?', [key]);
    if (rows.isEmpty) return null;
    return rows.first['value'] as String?;
  }

  /// Sub-millisecond offline search across countries & protected areas.
  List<AreaOfInterest> searchAois(String query, {int limit = 200}) {
    final db = _db;
    if (db == null) return gmwSampleAois;

    final trimmed = query.trim();
    final ResultSet rows;
    if (trimmed.isEmpty) {
      rows = db.select(
        '''
        SELECT * FROM aois
        ORDER BY name ASC
        LIMIT ?
        ''',
        [limit],
      );
    } else {
      final contains = '%$trimmed%';
      final prefix = '$trimmed%';
      rows = db.select(
        '''
        SELECT * FROM aois
        WHERE name LIKE ? OR category LIKE ? OR COALESCE(iso3, '') LIKE ?
        ORDER BY CASE WHEN name LIKE ? THEN 0 ELSE 1 END, name ASC
        LIMIT ?
        ''',
        [contains, contains, contains, prefix, limit],
      );
    }

    return [for (final row in rows) _rowToAoi(row)];
  }

  AreaOfInterest? getAoiById(String id) {
    final db = _db;
    if (db == null) return null;
    final rows = db.select('SELECT * FROM aois WHERE id = ?', [id]);
    if (rows.isEmpty) return null;
    return _rowToAoi(rows.first);
  }

  AoiStatsSnapshot? getStatsForAoi({
    required String aoiId,
    required int extentYear,
    required int netChangeStartYear,
    required int netChangeEndYear,
    required String alertRefMonth,
    required String alertTargetMonth,
  }) {
    final db = _db;
    if (db == null) return null;

    final aoi = getAoiById(aoiId);
    if (aoi == null) return null;

    // 1. Extent (30m) for requested year, falling back to closest year.
    var extentRows = db.select(
      'SELECT * FROM extent_stats '
      'WHERE aoi_id = ? AND resolution_m = 30 AND year = ?',
      [aoiId, extentYear],
    );
    if (extentRows.isEmpty) {
      extentRows = db.select(
        'SELECT * FROM extent_stats '
        'WHERE aoi_id = ? AND resolution_m = 30 '
        'ORDER BY ABS(year - ?) ASC LIMIT 1',
        [aoiId, extentYear],
      );
    }

    final resolvedYear = extentRows.isNotEmpty
        ? (extentRows.first['year'] as num).toInt()
        : extentYear;
    final extentAreaHa = extentRows.isNotEmpty
        ? (extentRows.first['area_ha'] as num).toDouble()
        : 0.0;
    final extentDeltaPct = extentRows.isNotEmpty
        ? (extentRows.first['delta_pct'] as num).toDouble()
        : 0.0;
    final hasCiColumns =
        extentRows.columnNames.contains('lower95_ha') &&
        extentRows.columnNames.contains('upper95_ha');
    final extentLower95Ha = extentRows.isNotEmpty && hasCiColumns
        ? (extentRows.first['lower95_ha'] as num?)?.toDouble()
        : null;
    final extentUpper95Ha = extentRows.isNotEmpty && hasCiColumns
        ? (extentRows.first['upper95_ha'] as num?)?.toDouble()
        : null;

    // 2. High-res 10m 2020 extent.
    final extent2020Rows = db.select(
      'SELECT area_ha FROM extent_stats '
      'WHERE aoi_id = ? AND resolution_m = 10 LIMIT 1',
      [aoiId],
    );
    final extent2020AreaHa = extent2020Rows.isNotEmpty
        ? (extent2020Rows.first['area_ha'] as num).toDouble()
        : null;

    // 3. Net change for requested start/end years (fallback to closest pair).
    var changeRows = db.select(
      'SELECT start_year, end_year, net_change_ha, gain_ha, loss_ha '
      'FROM net_change_stats '
      'WHERE aoi_id = ? AND start_year = ? AND end_year = ?',
      [aoiId, netChangeStartYear, netChangeEndYear],
    );
    if (changeRows.isEmpty) {
      changeRows = db.select(
        'SELECT start_year, end_year, net_change_ha, gain_ha, loss_ha '
        'FROM net_change_stats WHERE aoi_id = ? '
        'ORDER BY ABS(start_year - ?) + ABS(end_year - ?) ASC LIMIT 1',
        [aoiId, netChangeStartYear, netChangeEndYear],
      );
    }

    final resolvedStartYear = changeRows.isNotEmpty
        ? (changeRows.first['start_year'] as num).toInt()
        : netChangeStartYear;
    final resolvedEndYear = changeRows.isNotEmpty
        ? (changeRows.first['end_year'] as num).toInt()
        : netChangeEndYear;
    final netChangeHa = changeRows.isNotEmpty
        ? (changeRows.first['net_change_ha'] as num).toDouble()
        : 0.0;
    final gainHa = changeRows.isNotEmpty
        ? (changeRows.first['gain_ha'] as num).toDouble()
        : 0.0;
    final lossHa = changeRows.isNotEmpty
        ? (changeRows.first['loss_ha'] as num).toDouble()
        : 0.0;
    final startExtentRows = db.select(
      'SELECT area_ha FROM extent_stats '
      'WHERE aoi_id = ? AND resolution_m = 30 AND year = ? LIMIT 1',
      [aoiId, resolvedStartYear],
    );
    final startExtentAreaHa = startExtentRows.isNotEmpty
        ? (startExtentRows.first['area_ha'] as num).toDouble()
        : null;
    final netChangePct = (startExtentAreaHa != null && startExtentAreaHa > 0)
        ? (netChangeHa / startExtentAreaHa) * 100.0
        : null;

    // 4. Alerts for requested Start Date -> End Date range.
    var totalAlerts = aoi.recentAlerts;
    var alertBuckets = aoi.alertAgeBuckets;
    var alertMonthlySeries = const <AlertMonthlyPoint>[];

    final hasMonthlyAlerts = db
        .select(
          "SELECT 1 FROM sqlite_master WHERE type='table' AND name='alert_monthly_counts'",
        )
        .isNotEmpty;
    if (hasMonthlyAlerts) {
      final startMonth = MonthYear.tryParseLabel(alertRefMonth);
      final endMonth = MonthYear.tryParseLabel(alertTargetMonth);
      final startYm = startMonth != null
          ? startMonth.year * 100 + startMonth.month
          : 0;
      final endYm = endMonth != null
          ? endMonth.year * 100 + endMonth.month
          : 999999;
      final monthlyAgg = db.select(
        '''
        SELECT
          COALESCE(SUM(alert_count), 0) AS total_alerts,
          COALESCE(SUM(age_gt_24m), 0) AS age_gt_24m,
          COALESCE(SUM(age_12_24m), 0) AS age_12_24m,
          COALESCE(SUM(age_6_12m), 0) AS age_6_12m,
          COALESCE(SUM(age_3_6m), 0) AS age_3_6m,
          COALESCE(SUM(age_lt_3m), 0) AS age_lt_3m
        FROM alert_monthly_counts
        WHERE aoi_id = ? AND (year * 100 + month) BETWEEN ? AND ?
        ''',
        [aoiId, startYm, endYm],
      );
      if (monthlyAgg.isNotEmpty) {
        final row = monthlyAgg.first;
        totalAlerts = (row['total_alerts'] as num).toInt();
        alertBuckets = [
          (row['age_gt_24m'] as num).toInt(),
          (row['age_12_24m'] as num).toInt(),
          (row['age_6_12m'] as num).toInt(),
          (row['age_3_6m'] as num).toInt(),
          (row['age_lt_3m'] as num).toInt(),
        ];
      }

      final snapshotRows = db.select(
        'SELECT MAX(year * 12 + (month - 1)) AS max_idx '
        'FROM alert_monthly_counts',
      );
      final dbSnapshotIdx =
          snapshotRows.isNotEmpty && snapshotRows.first['max_idx'] != null
          ? (snapshotRows.first['max_idx'] as num).toInt()
          : null;

      final monthlyRows = db.select(
        '''
        SELECT year, month, alert_count
        FROM alert_monthly_counts
        WHERE aoi_id = ? AND (year * 100 + month) BETWEEN ? AND ?
        ORDER BY year ASC, month ASC
        ''',
        [aoiId, startYm, endYm],
      );
      final countByMonthIdx = <int, int>{};
      int? firstRowIdx;
      int? lastRowIdx;
      for (final row in monthlyRows) {
        final year = (row['year'] as num).toInt();
        final month = (row['month'] as num).toInt();
        final idx = year * 12 + (month - 1);
        countByMonthIdx[idx] = (row['alert_count'] as num).toInt();
        firstRowIdx ??= idx;
        lastRowIdx = idx;
      }

      int? rangeStartIdx;
      int? rangeEndIdx;
      if (startMonth != null &&
          endMonth != null &&
          startMonth.compareTo(endMonth) <= 0) {
        rangeStartIdx = startMonth.year * 12 + (startMonth.month - 1);
        rangeEndIdx = endMonth.year * 12 + (endMonth.month - 1);
      } else if (firstRowIdx != null && lastRowIdx != null) {
        rangeStartIdx = firstRowIdx;
        rangeEndIdx = lastRowIdx;
      }

      if (rangeStartIdx != null && rangeEndIdx != null) {
        final snapshotIdx = dbSnapshotIdx ?? rangeEndIdx;
        final series = <AlertMonthlyPoint>[];
        for (var idx = rangeStartIdx; idx <= rangeEndIdx; idx++) {
          final year = idx ~/ 12;
          final month = (idx % 12) + 1;
          final age = snapshotIdx - idx;
          series.add(
            AlertMonthlyPoint(
              year: year,
              month: month,
              count: countByMonthIdx[idx] ?? 0,
              monthsSinceSnapshot: age < 0 ? 0 : age,
            ),
          );
        }
        alertMonthlySeries = List.unmodifiable(series);
      }
    } else {
      var alertRows = db.select(
        'SELECT total_alerts, age_gt_24m, age_12_24m, age_6_12m, age_3_6m, age_lt_3m '
        'FROM alert_stats WHERE aoi_id = ? AND ref_month = ? AND target_month = ?',
        [aoiId, alertRefMonth, alertTargetMonth],
      );
      if (alertRows.isEmpty) {
        alertRows = db.select(
          'SELECT total_alerts, age_gt_24m, age_12_24m, age_6_12m, age_3_6m, age_lt_3m '
          'FROM alert_stats WHERE aoi_id = ? LIMIT 1',
          [aoiId],
        );
      }
      if (alertRows.isNotEmpty) {
        totalAlerts = (alertRows.first['total_alerts'] as num).toInt();
        alertBuckets = [
          (alertRows.first['age_gt_24m'] as num).toInt(),
          (alertRows.first['age_12_24m'] as num).toInt(),
          (alertRows.first['age_6_12m'] as num).toInt(),
          (alertRows.first['age_3_6m'] as num).toInt(),
          (alertRows.first['age_lt_3m'] as num).toInt(),
        ];
      }
    }

    // 5. Age & years since loss.
    final ageLossRows = db.select(
      'SELECT median_age_years, years_since_loss_median '
      'FROM age_loss_stats WHERE aoi_id = ?',
      [aoiId],
    );
    final medianAge = ageLossRows.isNotEmpty
        ? (ageLossRows.first['median_age_years'] as num).toDouble()
        : null;
    final yearsSinceLoss = ageLossRows.isNotEmpty
        ? (ageLossRows.first['years_since_loss_median'] as num).toDouble()
        : null;

    return AoiStatsSnapshot(
      aoi: aoi,
      extentAreaHa: extentAreaHa,
      extentDeltaPct: extentDeltaPct,
      extentYear: resolvedYear,
      extent2020AreaHa: extent2020AreaHa,
      extentLower95Ha: extentLower95Ha,
      extentUpper95Ha: extentUpper95Ha,
      netChangeHa: netChangeHa,
      netChangePct: netChangePct,
      gainHa: gainHa,
      lossHa: lossHa,
      netChangeStartYear: resolvedStartYear,
      netChangeEndYear: resolvedEndYear,
      totalAlerts: totalAlerts,
      alertAgeBuckets: alertBuckets,
      alertMonthlySeries: alertMonthlySeries,
      medianAgeYears: medianAge,
      yearsSinceLossMedian: yearsSinceLoss,
      dbUpdatedAt: getMetadata('updated_at') ?? '',
    );
  }

  AreaOfInterest _rowToAoi(Row row) {
    final id = row['id']! as String;
    final lat = (row['lat']! as num).toDouble();
    final lon = (row['lon']! as num).toDouble();
    final latSuffix = lat >= 0 ? '°N' : '°S';
    final lonSuffix = lon >= 0 ? '°E' : '°W';
    final coordsLabel =
        '${lat.abs().toStringAsFixed(2)}$latSuffix, '
        '${lon.abs().toStringAsFixed(2)}$lonSuffix';

    // Read default 2025 extent & latest alerts for quick fallback fields.
    final fallback = gmwSampleAois.where((a) => a.id == id).firstOrNull;
    return AreaOfInterest(
      id: id,
      name: row['name']! as String,
      category: row['category']! as String,
      coordinatesLabel: coordsLabel,
      lon: lon,
      lat: lat,
      minLon: (row['min_lon'] as num?)?.toDouble(),
      minLat: (row['min_lat'] as num?)?.toDouble(),
      maxLon: (row['max_lon'] as num?)?.toDouble(),
      maxLat: (row['max_lat'] as num?)?.toDouble(),
      defaultZoom: (row['default_zoom'] as num?)?.toDouble() ?? 10.0,
      extentLabel: fallback?.extentLabel ?? '—',
      extentDeltaLabel: fallback?.extentDeltaLabel ?? '',
      recentAlerts: fallback?.recentAlerts ?? 0,
      netChangeLabel: fallback?.netChangeLabel ?? '—',
      gainLabel: fallback?.gainLabel ?? '—',
      lossLabel: fallback?.lossLabel ?? '—',
      gainRatio: fallback?.gainRatio ?? 0.5,
      alertAgeBuckets: fallback?.alertAgeBuckets ?? const [0, 0, 0, 0, 0],
      biodiversitySubtitle: row['biodiversity_subtitle'] as String? ?? '',
      speciesCount: (row['species_count'] as num?)?.toInt() ?? 0,
      isCachedOffline: fallback?.isCachedOffline ?? true,
    );
  }

  void close() {
    _db?.close();
    _db = null;
  }
}
