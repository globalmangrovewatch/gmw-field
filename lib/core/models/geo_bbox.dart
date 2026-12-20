import 'package:flutter/foundation.dart';

/// Geographic bounding box in WGS84 degrees.
@immutable
class GeoBbox {
  const GeoBbox({
    required this.west,
    required this.south,
    required this.east,
    required this.north,
  });

  final double west;
  final double south;
  final double east;
  final double north;

  double get centerLon => (west + east) / 2.0;
  double get centerLat => (south + north) / 2.0;

  Map<String, Object?> toJson() => {
    'west': west,
    'south': south,
    'east': east,
    'north': north,
  };

  factory GeoBbox.fromJson(Map<String, Object?> json) => GeoBbox(
    west: (json['west']! as num).toDouble(),
    south: (json['south']! as num).toDouble(),
    east: (json['east']! as num).toDouble(),
    north: (json['north']! as num).toDouble(),
  );
}
