import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Abstraction over the live MapLibre map view for capturing clean map-only
/// PNG snapshots and synchronizing with rendered frames.
abstract class MapSnapshotSource {
  /// Logical size of the map widget in dp, or `null` if not laid out yet.
  Size? get logicalSize;

  /// Current device pixel ratio of the map widget.
  double get devicePixelRatio;

  /// Captures the rendered map canvas alone as PNG bytes.
  Future<Uint8List?> takeSnapshot({double? pixelRatio});

  /// Waits for the next MapLibre render frame event (or [timeout]).
  Future<void> waitForNextRenderFrame({
    Duration timeout = const Duration(milliseconds: 300),
  });
}

/// Holds the currently mounted [MapSnapshotSource] attached by `GmwMapCanvas`.
class MapSnapshotBridge {
  MapSnapshotSource? _source;

  MapSnapshotSource? get source => _source;

  void attach(MapSnapshotSource source) {
    _source = source;
  }

  void detach(MapSnapshotSource source) {
    if (identical(_source, source)) {
      _source = null;
    }
  }
}

final mapSnapshotBridgeProvider = Provider<MapSnapshotBridge>(
  (ref) => MapSnapshotBridge(),
);
