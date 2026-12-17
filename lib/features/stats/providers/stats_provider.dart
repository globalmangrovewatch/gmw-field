import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gmw_mobile/core/constants/gmw_aois.dart';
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
  final db = await ref.watch(statsDatabaseProvider.future);
  final mapState = ref.watch(mapStateProvider);

  final extentConfig = mapState.layer(GmwLayerId.mangroveExtent);
  final changeConfig = mapState.layer(GmwLayerId.mangroveChange);
  final alertsConfig = mapState.layer(GmwLayerId.deforestationAlerts);

  final extentYear = _parseYear(
    extentConfig.primaryPeriodValue,
    fallback: 2025,
  );
  final startYear = _parseYear(changeConfig.primaryPeriodValue, fallback: 2015);
  final endYear = _parseYear(changeConfig.secondaryPeriodValue, fallback: 2025);

  return db.getStatsForAoi(
    aoiId: mapState.activeAoi.id,
    extentYear: extentYear,
    netChangeStartYear: startYear,
    netChangeEndYear: endYear,
    alertRefMonth: alertsConfig.primaryPeriodValue ?? 'Jan 2026',
    alertTargetMonth: alertsConfig.secondaryPeriodValue ?? 'Oct 2026',
  );
});

int _parseYear(String? label, {required int fallback}) {
  if (label == null) return fallback;
  final match = RegExp(r'\d{4}').firstMatch(label);
  if (match == null) return fallback;
  return int.tryParse(match.group(0)!) ?? fallback;
}
