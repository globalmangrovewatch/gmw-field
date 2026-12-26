import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// One captured animation frame consisting of the map-only PNG, the live
/// `ChangeAnimationBar` overlay PNG, and its display duration in milliseconds.
class GifFramePayload {
  const GifFramePayload({
    required this.mapPngBytes,
    required this.barPngBytes,
    required this.durationMs,
  });

  final Uint8List mapPngBytes;
  final Uint8List barPngBytes;
  final int durationMs;
}

/// Thrown when GIF encoding is cancelled cooperatively between frames.
class GifEncodeCancelledException implements Exception {
  const GifEncodeCancelledException();
}

/// Decodes and composites one map + animation-bar frame pair, scaling to
/// [maxLongestEdge] when needed.
img.Image _composeFrame(
  GifFramePayload payload, {
  required int maxLongestEdge,
  int? targetWidth,
  int? targetHeight,
}) {
  final rawMap = img.decodePng(payload.mapPngBytes);
  if (rawMap == null) {
    throw const FormatException('Failed to decode map snapshot PNG.');
  }

  img.Image mapImage = rawMap;
  if (targetWidth != null && targetHeight != null) {
    if (mapImage.width != targetWidth || mapImage.height != targetHeight) {
      mapImage = img.copyResize(
        mapImage,
        width: targetWidth,
        height: targetHeight,
        interpolation: img.Interpolation.linear,
      );
    }
  } else {
    final longest = math.max(mapImage.width, mapImage.height);
    if (longest > maxLongestEdge) {
      final scale = maxLongestEdge / longest;
      mapImage = img.copyResize(
        mapImage,
        width: math.max(1, (mapImage.width * scale).round()),
        height: math.max(1, (mapImage.height * scale).round()),
        interpolation: img.Interpolation.linear,
      );
    }
  }

  final rawBar = img.decodePng(payload.barPngBytes);
  if (rawBar != null) {
    img.Image barImage = rawBar;
    final maxBarWidth = math.max(1, mapImage.width - 20);
    final maxBarHeight = math.max(1, (mapImage.height * 0.45).round());

    double barScale = 1.0;
    if (barImage.width > maxBarWidth) {
      barScale = math.min(barScale, maxBarWidth / barImage.width);
    }
    if (barImage.height > maxBarHeight) {
      barScale = math.min(barScale, maxBarHeight / barImage.height);
    }
    if (barScale < 1.0) {
      barImage = img.copyResize(
        barImage,
        width: math.max(1, (barImage.width * barScale).round()),
        height: math.max(1, (barImage.height * barScale).round()),
        interpolation: img.Interpolation.linear,
      );
    }

    final dstX = ((mapImage.width - barImage.width) / 2).round();
    final dstY = math.max(8, mapImage.height - barImage.height - 12);
    img.compositeImage(mapImage, barImage, dstX: dstX, dstY: dstY);
  }

  return mapImage;
}

/// Converts milliseconds into GIF89a Graphic Control Extension centiseconds
/// (`1/100 s`), clamped to the valid 16-bit unsigned range.
int durationMsToGifCentiseconds(int durationMs) =>
    (durationMs / 10.0).round().clamp(1, 65535);

/// Pure-Dart synchronous frame compositor and looping GIF89a encoder.
/// Safe to execute inside `Isolate.run` on Android/iOS.
Uint8List composeAndEncodeGif({
  required List<GifFramePayload> frames,
  int maxLongestEdge = 720,
  int samplingFactor = 15,
  void Function(int encodedCount, int totalCount)? onFrameEncoded,
}) {
  if (frames.isEmpty) {
    throw ArgumentError.value(frames, 'frames', 'Must not be empty.');
  }

  final encoder = img.GifEncoder(
    repeat: 0,
    samplingFactor: samplingFactor,
    dispose: 1,
  );

  int? targetWidth;
  int? targetHeight;

  for (var i = 0; i < frames.length; i++) {
    final payload = frames[i];
    final frame = _composeFrame(
      payload,
      maxLongestEdge: maxLongestEdge,
      targetWidth: targetWidth,
      targetHeight: targetHeight,
    );
    targetWidth ??= frame.width;
    targetHeight ??= frame.height;

    encoder.addFrame(
      frame,
      duration: durationMsToGifCentiseconds(payload.durationMs),
    );
    onFrameEncoded?.call(i + 1, frames.length);
  }

  final encoded = encoder.finish();
  if (encoded == null || encoded.isEmpty) {
    throw StateError('GIF encoder returned empty output.');
  }
  return encoded;
}

/// Cooperative async variant used on Flutter Web so the browser event loop
/// stays responsive and cancellation can interrupt between frames.
Future<Uint8List> composeAndEncodeGifAsync({
  required List<GifFramePayload> frames,
  int maxLongestEdge = 720,
  int samplingFactor = 15,
  void Function(int encodedCount, int totalCount)? onFrameEncoded,
  bool Function()? isCancelled,
}) async {
  if (frames.isEmpty) {
    throw ArgumentError.value(frames, 'frames', 'Must not be empty.');
  }

  final encoder = img.GifEncoder(
    repeat: 0,
    samplingFactor: samplingFactor,
    dispose: 1,
  );

  int? targetWidth;
  int? targetHeight;

  for (var i = 0; i < frames.length; i++) {
    if (isCancelled?.call() ?? false) {
      throw const GifEncodeCancelledException();
    }
    final payload = frames[i];
    final frame = _composeFrame(
      payload,
      maxLongestEdge: maxLongestEdge,
      targetWidth: targetWidth,
      targetHeight: targetHeight,
    );
    targetWidth ??= frame.width;
    targetHeight ??= frame.height;

    encoder.addFrame(
      frame,
      duration: durationMsToGifCentiseconds(payload.durationMs),
    );
    onFrameEncoded?.call(i + 1, frames.length);
    await Future<void>.delayed(Duration.zero);
  }

  if (isCancelled?.call() ?? false) {
    throw const GifEncodeCancelledException();
  }

  final encoded = encoder.finish();
  if (encoded == null || encoded.isEmpty) {
    throw StateError('GIF encoder returned empty output.');
  }
  return encoded;
}
