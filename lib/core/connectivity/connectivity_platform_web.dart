import 'dart:async';
import 'dart:js_interop';

import 'package:gmw_mobile/core/connectivity/connectivity_status.dart';
import 'package:web/web.dart' as web;

ConnectivityStatus _currentBrowserStatus() => web.window.navigator.onLine
    ? ConnectivityStatus.online
    : ConnectivityStatus.offline;

/// Synchronous initial browser network status to avoid an offline flash on Web.
ConnectivityStatus get platformInitialConnectivity => _currentBrowserStatus();

Future<ConnectivityStatus> platformCheckConnectivity() async =>
    _currentBrowserStatus();

Stream<ConnectivityStatus> platformWatchConnectivity(Duration pollInterval) {
  late StreamController<ConnectivityStatus> controller;
  late final JSFunction onOnline = ((web.Event _) {
    if (!controller.isClosed) {
      controller.add(ConnectivityStatus.online);
    }
  }).toJS;
  late final JSFunction onOffline = ((web.Event _) {
    if (!controller.isClosed) {
      controller.add(ConnectivityStatus.offline);
    }
  }).toJS;

  controller = StreamController<ConnectivityStatus>(
    onListen: () {
      controller.add(_currentBrowserStatus());
      web.window.addEventListener('online', onOnline);
      web.window.addEventListener('offline', onOffline);
    },
    onCancel: () {
      web.window.removeEventListener('online', onOnline);
      web.window.removeEventListener('offline', onOffline);
    },
  );
  return controller.stream;
}
