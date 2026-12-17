import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// High-level device network status for field offline/online UI feedback.
enum ConnectivityStatus { offline, online }

/// Lightweight, offline-safe connectivity detector using active OS network interfaces.
///
/// Never hangs on DNS or HTTP timeouts in Airplane Mode.
class ConnectivityService {
  ConnectivityService({
    Future<ConnectivityStatus> Function()? checkStatus,
    this.pollInterval = const Duration(seconds: 3),
  }) : _checkStatus = checkStatus ?? _defaultCheckStatus;

  final Future<ConnectivityStatus> Function() _checkStatus;
  final Duration pollInterval;

  Future<ConnectivityStatus> checkNow() => _checkStatus();

  Stream<ConnectivityStatus> watchStatus() async* {
    yield await checkNow();
    await for (final _ in Stream<void>.periodic(pollInterval)) {
      yield await checkNow();
    }
  }

  static Future<ConnectivityStatus> _defaultCheckStatus() async {
    try {
      final interfaces = await NetworkInterface.list(
        includeLoopback: false,
        includeLinkLocal: false,
      );
      final hasRoutableAddress = interfaces.any(
        (iface) => iface.addresses.any(
          (addr) => !addr.isLoopback && !addr.isLinkLocal,
        ),
      );
      if (!hasRoutableAddress) {
        return ConnectivityStatus.offline;
      }

      // Confirm actual network route availability (handles virtual interfaces
      // that remain assigned an IP during Airplane Mode on emulators).
      final socket = await Socket.connect(
        '1.1.1.1',
        53,
        timeout: const Duration(milliseconds: 800),
      );
      socket.destroy();
      return ConnectivityStatus.online;
    } catch (_) {
      return ConnectivityStatus.offline;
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
