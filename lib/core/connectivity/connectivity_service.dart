import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gmw_mobile/core/connectivity/connectivity_platform.dart';
import 'package:gmw_mobile/core/connectivity/connectivity_status.dart';

export 'package:gmw_mobile/core/connectivity/connectivity_status.dart';

/// Lightweight, offline-safe connectivity detector.
///
/// On native platforms, inspects OS network interfaces + fast TCP probe so it
/// never hangs in Airplane Mode. On Web, listens to `window.navigator.onLine`
/// and browser `online`/`offline` events.
class ConnectivityService {
  ConnectivityService({
    Future<ConnectivityStatus> Function()? checkStatus,
    this.pollInterval = const Duration(seconds: 3),
  }) : _customCheckStatus = checkStatus;

  final Future<ConnectivityStatus> Function()? _customCheckStatus;
  final Duration pollInterval;

  /// Platform-appropriate fallback status before the first stream event lands.
  static ConnectivityStatus get initialStatus => platformInitialConnectivity;

  Future<ConnectivityStatus> checkNow() =>
      _customCheckStatus?.call() ?? platformCheckConnectivity();

  Stream<ConnectivityStatus> watchStatus() {
    final customCheck = _customCheckStatus;
    if (customCheck == null) {
      return platformWatchConnectivity(pollInterval);
    }
    return _pollCustomCheck(customCheck);
  }

  Stream<ConnectivityStatus> _pollCustomCheck(
    Future<ConnectivityStatus> Function() check,
  ) async* {
    yield await check();
    await for (final _ in Stream<void>.periodic(pollInterval)) {
      yield await check();
    }
  }
}

final connectivityServiceProvider = Provider<ConnectivityService>(
  (ref) => ConnectivityService(),
);

final connectivityStatusProvider = StreamProvider<ConnectivityStatus>((ref) {
  final service = ref.watch(connectivityServiceProvider);
  return service.watchStatus().distinct();
});
