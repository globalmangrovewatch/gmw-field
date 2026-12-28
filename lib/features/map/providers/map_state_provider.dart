import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gmw_mobile/core/config/basemap_config.dart';
import 'package:gmw_mobile/core/constants/gmw_aois.dart';
import 'package:gmw_mobile/core/models/geo_bbox.dart';
import 'package:gmw_mobile/features/map/models/map_layer_state.dart';
import 'package:gmw_mobile/features/map/services/map_session_storage.dart';
import 'package:gmw_mobile/features/map/utils/month_period.dart';
import 'package:gmw_mobile/features/mosaics/models/planet_tfo_mosaic.dart';

/// Optional local session storage injected in `main.dart` (null in pure widget tests).
final mapSessionStorageProvider = Provider<MapSessionStorage?>((ref) => null);

/// Previously persisted session loaded before `runApp()` in `main.dart`.
final initialAppSessionProvider = Provider<PersistedAppSession?>((ref) => null);

/// High-frequency live map bearing in degrees (clockwise from North) so the
/// North Arrow rotates smoothly without rebuilding all of [mapStateProvider].
class MapBearingNotifier extends Notifier<double> {
  @override
  double build() => ref.read(initialAppSessionProvider)?.camera?.bearing ?? 0.0;

  void update(double bearing) {
    if ((state - bearing).abs() < 0.05) return;
    state = bearing;
  }
}

final mapBearingProvider = NotifierProvider<MapBearingNotifier, double>(
  MapBearingNotifier.new,
);

/// Formats the harmonized GMW Alerts subtitle (`GMW Alerts 2019 - Mmm-YYYY (20m)`).
String formatAlertsSubtitle(MonthYear maxMonth) {
  final lastMonth = maxMonth.format().replaceFirst(' ', '-');
  return 'GMW Alerts 2019 - $lastMonth (20m)';
}

/// Formats a geographic coordinate pair as signed 4-decimal `lat, long`
/// decimal degrees (e.g. `22.1500, 89.2500` or `-3.4512, 114.6789`).
String formatCoordinatesLabel({required double lat, required double lon}) {
  final safeLat = lat.abs() < 0.00005 ? 0.0 : lat;
  final safeLon = lon.abs() < 0.00005 ? 0.0 : lon;
  return '${safeLat.toStringAsFixed(4)}, ${safeLon.toStringAsFixed(4)}';
}

/// High-frequency live map center coordinates so the on-screen coordinate pill
/// reflects the current center of the map screen as the user pans without
/// rebuilding all of [mapStateProvider].
class MapCenterNotifier extends Notifier<({double lon, double lat})?> {
  @override
  ({double lon, double lat})? build() {
    final cam = ref.read(initialAppSessionProvider)?.camera;
    if (cam == null) return null;
    return (lon: cam.lon, lat: cam.lat);
  }

  void update({required double lon, required double lat}) {
    final current = state;
    if (current != null &&
        (current.lon - lon).abs() < 0.00005 &&
        (current.lat - lat).abs() < 0.00005) {
      return;
    }
    state = (lon: lon, lat: lat);
  }
}

final mapCenterProvider =
    NotifierProvider<MapCenterNotifier, ({double lon, double lat})?>(
      MapCenterNotifier.new,
    );

/// High-frequency live map zoom level for computing the PDF report's
/// approximate scale bar without rebuilding all of [mapStateProvider].
class MapZoomNotifier extends Notifier<double?> {
  @override
  double? build() => ref.read(initialAppSessionProvider)?.camera?.zoom;

  void update(double zoom) {
    final current = state;
    if (current != null && (current - zoom).abs() < 0.05) return;
    state = zoom;
  }
}

final mapZoomProvider = NotifierProvider<MapZoomNotifier, double?>(
  MapZoomNotifier.new,
);

class MapStateNotifier extends Notifier<MapState> {
  static const BasemapConfig _basemapConfig = BasemapConfig.fromEnvironment();
  static const MonthYear defaultAlertMinMonth = MonthYear(2020, 1);
  static const MonthYear defaultAlertMaxMonth = MonthYear(2026, 10);

  bool _restoredAlertDates = false;
  bool _restoredMosaicPeriod = false;

