import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

/// Result of a GPS locate-me request.
@immutable
class LocationResult {
  const LocationResult.success({required this.lon, required this.lat})
    : errorMessage = null;

  const LocationResult.failure(this.errorMessage) : lon = null, lat = null;

  final double? lon;
  final double? lat;
  final String? errorMessage;

  bool get isSuccess => lon != null && lat != null;
}

/// Cross-platform GPS wrapper around `geolocator` v14 (works offline via GNSS).
class LocationService {
  const LocationService();

  Future<LocationResult> getCurrentLocation() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        return const LocationResult.failure(
          'Location services are disabled. Enable GPS to center on your position.',
        );
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied) {
        return const LocationResult.failure(
          'Location permission denied. Grant access to use GPS Locate.',
        );
      }
      if (permission == LocationPermission.deniedForever) {
        return const LocationResult.failure(
          'Location permission permanently denied. Update permissions in Settings.',
        );
      }

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 10),
        ),
      );
      return LocationResult.success(
        lon: position.longitude,
        lat: position.latitude,
      );
    } on TimeoutException {
      return const LocationResult.failure(
        'GPS fix timed out. Move to an open sky view and try again.',
      );
    } catch (error) {
      return LocationResult.failure('Unable to determine GPS position: $error');
    }
  }
}

final locationServiceProvider = Provider<LocationService>(
  (ref) => const LocationService(),
);
