import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gmw_mobile/features/map/providers/change_animation_provider.dart';
import 'package:gmw_mobile/features/map/services/change_animation_gif_composer.dart';
import 'package:gmw_mobile/features/map/services/gif_encoder_runner.dart';
import 'package:gmw_mobile/features/map/services/gif_file_saver.dart';
import 'package:gmw_mobile/features/map/services/map_snapshot_bridge.dart';

/// Current stage of the GIF export pipeline.
enum ChangeAnimationExportPhase { idle, capturing, encoding, saving }

/// Immutable export progress state observed by `ChangeAnimationBar` and
/// `GmwMapCanvas`.
@immutable
class ChangeAnimationExportState {
  const ChangeAnimationExportState({
    this.phase = ChangeAnimationExportPhase.idle,
    this.currentStep = 0,
    this.totalSteps = 0,
  });

  final ChangeAnimationExportPhase phase;
  final int currentStep;
  final int totalSteps;

  bool get isExporting => phase != ChangeAnimationExportPhase.idle;

  ChangeAnimationExportState copyWith({
    ChangeAnimationExportPhase? phase,
    int? currentStep,
    int? totalSteps,
  }) {
    return ChangeAnimationExportState(
      phase: phase ?? this.phase,
      currentStep: currentStep ?? this.currentStep,
      totalSteps: totalSteps ?? this.totalSteps,
    );
  }
}

/// Result returned from [ChangeAnimationExportNotifier.exportGif].
class ChangeAnimationExportResult {
  const ChangeAnimationExportResult._({
    required this.succeeded,
    required this.cancelled,
    this.fileName,
    this.byteLength,
    this.frameCount,
    this.errorMessage,
  });

  const ChangeAnimationExportResult.success({
    required String fileName,
    required int byteLength,
    required int frameCount,
  }) : this._(
         succeeded: true,
         cancelled: false,
         fileName: fileName,
         byteLength: byteLength,
         frameCount: frameCount,
       );

  const ChangeAnimationExportResult.cancelled()
    : this._(succeeded: false, cancelled: true);

  const ChangeAnimationExportResult.failure(String message)
    : this._(succeeded: false, cancelled: false, errorMessage: message);

  final bool succeeded;
  final bool cancelled;
  final String? fileName;
  final int? byteLength;
  final int? frameCount;
  final String? errorMessage;
}

typedef GifEncodeFn = Future<Uint8List> Function({
  required List<GifFramePayload> frames,
  int maxLongestEdge,
  int samplingFactor,
  void Function(int encodedCount, int totalCount)? onFrameEncoded,
  bool Function()? isCancelled,
});

typedef GifFileSaverFn = Future<GifSaveOutcome> Function({
  required Uint8List bytes,
  required String fileName,
  Rect? sharePositionOrigin,
});

final gifEncodeFnProvider = Provider<GifEncodeFn>((ref) => encodeGifFrames);
final gifFileSaverProvider = Provider<GifFileSaverFn>((ref) => saveOrShareGif);