  @override
  MapState build() {
    final defaultAlertMonths = MonthYear.buildRange(
      defaultAlertMinMonth,
      defaultAlertMaxMonth,
      descending: true,
    );
    final defaultBasemap = kIsWeb && !_basemapConfig.hasMapboxToken
        ? BasemapMode.light
        : BasemapMode.satellite;
    final defaultState = MapState(
      activeAoi: gmwDefaultBangladeshAoi,
      basemap: defaultBasemap,
      activeSheetTab: MapSheetTab.layers,
      layerOrder: const [
        GmwLayerId.deforestationAlerts,
        GmwLayerId.mangroveExtent,
        GmwLayerId.mangroveExtent2020,
        GmwLayerId.mangroveChange,
        GmwLayerId.monthlyMosaics,
        GmwLayerId.tidalMarshes,
        GmwLayerId.sentinel2Cloudless,
      ],
      layers: {
        GmwLayerId.mangroveExtent: const MapLayerConfig(
          id: GmwLayerId.mangroveExtent,
          title: 'Mangrove Extent',
          subtitle: 'GMW v4.1.12 1985 - 2025 (30m)',
          enabled: true,
          opacity: 1.0,
          primaryPeriodTitle: 'Year',
          primaryPeriodValue: '2025 (Latest)',
          availablePrimaryPeriods: [
            '2025 (Latest)',
            '2024',
            '2023',
            '2022',
            '2021',
            '2020',
            '2019',
            '2018',
            '2017',
            '2016',
            '2015',
            '2014',
            '2013',
            '2012',
            '2011',
            '2010',
            '2009',
            '2008',
            '2007',
            '2006',
            '2005',
            '2004',
            '2003',
            '2002',
            '2001',
            '2000',
            '1999',
            '1998',
            '1997',
            '1996',
            '1995',
            '1994',
            '1993',
            '1992',
            '1991',
            '1990',
            '1989',
            '1988',
            '1987',
            '1986',
            '1985',
          ],
        ),
        GmwLayerId.mangroveExtent2020: const MapLayerConfig(
          id: GmwLayerId.mangroveExtent2020,
          title: 'Mangrove Extent 2020',
          subtitle: 'GMW v4.0.23 2020 (10m)',
          enabled: false,
          opacity: 1.0,
        ),
        GmwLayerId.mangroveChange: const MapLayerConfig(
          id: GmwLayerId.mangroveChange,
          title: 'Mangrove Net Change',
          subtitle: 'GMW v4.1.12 1985 - 2025 (30m)',
          enabled: false,
          opacity: 1.0,
          primaryPeriodTitle: 'Start Year',
          primaryPeriodValue: '1985',
          availablePrimaryPeriods: [
            '1985',
            '1986',
            '1987',
            '1988',
            '1989',
            '1990',
            '1991',
            '1992',
            '1993',
            '1994',
            '1995',
            '1996',
            '1997',
            '1998',
            '1999',
            '2000',
            '2001',
            '2002',
            '2003',
            '2004',
            '2005',
            '2006',
            '2007',
            '2008',
            '2009',
            '2010',
            '2011',
            '2012',
            '2013',
            '2014',
            '2015',
            '2016',
            '2017',
            '2018',
            '2019',
            '2020',
            '2021',
            '2022',
            '2023',
            '2024',
          ],
          secondaryPeriodTitle: 'End Year',
          secondaryPeriodValue: '2025',
          availableSecondaryPeriods: [
            '2025',
            '2024',
            '2023',
            '2022',
            '2021',
            '2020',
            '2019',
            '2018',
            '2017',
            '2016',
            '2015',
            '2014',
            '2013',
            '2012',
            '2011',
            '2010',
            '2009',
            '2008',
            '2007',
            '2006',
            '2005',
            '2004',
            '2003',
            '2002',
            '2001',
            '2000',
            '1999',
            '1998',
            '1997',
            '1996',
            '1995',
            '1994',
            '1993',
            '1992',
            '1991',
            '1990',
            '1989',
            '1988',
            '1987',
            '1986',
          ],
        ),
        GmwLayerId.deforestationAlerts: MapLayerConfig(
          id: GmwLayerId.deforestationAlerts,
          title: 'Mangrove Disturbance Alerts',
          subtitle: formatAlertsSubtitle(defaultAlertMaxMonth),
          enabled: true,
          opacity: 1.0,
          primaryPeriodTitle: 'Start Date',
          primaryPeriodValue: defaultAlertMinMonth.format(),
          availablePrimaryPeriods: defaultAlertMonths,
          secondaryPeriodTitle: 'End Date',
          secondaryPeriodValue: defaultAlertMaxMonth.format(),
          availableSecondaryPeriods: defaultAlertMonths,
        ),
        GmwLayerId.monthlyMosaics: const MapLayerConfig(
          id: GmwLayerId.monthlyMosaics,
          title: 'Monthly Satellite Mosaics',
          subtitle: 'Planet Tropical Forest Observatory',
          enabled: false,
          opacity: 1.0,
          primaryPeriodTitle: 'Mosaic Month',
          primaryPeriodValue: 'Nov 2026',
          availablePrimaryPeriods: ['Nov 2026'],
        ),
        GmwLayerId.tidalMarshes: const MapLayerConfig(
          id: GmwLayerId.tidalMarshes,
          title: 'Tidal Marshes',
          subtitle: 'Global Tidal Marshes 2020 (10m)',
          enabled: false,
          opacity: 1.0,
        ),
        GmwLayerId.sentinel2Cloudless: const MapLayerConfig(
          id: GmwLayerId.sentinel2Cloudless,
          title: 'Sentinel-2 Cloudless',
          subtitle: 'EOX Sentinel-2 Cloudless (10m) · 2018–2025',
          enabled: false,
          opacity: 1.0,
          primaryPeriodTitle: 'Mosaic Year',
          primaryPeriodValue: '${BasemapConfig.eoxLatestYear}',
          availablePrimaryPeriods: BasemapConfig.eoxAvailableYears,
        ),
      },
    );

    final restored = ref.read(initialAppSessionProvider);
    if (restored == null) return defaultState;
    return _applyRestoredSession(defaultState, restored);
  }

