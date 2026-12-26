import 'dart:typed_data';

import 'package:gmw_mobile/features/map/services/change_animation_gif_composer.dart';

/// Encodes GIF89a frames cooperatively on the Web main thread, yielding between
/// frames so progress UI stays responsive.
Future<Uint8List> encodeGifFrames({
  required List<GifFramePayload> frames,
  int maxLongestEdge = 720,
  int samplingFactor = 15,
  void Function(int encodedCount, int totalCount)? onFrameEncoded,
  bool Function()? isCancelled,
}) {
  return composeAndEncodeGifAsync(
    frames: frames,
    maxLongestEdge: maxLongestEdge,
    samplingFactor: samplingFactor,
    onFrameEncoded: onFrameEncoded,
    isCancelled: isCancelled,
  );
}
