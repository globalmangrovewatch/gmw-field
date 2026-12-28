import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Immutable playback state for the GPU-driven "Change Since `<startYear>`"
/// mangrove time-series animation.
@immutable
class ChangeAnimationState {
  const ChangeAnimationState({
    this.isActive = false,
    this.isPlaying = false,
    this.startYear = 1985,
    this.endYear = 2025,
    this.currentYear = 1985,
    this.speedMultiplier = 1.0,
    this.startRequestId = 0,
  });

  final bool isActive;
  final bool isPlaying;
  final int startYear;
  final int endYear;
  final int currentYear;
  final double speedMultiplier;
  final int startRequestId;

  ChangeAnimationState copyWith({
    bool? isActive,
    bool? isPlaying,
    int? startYear,
    int? endYear,
    int? currentYear,
    double? speedMultiplier,
    int? startRequestId,
  }) {
    return ChangeAnimationState(
      isActive: isActive ?? this.isActive,
      isPlaying: isPlaying ?? this.isPlaying,
      startYear: startYear ?? this.startYear,
      endYear: endYear ?? this.endYear,
      currentYear: currentYear ?? this.currentYear,
      speedMultiplier: speedMultiplier ?? this.speedMultiplier,
      startRequestId: startRequestId ?? this.startRequestId,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChangeAnimationState &&
            other.isActive == isActive &&
            other.isPlaying == isPlaying &&
            other.startYear == startYear &&
            other.endYear == endYear &&
            other.currentYear == currentYear &&
            other.speedMultiplier == speedMultiplier &&
            other.startRequestId == startRequestId);
  }

  @override
  int get hashCode => Object.hash(
    isActive,
    isPlaying,
    startYear,
    endYear,
    currentYear,
    speedMultiplier,
    startRequestId,
  );
}

/// Manages Play/Pause, scrubbing, speed, and year bounds for the Change Since
/// `<startYear>` map animation.
class ChangeAnimationNotifier extends Notifier<ChangeAnimationState> {
  static const int minYear = 1985;
  static const int maxYear = 2025;
  static const Duration baseStepDuration = Duration(milliseconds: 550);

  Timer? _timer;

  @override
  ChangeAnimationState build() {
    ref.onDispose(_cancelTimer);
    return const ChangeAnimationState();
  }

  Duration _stepDuration(double speedMultiplier) {
    final ms = (baseStepDuration.inMilliseconds / speedMultiplier)
        .round()
        .clamp(100, 2000);
    return Duration(milliseconds: ms);
  }

  void _cancelTimer() {
    _timer?.cancel();
    _timer = null;
  }

  void _startTimer() {
    _cancelTimer();
    _timer = Timer.periodic(_stepDuration(state.speedMultiplier), (_) {
      if (!state.isActive || !state.isPlaying) {
        _cancelTimer();
        return;
      }
      if (state.currentYear < state.endYear) {
        final nextYear = state.currentYear + 1;
        final reachedEnd = nextYear >= state.endYear;
        if (reachedEnd) {
          _cancelTimer();
        }
        state = state.copyWith(currentYear: nextYear, isPlaying: !reachedEnd);
      } else {
        _cancelTimer();
        state = state.copyWith(isPlaying: false);
      }
    });
  }

  /// Activates animation mode starting at [startYear] and begins playback.
  void startAnimation({required int startYear, required int endYear}) {
    final s = startYear.clamp(minYear, maxYear - 1);
    final e = endYear.clamp(s + 1, maxYear);
    state = ChangeAnimationState(
      isActive: true,
      isPlaying: true,
      startYear: s,
      endYear: e,
      currentYear: s,
      speedMultiplier: state.speedMultiplier,
      startRequestId: state.startRequestId + 1,
    );
    _startTimer();
  }

  /// Toggles Play/Pause. If paused at [endYear], restarts cleanly from [startYear].
  void togglePlayPause() {
    if (!state.isActive) return;
    if (state.isPlaying) {
      _cancelTimer();
      state = state.copyWith(isPlaying: false);
    } else {
      final restartFrom = state.currentYear >= state.endYear
          ? state.startYear
          : state.currentYear;
      state = state.copyWith(isPlaying: true, currentYear: restartFrom);
      _startTimer();
    }
  }

  /// Scrubs directly to [year] and pauses automatic playback.
  void seekYear(int year) {
    if (!state.isActive) return;
    _cancelTimer();
    final clamped = year.clamp(state.startYear, state.endYear);
    state = state.copyWith(isPlaying: false, currentYear: clamped);
  }

  /// Toggles playback speed between `1×` and `2×`.
  void cycleSpeed() {
    final nextSpeed = state.speedMultiplier == 1.0 ? 2.0 : 1.0;
    state = state.copyWith(speedMultiplier: nextSpeed);
    if (state.isActive && state.isPlaying) {
      _startTimer();
    }
  }

  /// Keeps active animation bounds aligned if the user changes Start/End Year.
  void syncBounds({required int startYear, required int endYear}) {
    if (!state.isActive) return;
    final s = startYear.clamp(minYear, maxYear - 1);
    final e = endYear.clamp(s + 1, maxYear);
    final clampedCurrent = state.currentYear.clamp(s, e);
    if (s == state.startYear &&
        e == state.endYear &&
        clampedCurrent == state.currentYear) {
      return;
    }
    state = state.copyWith(
      startYear: s,
      endYear: e,
      currentYear: clampedCurrent,
    );
  }

  /// Pauses automatic playback without altering [currentYear] or [isActive].
  void pausePlayback() {
    _cancelTimer();
    if (!state.isPlaying) return;
    state = state.copyWith(isPlaying: false);
  }

  /// Restores [currentYear] and optional playback after a GIF export completes.
  void restoreAfterExport({
    required int currentYear,
    required bool resumePlayback,
  }) {
    if (!state.isActive) return;
    final clamped = currentYear.clamp(state.startYear, state.endYear);
    _cancelTimer();
    state = state.copyWith(currentYear: clamped, isPlaying: resumePlayback);
    if (resumePlayback) {
      _startTimer();
    }
  }

  /// Exits animation mode and restores normal static map layers.
  void stopAnimation() {
    _cancelTimer();
    if (!state.isActive && !state.isPlaying) return;
    state = state.copyWith(isActive: false, isPlaying: false);
  }
}

final changeAnimationProvider =
    NotifierProvider<ChangeAnimationNotifier, ChangeAnimationState>(
      ChangeAnimationNotifier.new,
    );