  MapState _applyRestoredSession(
    MapState defaults,
    PersistedAppSession restored,
  ) {
    final mergedOrder = <GmwLayerId>[
      for (final id in restored.layerOrder)
        if (defaults.layers.containsKey(id)) id,
      for (final id in defaults.layerOrder)
        if (!restored.layerOrder.contains(id)) id,
    ];

    final mergedLayers = Map<GmwLayerId, MapLayerConfig>.from(defaults.layers);
    for (final entry in restored.layers.entries) {
      final base = mergedLayers[entry.key];
      if (base == null) continue;
      final saved = entry.value;

      if (entry.key == GmwLayerId.deforestationAlerts) {
        final savedStart = MonthYear.tryParseLabel(saved.primaryPeriodValue);
        final savedEnd = MonthYear.tryParseLabel(saved.secondaryPeriodValue);
        var minBound = defaultAlertMinMonth;
        var maxBound = defaultAlertMaxMonth;
        if (savedStart != null && savedStart.compareTo(minBound) < 0) {
          minBound = savedStart;
        }
        if (savedEnd != null && savedEnd.compareTo(maxBound) > 0) {
          maxBound = savedEnd;
        }
        final expandedMonths = MonthYear.buildRange(
          minBound,
          maxBound,
          descending: true,
        );
        final resolvedStart = savedStart ?? defaultAlertMinMonth;
        var resolvedEnd = savedEnd ?? defaultAlertMaxMonth;
        if (resolvedEnd.compareTo(resolvedStart) < 0) {
          resolvedEnd = resolvedStart;
        }
        _restoredAlertDates = true;
        mergedLayers[entry.key] = base.copyWith(
          subtitle: formatAlertsSubtitle(maxBound),
          enabled: saved.enabled,
          opacity: saved.opacity.clamp(0.0, 1.0),
          primaryPeriodValue: resolvedStart.format(),
          secondaryPeriodValue: resolvedEnd.format(),
          availablePrimaryPeriods: expandedMonths,
          availableSecondaryPeriods: expandedMonths,
        );
      } else if (entry.key == GmwLayerId.monthlyMosaics) {
        final savedMonth = saved.primaryPeriodValue?.trim();
        final hasSavedMonth = savedMonth != null && savedMonth.isNotEmpty;
        if (hasSavedMonth) {
          _restoredMosaicPeriod = true;
        }
        final periods = hasSavedMonth
            ? {savedMonth, ...base.availablePrimaryPeriods}.toList()
            : base.availablePrimaryPeriods;
        mergedLayers[entry.key] = base.copyWith(
          enabled: saved.enabled,
          opacity: saved.opacity.clamp(0.0, 1.0),
          primaryPeriodValue: hasSavedMonth
              ? savedMonth
              : base.primaryPeriodValue,
          availablePrimaryPeriods: periods,
        );
      } else {
        final validPrimary =
            saved.primaryPeriodValue != null &&
                (base.availablePrimaryPeriods.isEmpty ||
                    base.availablePrimaryPeriods.contains(
                      saved.primaryPeriodValue,
                    ))
            ? saved.primaryPeriodValue
            : base.primaryPeriodValue;
        final validSecondary =
            saved.secondaryPeriodValue != null &&
                (base.availableSecondaryPeriods.isEmpty ||
                    base.availableSecondaryPeriods.contains(
                      saved.secondaryPeriodValue,
                    ))
            ? saved.secondaryPeriodValue
            : base.secondaryPeriodValue;
        mergedLayers[entry.key] = base.copyWith(
          enabled: saved.enabled,
          opacity: saved.opacity.clamp(0.0, 1.0),
          primaryPeriodValue: validPrimary,
          secondaryPeriodValue: validSecondary,
        );
      }
    }

    if (kIsWeb && !_basemapConfig.hasPlanetTfoApiKey) {
      final mosaics = mergedLayers[GmwLayerId.monthlyMosaics];
      if (mosaics != null && mosaics.enabled) {
        mergedLayers[GmwLayerId.monthlyMosaics] = mosaics.copyWith(
          enabled: false,
        );
      }
    }

    final resolvedBasemap =
        kIsWeb &&
            !_basemapConfig.hasMapboxToken &&
            restored.basemap == BasemapMode.satellite
        ? BasemapMode.light
        : restored.basemap;
    final resolvedTab =
        kIsWeb && restored.activeSheetTab == MapSheetTab.offlineRegions
        ? MapSheetTab.layers
        : restored.activeSheetTab;

    return defaults.copyWith(
      activeAoi: restored.activeAoi,
      basemap: resolvedBasemap,
      activeSheetTab: resolvedTab,
      layerOrder: mergedOrder,
      layers: mergedLayers,
      savedCamera: restored.camera,
    );
  }

