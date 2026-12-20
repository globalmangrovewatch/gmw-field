import 'dart:async';
import 'dart:io';

import 'package:gmw_mobile/core/connectivity/connectivity_status.dart';

/// Offline-first initial status on mobile/desktop native targets.
ConnectivityStatus get platformInitialConnectivity =>
    ConnectivityStatus.offline;

Future<ConnectivityStatus> platformCheckConnectivity() async {
  try {
    final interfaces = await NetworkInterface.list(
      includeLoopback: false,
      includeLinkLocal: false,
    );
    final hasRoutableAddress = interfaces.any(
      (iface) =>
          iface.addresses.any((addr) => !addr.isLoopback && !addr.isLinkLocal),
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

Stream<ConnectivityStatus> platformWatchConnectivity(
  Duration pollInterval,
) async* {
  yield await platformCheckConnectivity();
  await for (final _ in Stream<void>.periodic(pollInterval)) {
    yield await platformCheckConnectivity();
  }
}
