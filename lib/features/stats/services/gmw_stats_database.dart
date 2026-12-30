import 'package:flutter/services.dart';
import 'package:gmw_mobile/core/constants/gmw_aois.dart';
import 'package:gmw_mobile/core/storage/app_text_store.dart';
import 'package:gmw_mobile/features/map/utils/month_period.dart';
import 'package:gmw_mobile/features/stats/models/aoi_stats_snapshot.dart';
import 'package:gmw_mobile/features/stats/services/stats_db_platform.dart';
import 'package:http/http.dart' as http;
import 'package:sqlite3/common.dart';

/// Offline SQLite reader for `gmw_stats.sqlite` (synced from Portolan SDI).
class GmwStatsDatabase {
  GmwStatsDatabase({
    this.documentsDirectoryProvider,
    AssetBundle? assetBundle,
    http.Client? httpClient,
  }) : _assetBundle = assetBundle ?? rootBundle,
       _httpClient = httpClient ?? http.Client(),
       _ownsHttpClient = httpClient == null;

  static const String bundledDbAsset = 'assets/sample_data/gmw_stats.sqlite';
  static const String bundledDbUpdatedAt = '2026-12-30T14:00:00Z';

  final DocumentsDirectoryProvider? documentsDirectoryProvider;
  final AssetBundle _assetBundle;
  final http.Client _httpClient;
  final bool _ownsHttpClient;

  CommonDatabase? _db;
  String? _dbPath;
  bool _hasMonthlyAlerts = false;
  bool _hasAgeLossRows = false;
  int? _dbSnapshotIdx;
  String _dbUpdatedAt = '';

  bool get isOpen => _db != null;
  String? get dbPath => _dbPath;

  /// Bootstraps `gmw_stats.sqlite` from bundled assets if absent, then opens it read-only.
  Future<void> initialize() async {
    if (_db != null) return;

    final handle = await openBundledStatsDb(
      assetBundle: _assetBundle,
      bundledDbAsset: bundledDbAsset,
      bundledDbUpdatedAt: bundledDbUpdatedAt,
      documentsDirectoryProvider: documentsDirectoryProvider,
    );
    _db = handle.db;
    _dbPath = handle.path;
    _primeDbMetadata();
  }

  void _primeDbMetadata() {
    final db = _db;
    if (db == null) {
      _hasMonthlyAlerts = false;
      _hasAgeLossRows = false;
      _dbSnapshotIdx = null;
      _dbUpdatedAt = '';
      return;
    }
    _dbUpdatedAt = getMetadata('updated_at') ?? '';
    _hasMonthlyAlerts = db
        .select(
          "SELECT 1 FROM sqlite_master WHERE type='table' AND name='alert_monthly_counts'",
        )
        .isNotEmpty;
    if (_hasMonthlyAlerts) {
      final snapshotRows = db.select(
        'SELECT MAX(year * 12 + (month - 1)) AS max_idx '
        'FROM alert_monthly_counts',
      );
      _dbSnapshotIdx =
          snapshotRows.isNotEmpty && snapshotRows.first['max_idx'] != null
          ? (snapshotRows.first['max_idx'] as num).toInt()
          : null;
    } else {
      _dbSnapshotIdx = null;
    }
    final hasAgeLossTable = db
        .select(
          "SELECT 1 FROM sqlite_master WHERE type='table' AND name='age_loss_stats'",
        )
        .isNotEmpty;
    _hasAgeLossRows =
        hasAgeLossTable &&
        db.select('SELECT 1 FROM age_loss_stats LIMIT 1').isNotEmpty;
  }

  /// Downloads a newer `gmw_stats.sqlite` from Portolan S3, validates its schema,
  /// and atomically swaps it in.
  Future<bool> syncFromUrl(String sqliteUrl) async {
    final uri = Uri.parse(sqliteUrl);
    final response = await _httpClient
        .get(uri)
        .timeout(const Duration(seconds: 30));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw http.ClientException(
        'HTTP ${response.statusCode} downloading $sqliteUrl',
        uri,
      );
    }

    final handle = await replaceStatsDbWithBytes(
      bytes: response.bodyBytes,
      currentDb: _db,
      documentsDirectoryProvider: documentsDirectoryProvider,
    );
    _db = handle.db;
    _dbPath = handle.path;
    _primeDbMetadata();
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
        ORDER BY CASE WHEN id = 'GLOBAL' THEN 0 ELSE 1 END, name ASC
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