  void toggleLayer(GmwLayerId id) {
    final current = state.layer(id);
    final updated = Map<GmwLayerId, MapLayerConfig>.from(state.layers)
      ..[id] = current.copyWith(enabled: !current.enabled);
    state = state.copyWith(layers: updated);
  }

  void setLayerOpacity(GmwLayerId id, double opacity) {
    final clamped = opacity.clamp(0.0, 1.0);
    final current = state.layer(id);
    final updated = Map<GmwLayerId, MapLayerConfig>.from(state.layers)
      ..[id] = current.copyWith(opacity: clamped);
    state = state.copyWith(layers: updated);
  }

  /// Updates Deforestation Alerts available start/end months dynamically from
  /// the live Portolan STAC `extent.temporal.interval` metadata.
  void syncAlertTemporalBounds({
    required MonthYear minMonth,
    required MonthYear maxMonth,
  }) {
    if (minMonth.compareTo(maxMonth) > 0) return;

    final current = state.layer(GmwLayerId.deforestationAlerts);
    final nextMonths = MonthYear.buildRange(
      minMonth,
      maxMonth,
      descending: true,
    );

    final prevMonths = current.availablePrimaryPeriods;
    final prevMin = prevMonths.isNotEmpty
        ? MonthYear.tryParseLabel(prevMonths.last)
        : null;
    final prevMax = prevMonths.isNotEmpty
        ? MonthYear.tryParseLabel(prevMonths.first)
        : null;

    var nextStart =
        MonthYear.tryParseLabel(current.primaryPeriodValue) ?? minMonth;
    var nextEnd =
        MonthYear.tryParseLabel(current.secondaryPeriodValue) ?? maxMonth;

    // If still on the previous full-range boundary (and not a user-restored
    // custom selection), track the new dataset bounds.
    if (!_restoredAlertDates) {
      if (prevMin != null && nextStart == prevMin) {
        nextStart = minMonth;
      }
      if (prevMax != null && nextEnd == prevMax) {
        nextEnd = maxMonth;
      }
    }
    _restoredAlertDates = false;

    // Clamp both into [minMonth, maxMonth] and guarantee start <= end.
    if (nextStart.compareTo(minMonth) < 0) nextStart = minMonth;
    if (nextStart.compareTo(maxMonth) > 0) nextStart = maxMonth;
    if (nextEnd.compareTo(minMonth) < 0) nextEnd = minMonth;
    if (nextEnd.compareTo(maxMonth) > 0) nextEnd = maxMonth;
    if (nextEnd.compareTo(nextStart) < 0) nextEnd = nextStart;

    final updated = Map<GmwLayerId, MapLayerConfig>.from(state.layers)
      ..[GmwLayerId.deforestationAlerts] = current.copyWith(
        subtitle: formatAlertsSubtitle(maxMonth),
        primaryPeriodValue: nextStart.format(),
        secondaryPeriodValue: nextEnd.format(),
        availablePrimaryPeriods: nextMonths,
        availableSecondaryPeriods: nextMonths,
      );
    state = state.copyWith(layers: updated);
  }

