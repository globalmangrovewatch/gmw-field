import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gmw_mobile/features/portolan/models/portolan_catalog.dart';
import 'package:gmw_mobile/features/portolan/services/portolan_catalog_service.dart';

final portolanCatalogServiceProvider = Provider<PortolanCatalogService>((ref) {
  final service = PortolanCatalogService(
    defaultCatalogUrl: PortolanCatalogService.defaultProductionCatalogUrl,
  );
  ref.onDispose(service.close);
  return service;
});

class PortolanCatalogNotifier extends AsyncNotifier<PortolanCatalog> {
  @override
  Future<PortolanCatalog> build() async {
    final service = ref.watch(portolanCatalogServiceProvider);
    return service.loadCatalog();
  }

  Future<PortolanCatalog> setCatalogUrl(String? url) async {
    final service = ref.read(portolanCatalogServiceProvider);
    await service.saveCatalogUrl(url);
    state = const AsyncLoading();
    final next = await AsyncValue.guard(
      () => service.loadCatalog(overrideUrl: url),
    );
    state = next;
    return next.requireValue;
  }

  Future<PortolanCatalog> refreshCatalog() async {
    final service = ref.read(portolanCatalogServiceProvider);
    state = const AsyncLoading();
    final next = await AsyncValue.guard(() => service.loadCatalog());
    state = next;
    return next.requireValue;
  }
}

final portolanCatalogProvider =
    AsyncNotifierProvider<PortolanCatalogNotifier, PortolanCatalog>(
      PortolanCatalogNotifier.new,
    );
