import 'package:flutter/foundation.dart';
import 'package:gmw_mobile/core/constants/gmw_aois.dart';
import 'package:gmw_mobile/core/models/geo_bbox.dart';
import 'package:gmw_mobile/features/map/services/map_session_storage.dart';

/// Basemap visual mode selectable in the Layers bottom sheet.
enum BasemapMode { satellite, light, dark }

/// Core Global Mangrove Watch geospatial overlay layers (synced with Stitch).
enum GmwLayerId {
  mangroveExtent,
  mangroveExtent2020,
  mangroveChange,
  deforestationAlerts,
  monthlyMosaics,
  tidalMarshes,
  sentinel2Cloudless,
}

/// Active tab inside the draggable bottom sheet.
enum MapSheetTab { layers, offlineRegions, overview }

/// Configuration for an individual toggleable map overlay layer.
@immutable
class MapLayerConfig {
  const MapLayerConfig({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.enabled,
    required this.opacity,
    this.primaryPeriodTitle,
    this.primaryPeriodValue,
    this.availablePrimaryPeriods = const [],
    this.secondaryPeriodTitle,
    this.secondaryPeriodValue,
    this.availableSecondaryPeriods = const [],
  });

  final GmwLayerId id;
  final String title;
  final String subtitle;
  final bool enabled;

  /// Normalized opacity from `0.0` to `1.0`.
  final double opacity;

  final String? primaryPeriodTitle;
  final String? primaryPeriodValue;
  final List<String> availablePrimaryPeriods;

  final String? secondaryPeriodTitle;
  final String? secondaryPeriodValue;
  final List<String> availableSecondaryPeriods;

  int get opacityPercent => (opacity * 100).round();

  bool get hasPeriodSelectors => primaryPeriodTitle != null;

  MapLayerConfig copyWith({
    String? subtitle,
    bool? enabled,
    double? opacity,
    String? primaryPeriodValue,
    String? secondaryPeriodValue,
    List<String>? availablePrimaryPeriods,
    List<String>? availableSecondaryPeriods,
  }) {
    return MapLayerConfig(
      id: id,
      title: title,
      subtitle: subtitle ?? this.subtitle,
      enabled: enabled ?? this.enabled,
      opacity: opacity ?? this.opacity,
      primaryPeriodTitle: primaryPeriodTitle,
      primaryPeriodValue: primaryPeriodValue ?? this.primaryPeriodValue,
      availablePrimaryPeriods:
          availablePrimaryPeriods ?? this.availablePrimaryPeriods,
      secondaryPeriodTitle: secondaryPeriodTitle,
      secondaryPeriodValue: secondaryPeriodValue ?? this.secondaryPeriodValue,
      availableSecondaryPeriods:
          availableSecondaryPeriods ?? this.availableSecondaryPeriods,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is MapLayerConfig &&
            other.id == id &&
            other.title == title &&
            other.subtitle == subtitle &&
            other.enabled == enabled &&
            other.opacity == opacity &&
            other.primaryPeriodTitle == primaryPeriodTitle &&
            other.primaryPeriodValue == primaryPeriodValue &&
            other.secondaryPeriodTitle == secondaryPeriodTitle &&
            other.secondaryPeriodValue == secondaryPeriodValue &&
            listEquals(
              other.availablePrimaryPeriods,
              availablePrimaryPeriods,
            ) &&
            listEquals(
              other.availableSecondaryPeriods,
              availableSecondaryPeriods,
            ));
  }

  @override
  int get hashCode => Object.hash(
    id,
    title,
    subtitle,
    enabled,
    opacity,
    primaryPeriodTitle,
    primaryPeriodValue,
    secondaryPeriodTitle,
    secondaryPeriodValue,
    Object.hashAll(availablePrimaryPeriods),
    Object.hashAll(availableSecondaryPeriods),
  );
}

