import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gmw_mobile/features/mosaics/models/planet_tfo_mosaic.dart';
import 'package:gmw_mobile/features/mosaics/services/planet_tfo_service.dart';

final planetTfoServiceProvider = Provider<PlanetTfoService>((ref) {
  final service = PlanetTfoService();
  ref.onDispose(service.close);
  return service;
});

class PlanetTfoMosaicsNotifier extends AsyncNotifier<List<PlanetTfoMosaic>> {
  @override
  Future<List<PlanetTfoMosaic>> build() async {
    final service = ref.watch(planetTfoServiceProvider);
    return service.loadMosaics();
  }

  Future<void> refresh() async {
    final service = ref.read(planetTfoServiceProvider);
    final latest = await service.loadMosaics();
    if (latest.isNotEmpty) {
      state = AsyncData(latest);
    }
  }
}

final planetTfoMosaicsProvider =
    AsyncNotifierProvider<PlanetTfoMosaicsNotifier, List<PlanetTfoMosaic>>(
      PlanetTfoMosaicsNotifier.new,
    );
