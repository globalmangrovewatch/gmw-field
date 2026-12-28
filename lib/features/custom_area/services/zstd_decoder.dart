import 'dart:typed_data';

import 'package:zstandard/zstandard.dart';

/// Function signature for decompressing a single Zstandard frame.
typedef ZstdDecompressFn = Future<Uint8List> Function(Uint8List compressed);

final Zstandard _zstandard = Zstandard();

/// Decompresses a Zstandard-compressed byte buffer using the cross-platform
/// `zstandard` plugin (native FFI on Android/iOS/desktop, Worker/WASM on Web).
Future<Uint8List> defaultZstdDecompress(Uint8List compressed) async {
  final decompressed = await _zstandard.decompress(compressed);
  if (decompressed == null) {
    throw const FormatException('Failed to decompress Zstandard Zarr chunk.');
  }
  return decompressed;
}
