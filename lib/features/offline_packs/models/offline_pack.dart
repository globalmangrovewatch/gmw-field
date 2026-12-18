import 'package:flutter/foundation.dart';
import 'package:gmw_mobile/features/map/models/map_layer_state.dart';
import 'package:gmw_mobile/features/offline_packs/services/pmtiles_v3.dart';

/// Describes the locally persisted offline datasets available in the app's documents directory.
@immutable
class LocalDataCatalog {
  const LocalDataCatalog({
    required this.storageDirectoryPath,
    required this.pmtilesSourceLayer,
    required this.basemapGeoJson,
    required this.extentGeoJson,
    required this.changeGeoJson,
    required this.alertsGeoJson,
    required this.totalBytesOnDisk,
    this.pmtilesUri,
    this.protomapsWhiteStyleJson,
    this.protomapsBlackStyleJson,
  });

  final String storageDirectoryPath;
  final String? pmtilesUri;
  final String pmtilesSourceLayer;
  final String basemapGeoJson;
  final String extentGeoJson;
  final String changeGeoJson;
  final String alertsGeoJson;
  final String? protomapsWhiteStyleJson;
  final String? protomapsBlackStyleJson;
  final int totalBytesOnDisk;

  bool get usingPmTiles => pmtilesUri != null;

  String get formattedDiskSize {
    if (totalBytesOnDisk >= 1024 * 1024) {
      return '${(totalBytesOnDisk / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    final kb = (totalBytesOnDisk / 1024).ceil();
    return '$kb KB';
  }
}

/// Sync freshness state for a cached offline region pack.
enum OfflinePackSyncStatus { synced, outdated }

/// Resolved local `pmtiles://file:///...` source paired with its vector `source-layer`.
@immutable
class LocalPmTilesSource {
  const LocalPmTilesSource({required this.uri, this.sourceLayer});

  final String uri;
  final String? sourceLayer;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is LocalPmTilesSource &&
            other.uri == uri &&
            other.sourceLayer == sourceLayer);
  }

  @override
  int get hashCode => Object.hash(uri, sourceLayer);
}

/// Resolved per-year Mangrove Extent, non-extent overlays, and offline basemap
/// PMTiles sources on disk.
@immutable
class ResolvedOfflineSources {
  const ResolvedOfflineSources({
    this.extentByYear = const {},
    this.layers = const {},
    this.basemap,
    this.vectorBasemap,
  });

  final Map<int, LocalPmTilesSource> extentByYear;
  final Map<GmwLayerId, LocalPmTilesSource> layers;
  final LocalPmTilesSource? basemap;
  final LocalPmTilesSource? vectorBasemap;

  bool get isEmpty =>
      extentByYear.isEmpty &&
      layers.isEmpty &&
      basemap == null &&
      vectorBasemap == null;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ResolvedOfflineSources &&
            mapEquals(other.extentByYear, extentByYear) &&
            mapEquals(other.layers, layers) &&
            other.basemap == basemap &&
            other.vectorBasemap == vectorBasemap);
  }

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(
      extentByYear.entries.map((e) => Object.hash(e.key, e.value)),
    ),
    Object.hashAllUnordered(
      layers.entries.map((e) => Object.hash(e.key, e.value)),
    ),
    basemap,
    vectorBasemap,
  );
}

/// Metadata for a deduplicated country offline pack (persisted in `manifest.json`).
@immutable
class OfflinePack {
  const OfflinePack({
    required this.id,
    required this.aoiId,
    required this.name,
    required this.updatedLabel,
    required this.downloadedYears,
    this.totalYears = 41,
    this.syncStatus = OfflinePackSyncStatus.synced,
    this.bbox,
    this.minZoom = 2,
    this.maxZoom = 10,
    this.extentYearFiles = const {},
    this.extentYearBytes = const {},
    this.extentYearSourceLayers = const {},
    this.layerFiles = const {},
    this.layerFileBytes = const {},
    this.layerSourceLayers = const {},
    this.layerUpdatedAt = const {},
    this.basemapFile,
    this.basemapBytes = 0,
    this.vectorBasemapFile,
    this.vectorBasemapBytes = 0,
    this.bytesOnDisk = 0,
  });

