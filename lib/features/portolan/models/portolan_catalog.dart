import 'package:flutter/foundation.dart';
import 'package:gmw_mobile/features/map/models/map_layer_state.dart';

/// Whether a Portolan PMTiles visualization asset contains vector or raster tiles.
enum PortolanTileType { vector, raster }

/// Metadata for a single GMW map layer asset discovered in a Portolan v0.3.0 STAC catalog.
@immutable
class PortolanLayerAsset {
  const PortolanLayerAsset({
    required this.layerId,
    required this.title,
    required this.tileType,
    required this.updatedAt,
    required this.estimatedMbPerAoi,
    this.pmtilesUrl,
    this.sourceLayer,
    this.etag,
    this.temporalStart,
    this.temporalEnd,
    this.yearlyPmtilesUrls = const {},
    this.yearlySourceLayers = const {},
  });

  final GmwLayerId layerId;
  final String title;
  final PortolanTileType tileType;

  /// Absolute HTTPS URL to the global `.pmtiles` archive, or `null` when using the local fixture.
  final String? pmtilesUrl;
  final String? sourceLayer;
  final String updatedAt;
  final String? etag;
  final int estimatedMbPerAoi;

  /// Optional ISO-8601 temporal bounds from STAC `extent.temporal.interval`.
  final String? temporalStart;
  final String? temporalEnd;

  /// Optional per-year PMTiles URLs (e.g. `gmw-v4112` 1985–2025 annual timeseries).
  final Map<int, String> yearlyPmtilesUrls;

  /// Optional per-year vector `source-layer` names matching [yearlyPmtilesUrls].
  final Map<int, String> yearlySourceLayers;

  bool get isRemote =>
      pmtilesUrl != null &&
      (pmtilesUrl!.startsWith('https://') || pmtilesUrl!.startsWith('http://'));

  /// Returns an asset pointing to [year]'s PMTiles URL and `source-layer` when
  /// available in [yearlyPmtilesUrls], otherwise returns `this`.
  PortolanLayerAsset resolveForYear(int? year) {
    if (year == null) return this;
    final yearUrl = yearlyPmtilesUrls[year];
    if (yearUrl == null) return this;
    return PortolanLayerAsset(
      layerId: layerId,
      title: title,
      tileType: tileType,
      updatedAt: updatedAt,
      estimatedMbPerAoi: estimatedMbPerAoi,
      pmtilesUrl: yearUrl,
      sourceLayer: yearlySourceLayers[year] ?? sourceLayer,
      etag: etag,
      temporalStart: temporalStart,
      temporalEnd: temporalEnd,
      yearlyPmtilesUrls: yearlyPmtilesUrls,
      yearlySourceLayers: yearlySourceLayers,
    );
  }

  Map<String, Object?> toJson() => {
    'layerId': layerId.name,
    'title': title,
    'tileType': tileType.name,
    'pmtilesUrl': pmtilesUrl,
    'sourceLayer': sourceLayer,
    'updatedAt': updatedAt,
    'etag': etag,
    'temporalStart': temporalStart,
    'temporalEnd': temporalEnd,
    'estimatedMbPerAoi': estimatedMbPerAoi,
    'yearlyPmtilesUrls': {
      for (final entry in yearlyPmtilesUrls.entries)
        entry.key.toString(): entry.value,
    },
    'yearlySourceLayers': {
      for (final entry in yearlySourceLayers.entries)
        entry.key.toString(): entry.value,
    },
  };

