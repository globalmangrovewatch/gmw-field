import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gmw_mobile/core/constants/gmw_aois.dart';
import 'package:gmw_mobile/features/custom_area/providers/custom_area_provider.dart';
import 'package:gmw_mobile/features/map/models/map_layer_state.dart';
import 'package:gmw_mobile/features/map/providers/map_state_provider.dart';
import 'package:gmw_mobile/features/stats/models/aoi_stats_snapshot.dart';
import 'package:gmw_mobile/features/stats/services/gmw_stats_database.dart';

final statsDatabaseProvider = FutureProvider<GmwStatsDatabase>((ref) async {
  final db = GmwStatsDatabase();
  await db.initialize();
  ref.onDispose(db.close);
  return db;
});

class AoiSearchQueryNotifier extends Notifier<String> {
  @override
  String build() => '';

  void setQuery(String value) => state = value;
  void clear() => state = '';
}

final aoiSearchQueryProvider = NotifierProvider<AoiSearchQueryNotifier, String>(
  AoiSearchQueryNotifier.new,
);

final aoiSearchResultsProvider = FutureProvider<List<AreaOfInterest>>((
  ref,
) async {
  final query = ref.watch(aoiSearchQueryProvider);
  final db = await ref.watch(statsDatabaseProvider.future);
  return db.searchAois(query);
});

/// All Country AOIs available in `gmw_stats.sqlite` for offline downloads.
final offlineCountriesProvider = FutureProvider<List<AreaOfInterest>>((
  ref,
) async {
  final db = await ref.watch(statsDatabaseProvider.future);
  return db
      .searchAois('', limit: 200)
      .where((aoi) => aoi.category == 'Country')
      .toList();
});

final activeAoiStatsProvider = FutureProvider<AoiStatsSnapshot?>((ref) async {
  final queryKey = ref.watch(
    mapStateProvider.select((s) {
      final extentConfig = s.layer(GmwLayerId.mangroveExtent);
      final changeConfig = s.layer(GmwLayerId.mangroveChange);
      final alertsConfig = s.layer(GmwLayerId.deforestationAlerts);
      return (
        activeAoi: s.activeAoi,
        aoiId: s.activeAoi.id,
        extentPeriod: extentConfig.primaryPeriodValue,
        changeStart: changeConfig.primaryPeriodValue,
        changeEnd: changeConfig.secondaryPeriodValue,
        alertsStart: alertsConfig.primaryPeriodValue,
        alertsEnd: alertsConfig.secondaryPeriodValue,
      );
    }),
  );

  final extentYear = _parseYear(queryKey.extentPeriod, fallback: 2025);
  final startYear = _parseYear(queryKey.changeStart, fallback: 1985);
  final endYear = _parseYear(queryKey.changeEnd, fallback: 2025);

  if (queryKey.activeAoi.isCustom) {
    final customAreas = ref.watch(customAreasProvider);
    final custom = findActiveCustomArea(customAreas, queryKey.activeAoi);
    if (custom != null) {
      return custom.analysis.toStatsSnapshot(
        aoi: queryKey.activeAoi,
        extentYear: extentYear,
        netChangeStartYear: startYear,
        netChangeEndYear: endYear,
        alertRefMonth: queryKey.alertsStart ?? 'Jan 2026',
        alertTargetMonth: queryKey.alertsEnd ?? 'Oct 2026',
      );
    }
  }

  final db = await ref.watch(statsDatabaseProvider.future);
  return db.getStatsForAoi(
    aoiId: queryKey.aoiId,
    extentYear: extentYear,
    netChangeStartYear: startYear,
    netChangeEndYear: endYear,
    alertRefMonth: queryKey.alertsStart ?? 'Jan 2026',
    alertTargetMonth: queryKey.alertsEnd ?? 'Oct 2026',
  );
});

final RegExp _yearPattern = RegExp(r'\d{4}');

int _parseYear(String? label, {required int fallback}) {
  if (label == null) return fallback;
  final match = _yearPattern.firstMatch(label);
  if (match == null) return fallback;
  return int.tryParse(match.group(0)!) ?? fallback;
}