  static String packIdForCountry(String aoiId) =>
      'country_${aoiId.toUpperCase()}';

  static String formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      final kb = (bytes / 1024).ceil();
      return '$kb KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  final String id;
  final String aoiId;
  final String name;
  final String updatedLabel;
  final Set<int> downloadedYears;
  final int totalYears;
  final OfflinePackSyncStatus syncStatus;
  final GeoBbox? bbox;
  final int minZoom;
  final int maxZoom;

  /// Maps extent year -> relative file path inside `<offline_packs>/`.
  final Map<int, String> extentYearFiles;

  /// Maps extent year -> file size in bytes on disk.
  final Map<int, int> extentYearBytes;

  /// Maps extent year -> vector `source-layer` name inside the PMTiles archive.
  final Map<int, String> extentYearSourceLayers;

  /// Maps non-extent GMW layer ID -> relative file path inside `<offline_packs>/`.
  final Map<GmwLayerId, String> layerFiles;

  /// Maps non-extent GMW layer ID -> file size in bytes on disk.
  final Map<GmwLayerId, int> layerFileBytes;

  /// Maps non-extent GMW layer ID -> vector `source-layer` name.
  final Map<GmwLayerId, String> layerSourceLayers;

  /// Maps GMW layer ID -> STAC `updated` timestamp captured at download time.
  final Map<GmwLayerId, String> layerUpdatedAt;

  /// Relative path to cached satellite basemap archive (`country_<ISO>/basemap_satellite.pmtiles`).
  final String? basemapFile;
  final int basemapBytes;

  /// Relative path to cached Protomaps vector basemap (`country_<ISO>/basemap_vector.pmtiles`).
  final String? vectorBasemapFile;
  final int vectorBasemapBytes;
  final int bytesOnDisk;

  bool get hasOfflineBasemap => basemapFile != null && basemapFile!.isNotEmpty;
  bool get hasOfflineVectorBasemap =>
      vectorBasemapFile != null && vectorBasemapFile!.isNotEmpty;

  Set<GmwLayerId> get downloadedNonExtentLayers =>
      layerFiles.keys.where((id) => id != GmwLayerId.mangroveExtent).toSet();

  bool get hasLocalPmTiles =>
      extentYearFiles.isNotEmpty ||
      layerFiles.isNotEmpty ||
      hasOfflineBasemap ||
      hasOfflineVectorBasemap;

  int get totalExtentBytes =>
      extentYearBytes.values.fold<int>(0, (sum, b) => sum + b);

  String get formattedSizeLabel => formatBytes(bytesOnDisk);

  String get yearsRangeLabel {
    if (downloadedYears.isEmpty) return 'No extent years';
    final sorted = downloadedYears.toList()..sort();
    if (sorted.length <= 3) return sorted.join(', ');
    return '${sorted.first}–${sorted.last} (${sorted.length} yrs)';
  }

  String get collapsedSummaryLabel {
    final parts = <String>[];
    if (hasOfflineBasemap) {
      parts.add('Satellite Basemap');
    }
    if (hasOfflineVectorBasemap) {
      parts.add('Light/Dark Basemap');
    }
    if (downloadedYears.isNotEmpty) {
      parts.add('Extent ($yearsRangeLabel)');
    }
    const canonicalOrder = [
      GmwLayerId.deforestationAlerts,
      GmwLayerId.mangroveExtent2020,
      GmwLayerId.mangroveChange,
      GmwLayerId.mangroveAge2025,
      GmwLayerId.yearsSinceLoss,
      GmwLayerId.monthlyMosaics,
      GmwLayerId.tidalMarshes,
    ];
    final nonExtent = downloadedNonExtentLayers;
    for (final id in canonicalOrder) {
      if (!nonExtent.contains(id)) continue;
      parts.add(_shortLayerLabel(id));
    }
    if (parts.isEmpty) return 'No datasets cached';
    return parts.join(' · ');
  }