    // 3b. Annual gain/loss bars & cumulative net-change line for the selected span.
    var netChangeYearlySeries = const <NetChangeYearlyPoint>[];
    if (resolvedEndYear > resolvedStartYear) {
      final annualRows = db.select(
        '''
        SELECT end_year, gain_ha, loss_ha
        FROM net_change_stats
        WHERE aoi_id = ? AND end_year = start_year + 1
          AND start_year >= ? AND end_year <= ?
        ORDER BY end_year ASC
        ''',
        [aoiId, resolvedStartYear, resolvedEndYear],
      );
      final annualByYear = <int, ({double gain, double loss})>{};
      for (final row in annualRows) {
        final year = (row['end_year'] as num).toInt();
        final g = (row['gain_ha'] as num).toDouble().abs();
        final l = -(row['loss_ha'] as num).toDouble().abs();
        annualByYear[year] = (gain: g, loss: l);
      }

      final cumRows = db.select(
        '''
        SELECT end_year, net_change_ha
        FROM net_change_stats
        WHERE aoi_id = ? AND start_year = ?
          AND end_year BETWEEN ? AND ?
        ORDER BY end_year ASC
        ''',
        [aoiId, resolvedStartYear, resolvedStartYear + 1, resolvedEndYear],
      );
      final cumByYear = <int, double>{};
      for (final row in cumRows) {
        final year = (row['end_year'] as num).toInt();
        cumByYear[year] = (row['net_change_ha'] as num).toDouble();
      }

      final series = <NetChangeYearlyPoint>[
        NetChangeYearlyPoint(
          year: resolvedStartYear,
          annualGainHa: 0.0,
          annualLossHa: 0.0,
          cumulativeNetHa: 0.0,
        ),
      ];
      var runningCumulative = 0.0;
      for (var y = resolvedStartYear + 1; y <= resolvedEndYear; y++) {
        final annual = annualByYear[y];
        final g = annual?.gain ?? 0.0;
        final l = annual?.loss ?? 0.0;
        final cum = cumByYear[y] ?? (runningCumulative + g + l);
        runningCumulative = cum;
        series.add(
          NetChangeYearlyPoint(
            year: y,
            annualGainHa: g,
            annualLossHa: l,
            cumulativeNetHa: cum,
          ),
        );
      }
      netChangeYearlySeries = List.unmodifiable(series);
    }

    // 4. Alerts for requested Start Date -> End Date range.
    var totalAlerts = aoi.recentAlerts;
    var alertBuckets = aoi.alertAgeBuckets;
    var alertMonthlySeries = const <AlertMonthlyPoint>[];

    if (_hasMonthlyAlerts) {
      final startMonth = MonthYear.tryParseLabel(alertRefMonth);
      final endMonth = MonthYear.tryParseLabel(alertTargetMonth);
      final startY = startMonth?.year ?? 0;
      final startM = startMonth?.month ?? 1;
      final endY = endMonth?.year ?? 9999;
      final endM = endMonth?.month ?? 12;

      final monthlyRows = db.select(
        '''
        SELECT year, month, alert_count,
               age_gt_24m, age_12_24m, age_6_12m, age_3_6m, age_lt_3m
        FROM alert_monthly_counts
        WHERE aoi_id = ?
          AND (year > ? OR (year = ? AND month >= ?))
          AND (year < ? OR (year = ? AND month <= ?))
        ORDER BY year ASC, month ASC
        ''',
        [aoiId, startY, startY, startM, endY, endY, endM],
      );

      var sumTotal = 0;
      var sumGt24 = 0;
      var sum12to24 = 0;
      var sum6to12 = 0;
      var sum3to6 = 0;
      var sumLt3 = 0;
      final countByMonthIdx = <int, int>{};
      int? firstRowIdx;
      int? lastRowIdx;
      for (final row in monthlyRows) {
        final year = (row['year'] as num).toInt();
        final month = (row['month'] as num).toInt();
        final count = (row['alert_count'] as num).toInt();
        sumTotal += count;
        sumGt24 += (row['age_gt_24m'] as num).toInt();
        sum12to24 += (row['age_12_24m'] as num).toInt();
        sum6to12 += (row['age_6_12m'] as num).toInt();
        sum3to6 += (row['age_3_6m'] as num).toInt();
        sumLt3 += (row['age_lt_3m'] as num).toInt();
        final idx = year * 12 + (month - 1);
        countByMonthIdx[idx] = count;
        firstRowIdx ??= idx;
        lastRowIdx = idx;
      }
      totalAlerts = sumTotal;
      alertBuckets = [sumGt24, sum12to24, sum6to12, sum3to6, sumLt3];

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
        final snapshotIdx = _dbSnapshotIdx ?? rangeEndIdx;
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

    // 5. Age & years since loss (skipped when table is empty).
    double? medianAge;
    double? yearsSinceLoss;
    if (_hasAgeLossRows) {
      final ageLossRows = db.select(
        'SELECT median_age_years, years_since_loss_median '
        'FROM age_loss_stats WHERE aoi_id = ?',
        [aoiId],
      );
      if (ageLossRows.isNotEmpty) {
        medianAge = (ageLossRows.first['median_age_years'] as num).toDouble();
        yearsSinceLoss = (ageLossRows.first['years_since_loss_median'] as num)
            .toDouble();
      }
    }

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
      netChangeYearlySeries: netChangeYearlySeries,
      totalAlerts: totalAlerts,
      alertAgeBuckets: alertBuckets,
      alertMonthlySeries: alertMonthlySeries,
      medianAgeYears: medianAge,
      yearsSinceLossMedian: yearsSinceLoss,
      dbUpdatedAt: _dbUpdatedAt,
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
      mangroveMinLon: _nullableDouble(row, 'mangrove_min_lon'),
      mangroveMinLat: _nullableDouble(row, 'mangrove_min_lat'),
      mangroveMaxLon: _nullableDouble(row, 'mangrove_max_lon'),
      mangroveMaxLat: _nullableDouble(row, 'mangrove_max_lat'),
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

  static double? _nullableDouble(Row row, String column) {
    if (!row.keys.contains(column)) return null;
    return (row[column] as num?)?.toDouble();
  }

  void close() {
    _db?.close();
    _db = null;
    if (_ownsHttpClient) {
      _httpClient.close();
    }
  }
}
