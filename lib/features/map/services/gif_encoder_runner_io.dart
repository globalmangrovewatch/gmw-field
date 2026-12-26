import 'dart:isolate';
import 'dart:typed_data';

import 'package:gmw_mobile/features/map/services/change_animation_gif_composer.dart';

/// Runs frame compositing and GIF89a quantization on a background isolate so
/// Android/iOS UI remains smooth during export.
Future<Uint8List> encodeGifFrames({
  required List<GifFramePayload> frames,
  int maxLongestEdge = 720,
  int samplingFactor = 15,
  void Function(int encodedCount, int totalCount)? onFrameEncoded,
  bool Function()? isCancelled,
}) async {
  if (isCancelled?.call() ?? false) {
    throw const GifEncodeCancelledException();
  }
  final result = await Isolate.run(
    () => composeAndEncodeGif(
      frames: frames,
      maxLongestEdge: maxLongestEdge,
      samplingFactor: samplingFactor,
    ),
  );
  onFrameEncoded?.call(frames.length, frames.length);
  return result;
}
