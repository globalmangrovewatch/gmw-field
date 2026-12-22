import 'package:flutter/foundation.dart';

/// Compile-time basemap configuration loaded via `--dart-define-from-file=env.local.json`
/// (or `--dart-define=MAPBOX_ACCESS_TOKEN=...` in CI) so secrets are never committed to Git.
@immutable
class BasemapConfig {
  const BasemapConfig({
    this.mapboxAccessToken = '',
    this.mapboxSatelliteStyle = defaultMapboxSatelliteStyle,
    this.planetTfoApiKey = '',
  });

  /// Reads compile-time `--dart-define` values from the build environment.
  const BasemapConfig.fromEnvironment()
    : mapboxAccessToken = const String.fromEnvironment('MAPBOX_ACCESS_TOKEN'),
      mapboxSatelliteStyle = const String.fromEnvironment(
        'MAPBOX_SATELLITE_STYLE',
        defaultValue: defaultMapboxSatelliteStyle,
      ),
      planetTfoApiKey = const String.fromEnvironment('PLANET_TFO_API_KEY');

  static const String defaultMapboxSatelliteStyle =
      'mapbox/satellite-streets-v12';

  /// Supported annual EOX Sentinel-2 Cloudless mosaic years (2018 onwards).
  static const int eoxMinYear = 2018;
  static const int eoxLatestYear = 2025;
  static const List<String> eoxAvailableYears = [
    '2025',
    '2024',
    '2023',
    '2022',
    '2021',
    '2020',
    '2019',
    '2018',
  ];

  /// Open-licensed EOX Sentinel-2 Cloudless WMTS tile URL template for [year]
  /// (clamped to [eoxMinYear]..[eoxLatestYear], CC BY-NC-SA 4.0).
  static String eoxSatelliteTileUrl(int year) {
    final clampedYear = year.clamp(eoxMinYear, eoxLatestYear);
    return 'https://tiles.maps.eox.at/wmts/1.0.0/s2cloudless-${clampedYear}_3857/default/GoogleMapsCompatible/{z}/{y}/{x}.jpg';
  }

  /// Open-licensed EOX Sentinel-2 Cloudless 2025 global mosaic (CC BY-NC-SA 4.0).
  static const String eox2025SatelliteTileUrl =
      'https://tiles.maps.eox.at/wmts/1.0.0/s2cloudless-2025_3857/default/GoogleMapsCompatible/{z}/{y}/{x}.jpg';

  static String eox2025TileUrlForCoord(int z, int x, int y) =>
      'https://tiles.maps.eox.at/wmts/1.0.0/s2cloudless-2025_3857/default/GoogleMapsCompatible/$z/$y/$x.jpg';

  final String mapboxAccessToken;
  final String mapboxSatelliteStyle;
  final String planetTfoApiKey;

  bool get hasMapboxToken => mapboxAccessToken.trim().isNotEmpty;
  bool get hasPlanetTfoApiKey => planetTfoApiKey.trim().isNotEmpty;

  /// Normalizes `mapbox://styles/user/id` or `user/id` into `user/id`.
  String get normalizedSatelliteStyle {
    const prefix = 'mapbox://styles/';
    final trimmed = mapboxSatelliteStyle.trim();
    final stripped = trimmed.startsWith(prefix)
        ? trimmed.substring(prefix.length)
        : trimmed;
    return stripped.isEmpty ? defaultMapboxSatelliteStyle : stripped;
  }

  /// Mapbox Static Tiles API `@2x` raster endpoint for the configured Satellite
  /// style, or `null` when no Mapbox token was supplied at build time.
  String? get mapboxSatelliteTileUrl {
    if (!hasMapboxToken) return null;
    final token = Uri.encodeQueryComponent(mapboxAccessToken.trim());
    return 'https://api.mapbox.com/styles/v1/$normalizedSatelliteStyle/tiles/256/{z}/{x}/{y}@2x?access_token=$token';
  }

  /// Planet Tropical Forest Observatory (TFO) XYZ raster tile URL template for
  /// [mosaicName], or `null` when no `PLANET_TFO_API_KEY` was supplied.
  String? planetMosaicTileUrl(String mosaicName) {
    if (!hasPlanetTfoApiKey) return null;
    final trimmedName = mosaicName.trim();
    if (trimmedName.isEmpty) return null;
    final key = Uri.encodeQueryComponent(planetTfoApiKey.trim());
    return 'https://tiles.planet.com/basemaps/v1/planet-tiles/$trimmedName/gmap/{z}/{x}/{y}.png?api_key=$key';
  }
}