  static String _shortLayerLabel(GmwLayerId id) {
    return switch (id) {
      GmwLayerId.mangroveExtent => 'Extent',
      GmwLayerId.mangroveExtent2020 => '10m',
      GmwLayerId.mangroveChange => 'Net Change',
      GmwLayerId.mangroveAge2025 => 'Age',
      GmwLayerId.yearsSinceLoss => 'Loss Age',
      GmwLayerId.deforestationAlerts => 'Alerts',
      GmwLayerId.monthlyMosaics => 'Mosaics',
      GmwLayerId.tidalMarshes => 'Tidal Marshes',
    };
  }

  OfflinePack copyWith({
    String? id,
    String? aoiId,
    String? name,
    String? updatedLabel,
    Set<int>? downloadedYears,
    int? totalYears,
    OfflinePackSyncStatus? syncStatus,
    GeoBbox? bbox,
    int? minZoom,
    int? maxZoom,
    Map<int, String>? extentYearFiles,
    Map<int, int>? extentYearBytes,
    Map<int, String>? extentYearSourceLayers,
    Map<GmwLayerId, String>? layerFiles,
    Map<GmwLayerId, int>? layerFileBytes,
    Map<GmwLayerId, String>? layerSourceLayers,
    Map<GmwLayerId, String>? layerUpdatedAt,
    String? basemapFile,
    bool clearBasemap = false,
    int? basemapBytes,
    String? vectorBasemapFile,
    bool clearVectorBasemap = false,
    int? vectorBasemapBytes,
    int? bytesOnDisk,
  }) {
    return OfflinePack(
      id: id ?? this.id,
      aoiId: aoiId ?? this.aoiId,
      name: name ?? this.name,
      updatedLabel: updatedLabel ?? this.updatedLabel,
      downloadedYears: downloadedYears ?? this.downloadedYears,
      totalYears: totalYears ?? this.totalYears,
      syncStatus: syncStatus ?? this.syncStatus,
      bbox: bbox ?? this.bbox,
      minZoom: minZoom ?? this.minZoom,
      maxZoom: maxZoom ?? this.maxZoom,
      extentYearFiles: extentYearFiles ?? this.extentYearFiles,
      extentYearBytes: extentYearBytes ?? this.extentYearBytes,
      extentYearSourceLayers:
          extentYearSourceLayers ?? this.extentYearSourceLayers,
      layerFiles: layerFiles ?? this.layerFiles,
      layerFileBytes: layerFileBytes ?? this.layerFileBytes,
      layerSourceLayers: layerSourceLayers ?? this.layerSourceLayers,
      layerUpdatedAt: layerUpdatedAt ?? this.layerUpdatedAt,
      basemapFile: clearBasemap ? null : (basemapFile ?? this.basemapFile),
      basemapBytes: clearBasemap ? 0 : (basemapBytes ?? this.basemapBytes),
      vectorBasemapFile: clearVectorBasemap
          ? null
          : (vectorBasemapFile ?? this.vectorBasemapFile),
      vectorBasemapBytes: clearVectorBasemap
          ? 0
          : (vectorBasemapBytes ?? this.vectorBasemapBytes),
      bytesOnDisk: bytesOnDisk ?? this.bytesOnDisk,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'aoiId': aoiId,
    'name': name,
    'updatedLabel': updatedLabel,
    'downloadedYears': downloadedYears.toList()..sort(),
    'totalYears': totalYears,
    'syncStatus': syncStatus.name,
    'bbox': bbox?.toJson(),
    'minZoom': minZoom,
    'maxZoom': maxZoom,
    'extentYearFiles': {
      for (final e in extentYearFiles.entries) e.key.toString(): e.value,
    },
    'extentYearBytes': {
      for (final e in extentYearBytes.entries) e.key.toString(): e.value,
    },
    'extentYearSourceLayers': {
      for (final e in extentYearSourceLayers.entries) e.key.toString(): e.value,
    },
    'layerFiles': {for (final e in layerFiles.entries) e.key.name: e.value},
    'layerFileBytes': {
      for (final e in layerFileBytes.entries) e.key.name: e.value,
    },
    'layerSourceLayers': {
      for (final e in layerSourceLayers.entries) e.key.name: e.value,
    },
    'layerUpdatedAt': {
      for (final e in layerUpdatedAt.entries) e.key.name: e.value,
    },
    'basemapFile': basemapFile,
    'basemapBytes': basemapBytes,
    'vectorBasemapFile': vectorBasemapFile,
    'vectorBasemapBytes': vectorBasemapBytes,
    'bytesOnDisk': bytesOnDisk,
  };

  factory OfflinePack.fromJson(Map<String, Object?> json) {
    final rawYears = json['downloadedYears'] as List<Object?>? ?? const [];
    final rawYearFiles =
        json['extentYearFiles'] as Map<String, Object?>? ?? const {};
    final rawYearBytes =
        json['extentYearBytes'] as Map<String, Object?>? ?? const {};
    final rawYearLayers =
        json['extentYearSourceLayers'] as Map<String, Object?>? ?? const {};
    final rawFiles = json['layerFiles'] as Map<String, Object?>? ?? const {};
    final rawFileBytes =
        json['layerFileBytes'] as Map<String, Object?>? ?? const {};
    final rawSourceLayers =
        json['layerSourceLayers'] as Map<String, Object?>? ?? const {};
    final rawUpdated =
        json['layerUpdatedAt'] as Map<String, Object?>? ?? const {};
    final rawBbox = json['bbox'] as Map<String, Object?>?;

    GmwLayerId? parseLayerId(String key) {
      for (final value in GmwLayerId.values) {
        if (value.name == key) return value;
      }
      return null;
    }

    return OfflinePack(
      id: json['id'] as String? ?? '',
      aoiId: json['aoiId'] as String? ?? '',
      name: json['name'] as String? ?? '',
      updatedLabel: json['updatedLabel'] as String? ?? '',
      downloadedYears: {for (final y in rawYears) (y! as num).toInt()},
      totalYears: (json['totalYears'] as num?)?.toInt() ?? 41,
      syncStatus: OfflinePackSyncStatus.values.byName(
        json['syncStatus'] as String? ?? 'synced',
      ),
      bbox: rawBbox != null ? GeoBbox.fromJson(rawBbox) : null,
      minZoom: (json['minZoom'] as num?)?.toInt() ?? 2,
      maxZoom: (json['maxZoom'] as num?)?.toInt() ?? 10,
      extentYearFiles: {
        for (final entry in rawYearFiles.entries)
          if (int.tryParse(entry.key) != null && entry.value is String)
            int.parse(entry.key): entry.value! as String,
      },
      extentYearBytes: {
        for (final entry in rawYearBytes.entries)
          if (int.tryParse(entry.key) != null && entry.value is num)
            int.parse(entry.key): (entry.value! as num).toInt(),
      },
      extentYearSourceLayers: {
        for (final entry in rawYearLayers.entries)
          if (int.tryParse(entry.key) != null && entry.value is String)
            int.parse(entry.key): entry.value! as String,
      },
      layerFiles: {
        for (final entry in rawFiles.entries)
          if (parseLayerId(entry.key) != null && entry.value is String)
            parseLayerId(entry.key)!: entry.value! as String,
      },
      layerFileBytes: {
        for (final entry in rawFileBytes.entries)
          if (parseLayerId(entry.key) != null && entry.value is num)
            parseLayerId(entry.key)!: (entry.value! as num).toInt(),
      },
      layerSourceLayers: {
        for (final entry in rawSourceLayers.entries)
          if (parseLayerId(entry.key) != null && entry.value is String)
            parseLayerId(entry.key)!: entry.value! as String,
      },
      layerUpdatedAt: {
        for (final entry in rawUpdated.entries)
          if (parseLayerId(entry.key) != null && entry.value is String)
            parseLayerId(entry.key)!: entry.value! as String,
      },
      basemapFile: json['basemapFile'] as String?,
      basemapBytes: (json['basemapBytes'] as num?)?.toInt() ?? 0,
      vectorBasemapFile: json['vectorBasemapFile'] as String?,
      vectorBasemapBytes: (json['vectorBasemapBytes'] as num?)?.toInt() ?? 0,
      bytesOnDisk: (json['bytesOnDisk'] as num?)?.toInt() ?? 0,
    );
  }
}