  /// Dynamically updates the Monthly Satellite Mosaics selector from the live
  /// Planet Tropical Forest Observatory (TFO) API list (newest month first).
  void syncAvailableMosaics(List<PlanetTfoMosaic> mosaics) {
    if (mosaics.isEmpty) return;

    final labels = [for (final m in mosaics) m.label];
    final current = state.layer(GmwLayerId.monthlyMosaics);
    final selected = current.primaryPeriodValue;
    final keepSelected =
        (_restoredMosaicPeriod || current.availablePrimaryPeriods.length > 1) &&
        selected != null &&
        labels.contains(selected);
    _restoredMosaicPeriod = false;

    final nextSelected = keepSelected ? selected : labels.first;
    if (current.primaryPeriodValue == nextSelected &&
        current.availablePrimaryPeriods.length == labels.length &&
        current.availablePrimaryPeriods.first == labels.first) {
      return;
    }

    final updated = Map<GmwLayerId, MapLayerConfig>.from(state.layers)
      ..[GmwLayerId.monthlyMosaics] = current.copyWith(
        primaryPeriodValue: nextSelected,
        availablePrimaryPeriods: labels,
      );
    state = state.copyWith(layers: updated);
  }

  void setLayerPrimaryPeriod(GmwLayerId id, String period) {
    final current = state.layer(id);
    var nextSecondary = current.secondaryPeriodValue;

    if (id == GmwLayerId.deforestationAlerts) {
      final newStart = MonthYear.tryParseLabel(period);
      final currentEnd = MonthYear.tryParseLabel(nextSecondary);
      if (newStart != null &&
          currentEnd != null &&
          newStart.compareTo(currentEnd) > 0) {
        nextSecondary = newStart.format();
      }
    } else if (id == GmwLayerId.mangroveChange) {
      final newStart = int.tryParse(period);
      final currentEnd = int.tryParse(nextSecondary ?? '');
      if (newStart != null && currentEnd != null && newStart >= currentEnd) {
        nextSecondary = '${(newStart + 1).clamp(1986, 2025)}';
      }
    }

    final updated = Map<GmwLayerId, MapLayerConfig>.from(state.layers)
      ..[id] = current.copyWith(
        primaryPeriodValue: period,
        secondaryPeriodValue: nextSecondary,
      );
    state = state.copyWith(layers: updated);
  }

  void setLayerSecondaryPeriod(GmwLayerId id, String period) {
    final current = state.layer(id);
    var validatedSecondary = period;

    if (id == GmwLayerId.deforestationAlerts) {
      final currentStart = MonthYear.tryParseLabel(current.primaryPeriodValue);
      final newEnd = MonthYear.tryParseLabel(period);
      if (currentStart != null &&
          newEnd != null &&
          newEnd.compareTo(currentStart) < 0) {
        validatedSecondary = currentStart.format();
      }
    } else if (id == GmwLayerId.mangroveChange) {
      final currentStart = int.tryParse(current.primaryPeriodValue ?? '');
      final newEnd = int.tryParse(period);
      if (currentStart != null && newEnd != null && newEnd <= currentStart) {
        return;
      }
    }

    final updated = Map<GmwLayerId, MapLayerConfig>.from(state.layers)
      ..[id] = current.copyWith(secondaryPeriodValue: validatedSecondary);
    state = state.copyWith(layers: updated);
  }