/// Immutable root state for the Phase 1 Map screen.
@immutable
class MapState {
  const MapState({
    required this.activeAoi,
    required this.basemap,
    required this.layers,
    required this.layerOrder,
    required this.activeSheetTab,
    this.userLon,
    this.userLat,
    this.isLocating = false,
    this.locationMessage,
    this.cameraRequestId = 0,
    this.cameraTargetLon,
    this.cameraTargetLat,
    this.cameraTargetZoom,
    this.cameraTargetBounds,
    this.northResetRequestId = 0,
    this.savedCamera,
  });

  final AreaOfInterest activeAoi;
  final BasemapMode basemap;
  final Map<GmwLayerId, MapLayerConfig> layers;

  /// Top-to-bottom UI display order (reversed when drawn bottom-to-top in MapLibre).
  final List<GmwLayerId> layerOrder;
  final MapSheetTab activeSheetTab;
  final double? userLon;
  final double? userLat;
  final bool isLocating;
  final String? locationMessage;

  /// Monotonically incremented whenever the camera should animate to a target.
  final int cameraRequestId;
  final double? cameraTargetLon;
  final double? cameraTargetLat;
  final double? cameraTargetZoom;
  final GeoBbox? cameraTargetBounds;

  /// Monotonically incremented whenever the user taps the North Arrow to reset
  /// camera bearing and pitch back to North-up while keeping center & zoom.
  final int northResetRequestId;

  /// Latest map camera viewport and visible bounding box for session persistence.
  final SavedMapCamera? savedCamera;

  MapLayerConfig layer(GmwLayerId id) => layers[id]!;

  PersistedAppSession toPersistedSession({
    Set<String> expandedOfflinePackIds = const {},
  }) {
    return PersistedAppSession(
      activeAoi: activeAoi,
      basemap: basemap,
      activeSheetTab: activeSheetTab,
      layerOrder: List<GmwLayerId>.from(layerOrder),
      layers: {
        for (final entry in layers.entries)
          entry.key: PersistedLayerState(
            enabled: entry.value.enabled,
            opacity: entry.value.opacity,
            primaryPeriodValue: entry.value.primaryPeriodValue,
            secondaryPeriodValue: entry.value.secondaryPeriodValue,
          ),
      },
      camera: savedCamera,
      expandedOfflinePackIds: Set<String>.from(expandedOfflinePackIds),
    );
  }

  MapState copyWith({
    AreaOfInterest? activeAoi,
    BasemapMode? basemap,
    Map<GmwLayerId, MapLayerConfig>? layers,
    List<GmwLayerId>? layerOrder,
    MapSheetTab? activeSheetTab,
    double? userLon,
    double? userLat,
    bool? isLocating,
    String? locationMessage,
    bool clearLocationMessage = false,
    int? cameraRequestId,
    double? cameraTargetLon,
    double? cameraTargetLat,
    double? cameraTargetZoom,
    GeoBbox? cameraTargetBounds,
    bool clearCameraTargetBounds = false,
    int? northResetRequestId,
    SavedMapCamera? savedCamera,
  }) {
    return MapState(
      activeAoi: activeAoi ?? this.activeAoi,
      basemap: basemap ?? this.basemap,
      layers: layers ?? this.layers,
      layerOrder: layerOrder ?? this.layerOrder,
      activeSheetTab: activeSheetTab ?? this.activeSheetTab,
      userLon: userLon ?? this.userLon,
      userLat: userLat ?? this.userLat,
      isLocating: isLocating ?? this.isLocating,
      locationMessage: clearLocationMessage
          ? null
          : (locationMessage ?? this.locationMessage),
      cameraRequestId: cameraRequestId ?? this.cameraRequestId,
      cameraTargetLon: cameraTargetLon ?? this.cameraTargetLon,
      cameraTargetLat: cameraTargetLat ?? this.cameraTargetLat,
      cameraTargetZoom: cameraTargetZoom ?? this.cameraTargetZoom,
      cameraTargetBounds: clearCameraTargetBounds
          ? null
          : (cameraTargetBounds ?? this.cameraTargetBounds),
      northResetRequestId: northResetRequestId ?? this.northResetRequestId,
      savedCamera: savedCamera ?? this.savedCamera,
    );
  }
}