  factory PortolanLayerAsset.fromJson(Map<String, Object?> json) {
    final layerName = json['layerId']! as String;
    final tileTypeName = json['tileType'] as String? ?? 'vector';
    final rawYearlyUrls =
        json['yearlyPmtilesUrls'] as Map<String, Object?>? ?? const {};
    final rawYearlyLayers =
        json['yearlySourceLayers'] as Map<String, Object?>? ?? const {};
    return PortolanLayerAsset(
      layerId: GmwLayerId.values.byName(layerName),
      title: json['title'] as String? ?? layerName,
      tileType: PortolanTileType.values.byName(tileTypeName),
      pmtilesUrl: json['pmtilesUrl'] as String?,
      sourceLayer: json['sourceLayer'] as String?,
      updatedAt: json['updatedAt'] as String? ?? '',
      etag: json['etag'] as String?,
      temporalStart: json['temporalStart'] as String?,
      temporalEnd: json['temporalEnd'] as String?,
      estimatedMbPerAoi: (json['estimatedMbPerAoi'] as num?)?.toInt() ?? 16,
      yearlyPmtilesUrls: {
        for (final entry in rawYearlyUrls.entries)
          if (int.tryParse(entry.key) != null && entry.value is String)
            int.parse(entry.key): entry.value! as String,
      },
      yearlySourceLayers: {
        for (final entry in rawYearlyLayers.entries)
          if (int.tryParse(entry.key) != null && entry.value is String)
            int.parse(entry.key): entry.value! as String,
      },
    );
  }
}

/// Metadata for the pre-computed SQLite & canonical GeoParquet stats assets in Portolan.
@immutable
class PortolanStatsAsset {
  const PortolanStatsAsset({
    required this.updatedAt,
    this.sqliteUrl,
    this.parquetUrl,
    this.etag,
  });

  final String? sqliteUrl;
  final String? parquetUrl;
  final String updatedAt;
  final String? etag;

  bool get hasRemoteSqlite =>
      sqliteUrl != null &&
      (sqliteUrl!.startsWith('https://') || sqliteUrl!.startsWith('http://'));

  Map<String, Object?> toJson() => {
    'sqliteUrl': sqliteUrl,
    'parquetUrl': parquetUrl,
    'updatedAt': updatedAt,
    'etag': etag,
  };

  factory PortolanStatsAsset.fromJson(Map<String, Object?> json) {
    return PortolanStatsAsset(
      sqliteUrl: json['sqliteUrl'] as String?,
      parquetUrl: json['parquetUrl'] as String?,
      updatedAt: json['updatedAt'] as String? ?? '',
      etag: json['etag'] as String?,
    );
  }
}

/// Metadata for a self-hosted Protomaps vector basemap discovered in Portolan.
@immutable
class PortolanBasemapAsset {
  const PortolanBasemapAsset({
    required this.pmtilesUrl,
    required this.updatedAt,
    this.whiteStyleUrl,
    this.blackStyleUrl,
  });

  final String pmtilesUrl;
  final String updatedAt;
  final String? whiteStyleUrl;
  final String? blackStyleUrl;

  bool get isRemote =>
      pmtilesUrl.startsWith('https://') || pmtilesUrl.startsWith('http://');

  Map<String, Object?> toJson() => {
    'pmtilesUrl': pmtilesUrl,
    'updatedAt': updatedAt,
    'whiteStyleUrl': whiteStyleUrl,
    'blackStyleUrl': blackStyleUrl,
  };

  factory PortolanBasemapAsset.fromJson(Map<String, Object?> json) {
    return PortolanBasemapAsset(
      pmtilesUrl: json['pmtilesUrl']! as String,
      updatedAt: json['updatedAt'] as String? ?? '',
      whiteStyleUrl: json['whiteStyleUrl'] as String?,
      blackStyleUrl: json['blackStyleUrl'] as String?,
    );
  }
}

/// Metadata for persistent/stable mangroves (1985–2025) discovered in Portolan,
/// used as the static deep-teal backdrop during Change Since `<startYear>` animation.
@immutable
class PortolanStableMangrovesAsset {
  const PortolanStableMangrovesAsset({
    required this.pmtilesUrl,
    required this.sourceLayer,
    required this.updatedAt,
  });

  final String pmtilesUrl;
  final String sourceLayer;
  final String updatedAt;