/// Orchestrates deterministic year-by-year frame capture (map canvas only +
/// live `ChangeAnimationBar` overlay), GIF89a encoding, and download/share.
class ChangeAnimationExportNotifier
    extends Notifier<ChangeAnimationExportState> {
  static const int finalFrameDurationMs = 3000;
  static const int maxOutputLongestEdge = 720;

  bool _cancelRequested = false;

  @override
  ChangeAnimationExportState build() => const ChangeAnimationExportState();

  /// Requests cooperative cancellation of an active export.
  void cancelExport() {
    if (!state.isExporting) return;
    _cancelRequested = true;
  }

  /// Captures the active animation range for the current visible map bbox,
  /// composites only the map + live slider bar, encodes a looping GIF89a, and
  /// triggers browser download (Web) or native share sheet (Android/iOS).
  Future<ChangeAnimationExportResult> exportGif({
    required GlobalKey barBoundaryKey,
    Rect? sharePositionOrigin,
  }) async {
    if (state.isExporting) {
      return const ChangeAnimationExportResult.cancelled();
    }

    final anim = ref.read(changeAnimationProvider);
    if (!anim.isActive) {
      return const ChangeAnimationExportResult.failure(
        'Open the Change Animation first before exporting.',
      );
    }

    final bridge = ref.read(mapSnapshotBridgeProvider);
    final source = bridge.source;
    if (source == null) {
      return const ChangeAnimationExportResult.failure(
        'Map is not ready yet. Please wait a moment and try again.',
      );
    }

    final mapSize = source.logicalSize;
    if (mapSize == null || mapSize.isEmpty) {
      return const ChangeAnimationExportResult.failure(
        'Map viewport has no size yet.',
      );
    }

    final originalYear = anim.currentYear;
    final wasPlaying = anim.isPlaying;
    final startYear = anim.startYear;
    final endYear = anim.endYear;
    final totalSteps = endYear - startYear + 1;
    final stepMs =
        (ChangeAnimationNotifier.baseStepDuration.inMilliseconds /
                anim.speedMultiplier)
            .round()
            .clamp(100, 2000);

    final animNotifier = ref.read(changeAnimationProvider.notifier);
    final encodeFn = ref.read(gifEncodeFnProvider);
    final saverFn = ref.read(gifFileSaverProvider);

    _cancelRequested = false;
    animNotifier.pausePlayback();
    state = ChangeAnimationExportState(
      phase: ChangeAnimationExportPhase.capturing,
      currentStep: 0,
      totalSteps: totalSteps,
    );

    try {
      // Allow ChangeAnimationBar to hide export/close chrome and GmwMapCanvas
      // to enable its onRenderFrame waiter before capturing frame 1.
      await WidgetsBinding.instance.endOfFrame;

      final maxDim = math.max(mapSize.width, mapSize.height);
      final mapCaptureRatio = (maxOutputLongestEdge / maxDim).clamp(
        0.25,
        source.devicePixelRatio,
      );
      final estMapW = mapSize.width * mapCaptureRatio;

      final barObject = barBoundaryKey.currentContext?.findRenderObject();
      final barLogicalSize =
          (barObject is RenderRepaintBoundary && barObject.hasSize)
          ? barObject.size
          : const Size(360, 120);
      final desiredBarW = math.min(
        estMapW - 20.0,
        math.max(
          barLogicalSize.width * mapCaptureRatio,
          math.min(440.0, estMapW * 0.88),
        ),
      );
      final barCaptureRatio =
          (desiredBarW / math.max(1.0, barLogicalSize.width)).clamp(0.5, 2.0);

      final frames = <GifFramePayload>[];

      for (var year = startYear; year <= endYear; year++) {
        if (_cancelRequested) {
          throw const GifEncodeCancelledException();
        }

        final step = year - startYear + 1;
        state = state.copyWith(
          phase: ChangeAnimationExportPhase.capturing,
          currentStep: step,
          totalSteps: totalSteps,
        );

        final renderFrameFuture = source.waitForNextRenderFrame(
          timeout: const Duration(milliseconds: 300),
        );
        animNotifier.seekYear(year);

        await WidgetsBinding.instance.endOfFrame;
        await renderFrameFuture;

        if (!kIsWeb) {
          // Ensure _SnapshotBoundary around the native Texture paints the new frame.
          await WidgetsBinding.instance.endOfFrame;
        } else {
          await Future<void>.delayed(const Duration(milliseconds: 40));
        }

        if (_cancelRequested) {
          throw const GifEncodeCancelledException();
        }

        var mapPng = await source.takeSnapshot(pixelRatio: mapCaptureRatio);
        if (mapPng == null) {
          await WidgetsBinding.instance.endOfFrame;
          await Future<void>.delayed(const Duration(milliseconds: 50));
          mapPng = await source.takeSnapshot(pixelRatio: mapCaptureRatio);
        }
        if (mapPng == null) {
          throw StateError('Unable to capture map frame for $year.');
        }

        final barPng = await _captureBarPng(
          barBoundaryKey,
          pixelRatio: barCaptureRatio,
        );
        if (barPng == null) {
          throw StateError(
            'Unable to capture animation control bar for $year.',
          );
        }

        frames.add(
          GifFramePayload(
            mapPngBytes: mapPng,
            barPngBytes: barPng,
            durationMs: year == endYear ? finalFrameDurationMs : stepMs,
          ),
        );
      }

      if (_cancelRequested) {
        throw const GifEncodeCancelledException();
      }

      state = state.copyWith(
        phase: ChangeAnimationExportPhase.encoding,
        currentStep: 0,
        totalSteps: totalSteps,
      );

      final gifBytes = await encodeFn(
        frames: frames,
        maxLongestEdge: maxOutputLongestEdge,
        samplingFactor: 15,
        onFrameEncoded: (encodedCount, totalCount) {
          if (state.phase == ChangeAnimationExportPhase.encoding) {
            state = state.copyWith(
              currentStep: encodedCount,
              totalSteps: totalCount,
            );
          }
        },
        isCancelled: () => _cancelRequested,
      );

      if (_cancelRequested) {
        throw const GifEncodeCancelledException();
      }

      state = state.copyWith(
        phase: ChangeAnimationExportPhase.saving,
        currentStep: totalSteps,
        totalSteps: totalSteps,
      );

      final fileName = 'gmw_change_${startYear}_$endYear.gif';
      await saverFn(
        bytes: gifBytes,
        fileName: fileName,
        sharePositionOrigin: sharePositionOrigin,
      );

      return ChangeAnimationExportResult.success(
        fileName: fileName,
        byteLength: gifBytes.length,
        frameCount: frames.length,
      );
    } on GifEncodeCancelledException {
      return const ChangeAnimationExportResult.cancelled();
    } catch (error) {
      return ChangeAnimationExportResult.failure(error.toString());
    } finally {
      _cancelRequested = false;
      state = const ChangeAnimationExportState();
      animNotifier.restoreAfterExport(
        currentYear: originalYear,
        resumePlayback: wasPlaying,
      );
    }
  }

  Future<Uint8List?> _captureBarPng(
    GlobalKey boundaryKey, {
    required double pixelRatio,
  }) async {
    final renderObject = boundaryKey.currentContext?.findRenderObject();
    if (renderObject is! RenderRepaintBoundary) return null;
    final image = await renderObject.toImage(pixelRatio: pixelRatio);
    try {
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      return byteData == null ? null : Uint8List.sublistView(byteData);
    } finally {
      image.dispose();
    }
  }
}

final changeAnimationExportProvider =
    NotifierProvider<ChangeAnimationExportNotifier, ChangeAnimationExportState>(
      ChangeAnimationExportNotifier.new,
    );