  void reorderLayer(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= state.layerOrder.length) return;
    if (newIndex < 0 || newIndex >= state.layerOrder.length) return;
    if (oldIndex == newIndex) return;

    final nextOrder = List<GmwLayerId>.from(state.layerOrder);
    final item = nextOrder.removeAt(oldIndex);
    nextOrder.insert(newIndex, item);
    state = state.copyWith(layerOrder: nextOrder);
  }

  void moveLayerUp(GmwLayerId id) {
    final index = state.layerOrder.indexOf(id);
    if (index <= 0) return;
    final nextOrder = List<GmwLayerId>.from(state.layerOrder);
    final item = nextOrder.removeAt(index);
    nextOrder.insert(index - 1, item);
    state = state.copyWith(layerOrder: nextOrder);
  }

  void moveLayerDown(GmwLayerId id) {
    final index = state.layerOrder.indexOf(id);
    if (index < 0 || index >= state.layerOrder.length - 1) return;
    final nextOrder = List<GmwLayerId>.from(state.layerOrder);
    final item = nextOrder.removeAt(index);
    nextOrder.insert(index + 1, item);
    state = state.copyWith(layerOrder: nextOrder);
  }

  void setBasemap(BasemapMode mode) {
    if (state.basemap == mode) return;
    state = state.copyWith(basemap: mode);
  }

  void selectAoi(AreaOfInterest aoi) {
    final navBbox = aoi.navigationBbox;
    final navCenter = aoi.navigationCenter;
    final targetBounds = GeoBbox(
      west: navBbox.west,
      south: navBbox.south,
      east: navBbox.east,
      north: navBbox.north,
    );
    ref
        .read(mapCenterProvider.notifier)
        .update(lon: navCenter.lon, lat: navCenter.lat);
    state = state.copyWith(
      activeAoi: aoi,
      cameraRequestId: state.cameraRequestId + 1,
      cameraTargetBounds: targetBounds,
      cameraTargetLon: navCenter.lon,
      cameraTargetLat: navCenter.lat,
      cameraTargetZoom: aoi.defaultZoom,
      savedCamera: SavedMapCamera(
        lon: navCenter.lon,
        lat: navCenter.lat,
        zoom: aoi.defaultZoom,
        visibleBbox: targetBounds,
      ),
    );
  }

  /// Updates the active AOI's metadata (e.g. after renaming a custom area)
  /// without triggering a camera move.
  void replaceActiveAoiMetadata(AreaOfInterest aoi) {
    if (state.activeAoi.id != aoi.id) return;
    state = state.copyWith(activeAoi: aoi);
  }

  void updateCamera(SavedMapCamera camera) {
    if (state.savedCamera == camera) return;
    state = state.copyWith(savedCamera: camera);
  }

  /// Requests a smooth animation back to North-up (`bearing: 0, pitch: 0`)
  /// while keeping the user's current map center and zoom.
  void resetNorth() {
    final currentCam = state.savedCamera;
    state = state.copyWith(
      northResetRequestId: state.northResetRequestId + 1,
      savedCamera: currentCam != null
          ? SavedMapCamera(
              lon: currentCam.lon,
              lat: currentCam.lat,
              zoom: currentCam.zoom,
              bearing: 0.0,
              pitch: 0.0,
              visibleBbox: currentCam.visibleBbox,
            )
          : null,
    );
  }

  void setActiveSheetTab(MapSheetTab tab) {
    if (state.activeSheetTab == tab) return;
    state = state.copyWith(activeSheetTab: tab);
  }

  void setLocating(bool locating) {
    state = state.copyWith(isLocating: locating, clearLocationMessage: true);
  }

  void setUserLocation({
    required double lon,
    required double lat,
    double zoom = 12.0,
  }) {
    ref.read(mapCenterProvider.notifier).update(lon: lon, lat: lat);
    state = state.copyWith(
      userLon: lon,
      userLat: lat,
      isLocating: false,
      clearLocationMessage: true,
      cameraRequestId: state.cameraRequestId + 1,
      clearCameraTargetBounds: true,
      cameraTargetLon: lon,
      cameraTargetLat: lat,
      cameraTargetZoom: zoom,
    );
  }

  void setLocationError(String message) {
    state = state.copyWith(isLocating: false, locationMessage: message);
  }
}

final mapStateProvider = NotifierProvider<MapStateNotifier, MapState>(
  MapStateNotifier.new,
);