  bool get isRemote =>
      pmtilesUrl.startsWith('https://') || pmtilesUrl.startsWith('http://');

  Map<String, Object?> toJson() => {
    'pmtilesUrl': pmtilesUrl,
    'sourceLayer': sourceLayer,
    'updatedAt': updatedAt,
  };

  factory PortolanStableMangrovesAsset.fromJson(Map<String, Object?> json) {
    return PortolanStableMangrovesAsset(
      pmtilesUrl: json['pmtilesUrl']! as String,
      sourceLayer: json['sourceLayer'] as String? ?? 'gmw_v4112_stable',
      updatedAt: json['updatedAt'] as String? ?? '',
    );
  }
}

/// Resolved Portolan SDI v0.3.0 STAC catalog containing global PMTiles layers and stats DB.
@immutable
class PortolanCatalog {
  const PortolanCatalog({
    required this.title,
    required this.portolanVersion,
    required this.updatedAt,
    required this.layers,
    this.catalogUrl,
    this.statsAsset,
    this.basemapAsset,
    this.stableMangrovesAsset,
    this.loadedFromCache = false,
  });

  final String? catalogUrl;
  final String title;
  final String portolanVersion;
  final String updatedAt;
  final Map<GmwLayerId, PortolanLayerAsset> layers;
  final PortolanStatsAsset? statsAsset;
  final PortolanBasemapAsset? basemapAsset;
  final PortolanStableMangrovesAsset? stableMangrovesAsset;
  final bool loadedFromCache;

  bool get isRemote => catalogUrl != null && catalogUrl!.isNotEmpty;

  Map<String, Object?> toJson() => {
    'catalogUrl': catalogUrl,
    'title': title,
    'portolanVersion': portolanVersion,
    'updatedAt': updatedAt,
    'layers': {
      for (final entry in layers.entries) entry.key.name: entry.value.toJson(),
    },
    'statsAsset': statsAsset?.toJson(),
    'basemapAsset': basemapAsset?.toJson(),
    'stableMangrovesAsset': stableMangrovesAsset?.toJson(),
  };

  factory PortolanCatalog.fromJson(
    Map<String, Object?> json, {
    bool loadedFromCache = false,
  }) {
    final rawLayers = json['layers'] as Map<String, Object?>? ?? const {};
    final parsedLayers = <GmwLayerId, PortolanLayerAsset>{};
    for (final entry in rawLayers.entries) {
      final rawLayer = entry.value;
      if (rawLayer is! Map<String, Object?>) continue;
      final layerName = rawLayer['layerId'] as String?;
      if (layerName == null ||
          !GmwLayerId.values.any((v) => v.name == layerName)) {
        continue;
      }
      final asset = PortolanLayerAsset.fromJson(rawLayer);
      parsedLayers[asset.layerId] = asset;
    }
    final rawStats = json['statsAsset'] as Map<String, Object?>?;
    final rawBasemap = json['basemapAsset'] as Map<String, Object?>?;
    final rawStable = json['stableMangrovesAsset'] as Map<String, Object?>?;
    return PortolanCatalog(
      catalogUrl: json['catalogUrl'] as String?,
      title: json['title'] as String? ?? 'Global Mangrove Watch — Portolan SDI',
      portolanVersion: json['portolanVersion'] as String? ?? '0.3.0',
      updatedAt: json['updatedAt'] as String? ?? '',
      layers: parsedLayers,
      statsAsset: rawStats != null
          ? PortolanStatsAsset.fromJson(rawStats)
          : null,
      basemapAsset: rawBasemap != null
          ? PortolanBasemapAsset.fromJson(rawBasemap)
          : null,
      stableMangrovesAsset: rawStable != null
          ? PortolanStableMangrovesAsset.fromJson(rawStable)
          : null,
      loadedFromCache: loadedFromCache,
    );
  }
}
