import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gmw_mobile/core/connectivity/connectivity_service.dart';
import 'package:gmw_mobile/features/custom_area/providers/custom_area_provider.dart';
import 'package:gmw_mobile/features/map/models/map_layer_state.dart';
import 'package:gmw_mobile/features/map/providers/change_animation_provider.dart';
import 'package:gmw_mobile/features/map/providers/map_state_provider.dart';
import 'package:gmw_mobile/features/map/services/change_animation_exporter.dart';
import 'package:gmw_mobile/features/map/services/map_session_storage.dart';
import 'package:gmw_mobile/features/map/services/map_snapshot_bridge.dart';
import 'package:gmw_mobile/features/map/services/map_style_builder.dart';
import 'package:gmw_mobile/features/map/utils/month_period.dart';
import 'package:gmw_mobile/features/mosaics/models/planet_tfo_mosaic.dart';
import 'package:gmw_mobile/features/mosaics/providers/planet_tfo_provider.dart';
import 'package:gmw_mobile/core/models/geo_bbox.dart';
import 'package:gmw_mobile/features/offline_packs/models/offline_pack.dart';
import 'package:gmw_mobile/features/offline_packs/providers/offline_packs_provider.dart';
import 'package:gmw_mobile/features/portolan/models/portolan_catalog.dart';
import 'package:gmw_mobile/features/portolan/providers/portolan_provider.dart';
import 'package:maplibre/maplibre.dart';
import 'package:material_ui/material_ui.dart';

/// Computes safe viewport padding for `CameraUpdate.bounds` so coastal
/// mangroves clear the desktop left sidebar or mobile bottom sheet while
/// guaranteeing `padding.horizontal < width` and `padding.vertical < height`.
EdgeInsets computeCameraPaddingForViewport({
  required Size viewportSize,
  required EdgeInsets mediaPadding,
}) {
  final width = viewportSize.width;
  final height = viewportSize.height;
  if (width < 120.0 || height < 120.0) {
    return EdgeInsets.zero;
  }

  double left;
  double right;
  double top;
  double bottom;
  if (width >= 768.0) {
    left = math.min(436.0, width * 0.45);
    right = math.min(72.0, width * 0.1);
    top = 48.0;
    bottom = 64.0;
  } else {
    left = 28.0;
    right = 28.0;
    top = mediaPadding.top + 84.0;
    bottom = (height * 0.36) + 52.0;
  }

  final maxHorizontal = width * 0.65;
  final horizontal = left + right;
  if (horizontal > maxHorizontal && horizontal > 0) {
    final scale = maxHorizontal / horizontal;
    left *= scale;
    right *= scale;
  }

  final maxVertical = height * 0.65;
  final vertical = top + bottom;
  if (vertical > maxVertical && vertical > 0) {
    final scale = maxVertical / vertical;
    top *= scale;
    bottom *= scale;
  }

  return EdgeInsets.fromLTRB(left, top, right, bottom);
}

/// Builds a [CameraUpdate] fitting [bounds] into the visible map viewport.
///
/// Handles antimeridian-crossing bounding boxes (`west > east`, RFC 7946, such
/// as Fiji) using a safe wrapped center and estimated zoom so the camera never
/// zooms out to the entire globe.
CameraUpdate buildCameraUpdateForBounds(
  GeoBbox bounds, {
  required EdgeInsets padding,
  double maxZoom = 12.5,
}) {
  if (bounds.west < bounds.east && (bounds.east - bounds.west) >= 350.0) {
    return const CameraUpdate.position(
      center: Geographic(lon: 15.0, lat: 0.0),
      zoom: 2.0,
    );
  }

  if (bounds.west > bounds.east) {
    final wrappedEast = bounds.east + 360.0;
    final rawLon = (bounds.west + wrappedEast) / 2.0;
    final centerLon = rawLon > 180.0 ? rawLon - 360.0 : rawLon;
    final centerLat = (bounds.south + bounds.north) / 2.0;
    final lonSpan = wrappedEast - bounds.west;
    final latSpan = (bounds.north - bounds.south).abs();
    final maxSpan = math.max(lonSpan, latSpan).clamp(0.05, 180.0);
    final zoom = (math.log(360.0 / maxSpan) / math.ln2 - 0.5).clamp(
      2.0,
      maxZoom,
    );
    return CameraUpdate.position(
      center: Geographic(lon: centerLon, lat: centerLat),
      zoom: zoom,
      padding: padding,
    );
  }

  var west = bounds.west;
  var east = bounds.east;
  var south = bounds.south;
  var north = bounds.north;
  if ((east - west).abs() < 0.005 && (north - south).abs() < 0.005) {
    west -= 0.005;
    east += 0.005;
    south -= 0.005;
    north += 0.005;
  }

  return CameraUpdate.bounds(
    GeoBox(west: west, south: south, east: east, north: north),
    padding: padding,
    maxZoom: maxZoom,
  );
}

/// Tracks the current visible map viewport bounding box.
class VisibleMapBoundsNotifier extends Notifier<GeoBbox?> {
  @override
  GeoBbox? build() => ref.read(initialAppSessionProvider)?.camera?.visibleBbox;

  void update(GeoBbox? bbox) => state = bbox;
}

final visibleMapBoundsProvider =
    NotifierProvider<VisibleMapBoundsNotifier, GeoBbox?>(
      VisibleMapBoundsNotifier.new,
    );

/// Full-screen offline-first MapLibreMap widget wired to [mapStateProvider],
/// [portolanCatalogProvider], and [localPackPmTilesProvider].
class GmwMapCanvas extends ConsumerStatefulWidget {
  const GmwMapCanvas({
    super.key,
    required this.catalog,
    this.styleBuilder = const MapStyleBuilder(),
  });

  final LocalDataCatalog catalog;
  final MapStyleBuilder styleBuilder;

  /// Resolves the effective [ConnectivityStatus] passed to [MapStyleBuilder].
  ///
  /// When a session has already loaded an online style and drops offline
  /// without a downloaded pack covering the active AOI, keeps the loaded
  /// online style mounted so on-screen layers do not disappear and MapLibre
  /// continues serving cached tiles from memory/HTTP cache.
  static ConnectivityStatus resolveEffectiveStyleConnectivity({
    required ConnectivityStatus connectivity,
    required bool hasLoadedOnlineStyle,
    required ResolvedOfflineSources offlineSources,
    required bool activeAoiHasOfflinePack,
  }) {
    if (connectivity == ConnectivityStatus.offline &&
        hasLoadedOnlineStyle &&
        (!activeAoiHasOfflinePack || offlineSources.isEmpty)) {
      return ConnectivityStatus.online;
    }
    return connectivity;
  }

  @override
  ConsumerState<GmwMapCanvas> createState() => _GmwMapCanvasState();
}

class _GmwMapCanvasState extends ConsumerState<GmwMapCanvas> {
  MapController? _mapController;
  StyleController? _styleController;

  late String _styleJson;
  late BasemapMode _loadedBasemap;
  late List<GmwLayerId> _loadedOrder;
  String? _loadedExtentPeriod;
  String? _loadedChangeStart;
  String? _loadedChangeEnd;
  String? _loadedAlertsStart;
  String? _loadedAlertsEnd;
  String? _loadedMosaicsPeriod;
  String? _loadedSentinel2Period;
  double? _loadedUserLon;
  double? _loadedUserLat;
  int _loadedPlanetMosaicsCount = 0;
  String? _loadedCatalogUrl;
  ConnectivityStatus _loadedConnectivity = ConnectivityService.initialStatus;
  bool _hasLoadedOnlineStyle = false;
  ResolvedOfflineSources _loadedOfflineSources = const ResolvedOfflineSources();
  int _lastHandledCameraRequestId = 0;
  int _lastHandledNorthResetRequestId = 0;
  Completer<void>? _nextRenderFrameCompleter;
  _CanvasSnapshotSource? _snapshotSource;
  MapSnapshotBridge? _snapshotBridge;

  @override
  void initState() {
    super.initState();
    _snapshotBridge = ref.read(mapSnapshotBridgeProvider);
    final initialState = ref.read(mapStateProvider);
    final portolan = ref.read(portolanCatalogProvider).asData?.value;
    final planetMosaics =
        ref.read(planetTfoMosaicsProvider).asData?.value ??
        const <PlanetTfoMosaic>[];
    final offlineSources =
        ref.read(localPackPmTilesProvider).asData?.value ??
        const ResolvedOfflineSources();
    final connectivity =
        ref.read(connectivityStatusProvider).asData?.value ??
        ConnectivityService.initialStatus;

    _loadedBasemap = initialState.basemap;
    _loadedOrder = List<GmwLayerId>.from(initialState.layerOrder);
    _loadedExtentPeriod = initialState
        .layer(GmwLayerId.mangroveExtent)
        .primaryPeriodValue;
    _loadedChangeStart = initialState
        .layer(GmwLayerId.mangroveChange)
        .primaryPeriodValue;
    _loadedChangeEnd = initialState
        .layer(GmwLayerId.mangroveChange)
        .secondaryPeriodValue;
    _loadedAlertsStart = initialState
        .layer(GmwLayerId.deforestationAlerts)
        .primaryPeriodValue;
    _loadedAlertsEnd = initialState
        .layer(GmwLayerId.deforestationAlerts)
        .secondaryPeriodValue;
    _loadedMosaicsPeriod = initialState
        .layer(GmwLayerId.monthlyMosaics)
        .primaryPeriodValue;
    _loadedSentinel2Period = initialState
        .layer(GmwLayerId.sentinel2Cloudless)
        .primaryPeriodValue;
    _loadedUserLon = initialState.userLon;
    _loadedUserLat = initialState.userLat;
    _loadedPlanetMosaicsCount = planetMosaics.length;
    _loadedCatalogUrl = portolan?.catalogUrl;
    _loadedOfflineSources = offlineSources;
    _hasLoadedOnlineStyle = connectivity == ConnectivityStatus.online;
    final effectiveConnectivity =
        GmwMapCanvas.resolveEffectiveStyleConnectivity(
          connectivity: connectivity,
          hasLoadedOnlineStyle: _hasLoadedOnlineStyle,
          offlineSources: offlineSources,
          activeAoiHasOfflinePack: _hasOfflinePackForActiveAoi(
            initialState.activeAoi.id,
          ),
        );
    _loadedConnectivity = effectiveConnectivity;
    _styleJson = widget.styleBuilder.buildStyleJson(
      widget.catalog,
      initialState,
      portolanCatalog: portolan,
      planetMosaics: planetMosaics,
      offlineSources: offlineSources,
      connectivity: effectiveConnectivity,
      animation: ref.read(changeAnimationProvider),
    );
    if (portolan != null || planetMosaics.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (portolan != null) _syncCatalogTemporalBounds(portolan);
        if (planetMosaics.isNotEmpty) {
          ref
              .read(mapStateProvider.notifier)
              .syncAvailableMosaics(planetMosaics);
        }
      });
    }
  }

  bool _hasOfflinePackForActiveAoi(String activeAoiId) {
    final packs = ref.read(offlinePacksProvider).asData?.value;
    if (packs == null || packs.isEmpty) return false;
    return packs.any((pack) => pack.aoiId == activeAoiId);
  }

  void _syncCatalogTemporalBounds(PortolanCatalog? catalog) {
    final alertsAsset = catalog?.layers[GmwLayerId.deforestationAlerts];
    final minMonth = MonthYear.tryParseIso(alertsAsset?.temporalStart);
    final maxMonth = MonthYear.tryParseIso(alertsAsset?.temporalEnd);
    if (minMonth != null && maxMonth != null) {
      ref
          .read(mapStateProvider.notifier)
          .syncAlertTemporalBounds(minMonth: minMonth, maxMonth: maxMonth);
    }
  }

  void _rebuildStyleIfNeeded({
    required MapState mapState,
    required PortolanCatalog? portolan,
    required List<PlanetTfoMosaic> planetMosaics,
    required ResolvedOfflineSources offlineSources,
    required ConnectivityStatus connectivity,
    required bool forceReload,
  }) {
    final extentPeriod = mapState
        .layer(GmwLayerId.mangroveExtent)
        .primaryPeriodValue;
    final changeStart = mapState
        .layer(GmwLayerId.mangroveChange)
        .primaryPeriodValue;
    final changeEnd = mapState
        .layer(GmwLayerId.mangroveChange)
        .secondaryPeriodValue;
    final alertsStart = mapState
        .layer(GmwLayerId.deforestationAlerts)
        .primaryPeriodValue;
    final alertsEnd = mapState
        .layer(GmwLayerId.deforestationAlerts)
        .secondaryPeriodValue;
    final mosaicsPeriod = mapState
        .layer(GmwLayerId.monthlyMosaics)
        .primaryPeriodValue;
    final sentinel2Period = mapState
        .layer(GmwLayerId.sentinel2Cloudless)
        .primaryPeriodValue;
    if (connectivity == ConnectivityStatus.online) {
      _hasLoadedOnlineStyle = true;
    }
    final effectiveConnectivity =
        GmwMapCanvas.resolveEffectiveStyleConnectivity(
          connectivity: connectivity,
          hasLoadedOnlineStyle: _hasLoadedOnlineStyle,
          offlineSources: offlineSources,
          activeAoiHasOfflinePack: _hasOfflinePackForActiveAoi(
            mapState.activeAoi.id,
          ),
        );
    final styleNotLoadedYet = _styleController == null;
    final filterOrUserChanged =
        changeStart != _loadedChangeStart ||
        changeEnd != _loadedChangeEnd ||
        alertsStart != _loadedAlertsStart ||
        alertsEnd != _loadedAlertsEnd ||
        mapState.userLon != _loadedUserLon ||
        mapState.userLat != _loadedUserLat;
    final needsStyleReload =
        forceReload ||
        mapState.basemap != _loadedBasemap ||
        !_listEquals(mapState.layerOrder, _loadedOrder) ||
        extentPeriod != _loadedExtentPeriod ||
        mosaicsPeriod != _loadedMosaicsPeriod ||
        sentinel2Period != _loadedSentinel2Period ||
        planetMosaics.length != _loadedPlanetMosaicsCount ||
        portolan?.catalogUrl != _loadedCatalogUrl ||
        effectiveConnectivity != _loadedConnectivity ||
        offlineSources != _loadedOfflineSources ||
        (styleNotLoadedYet && filterOrUserChanged);

    if (needsStyleReload) {
      setState(() {
        _loadedBasemap = mapState.basemap;
        _loadedOrder = List<GmwLayerId>.from(mapState.layerOrder);
        _loadedExtentPeriod = extentPeriod;
        _loadedChangeStart = changeStart;
        _loadedChangeEnd = changeEnd;
        _loadedAlertsStart = alertsStart;
        _loadedAlertsEnd = alertsEnd;
        _loadedMosaicsPeriod = mosaicsPeriod;
        _loadedSentinel2Period = sentinel2Period;
        _loadedUserLon = mapState.userLon;
        _loadedUserLat = mapState.userLat;
        _loadedPlanetMosaicsCount = planetMosaics.length;
        _loadedCatalogUrl = portolan?.catalogUrl;
        _loadedConnectivity = effectiveConnectivity;
        _loadedOfflineSources = offlineSources;
        _styleJson = widget.styleBuilder.buildStyleJson(
          widget.catalog,
          mapState,
          portolanCatalog: portolan,
          planetMosaics: planetMosaics,
          offlineSources: offlineSources,
          connectivity: effectiveConnectivity,
          animation: ref.read(changeAnimationProvider),
        );
      });
    } else {
      _loadedChangeStart = changeStart;
      _loadedChangeEnd = changeEnd;
      _loadedAlertsStart = alertsStart;
      _loadedAlertsEnd = alertsEnd;
      if (mapState.userLon != _loadedUserLon ||
          mapState.userLat != _loadedUserLat) {
        _loadedUserLon = mapState.userLon;
        _loadedUserLat = mapState.userLat;
        final style = _styleController;
        if (style != null &&
            style.sources[MapStyleBuilder.userLocationSourceId] != null) {
          unawaited(
            style.sources.updateGeoJsonData(
              MapStyleBuilder.userLocationSourceId,
              GeoJsonData.json(
                MapStyleBuilder.buildUserLocationFeatureCollection(
                  lon: mapState.userLon,
                  lat: mapState.userLat,
                ),
              ),
            ),
          );
        }
      }
      _applyLayerProperties(mapState);
    }
  }

  EdgeInsets _cameraPaddingForViewport(BuildContext context) {
    final box = context.findRenderObject();
    final viewportSize = (box is RenderBox && box.hasSize)
        ? box.size
        : MediaQuery.sizeOf(context);
    return computeCameraPaddingForViewport(
      viewportSize: viewportSize,
      mediaPadding: MediaQuery.paddingOf(context),
    );
  }

  Future<void> _animateCameraToBounds(
    GeoBbox bounds, {
    required double fallbackLon,
    required double fallbackLat,
    required double? fallbackZoom,
  }) async {
    final controller = _mapController;
    if (controller == null || !mounted) return;
    final padding = _cameraPaddingForViewport(context);
    try {
      await controller.animateCamera(
        buildCameraUpdateForBounds(bounds, padding: padding, maxZoom: 12.5),
        animation: const CameraAnimation.ease(
          duration: Duration(milliseconds: 650),
        ),
      );
    } catch (error) {
      debugPrint('MapLibre bounds animation failed, falling back: $error');
      if (!mounted) return;
      try {
        await controller.animateCamera(
          CameraUpdate.position(
            center: Geographic(lon: fallbackLon, lat: fallbackLat),
            zoom: fallbackZoom,
          ),
          animation: const CameraAnimation.ease(
            duration: Duration(milliseconds: 650),
          ),
        );
      } catch (_) {
        // Ignore if map was disposed mid-animation.
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final initialState = ref.read(mapStateProvider);
    final initialAoi = initialState.activeAoi;
    final savedCamera = initialState.savedCamera;
    final navBbox = initialAoi.navigationBbox;
    final cameraPadding = _cameraPaddingForViewport(context);
    final initCamera = savedCamera != null
        ? CameraUpdate.position(
            center: Geographic(lon: savedCamera.lon, lat: savedCamera.lat),
            zoom: savedCamera.zoom,
            bearing: savedCamera.bearing,
            pitch: savedCamera.pitch,
          )
        : buildCameraUpdateForBounds(
            GeoBbox(
              west: navBbox.west,
              south: navBbox.south,
              east: navBbox.east,
              north: navBbox.north,
            ),
            padding: cameraPadding,
            maxZoom: 12.5,
          );

    ref.listen<MapState>(mapStateProvider, (previous, next) {
      if (previous == null) return;

      if (next.cameraRequestId != _lastHandledCameraRequestId) {
        if (next.cameraTargetBounds != null) {
          _lastHandledCameraRequestId = next.cameraRequestId;
          unawaited(
            _animateCameraToBounds(
              next.cameraTargetBounds!,
              fallbackLon:
                  next.cameraTargetLon ?? next.activeAoi.navigationCenter.lon,
              fallbackLat:
                  next.cameraTargetLat ?? next.activeAoi.navigationCenter.lat,
              fallbackZoom: next.cameraTargetZoom ?? next.activeAoi.defaultZoom,
            ),
          );
        } else if (next.cameraTargetLon != null &&
            next.cameraTargetLat != null) {
          _lastHandledCameraRequestId = next.cameraRequestId;
          unawaited(
            _mapController?.animateCamera(
              CameraUpdate.position(
                center: Geographic(
                  lon: next.cameraTargetLon!,
                  lat: next.cameraTargetLat!,
                ),
                zoom: next.cameraTargetZoom,
              ),
              animation: const CameraAnimation.ease(
                duration: Duration(milliseconds: 650),
              ),
            ),
          );
        }
      }

      if (next.northResetRequestId != _lastHandledNorthResetRequestId) {
        _lastHandledNorthResetRequestId = next.northResetRequestId;
        ref.read(mapBearingProvider.notifier).update(0.0);
        unawaited(
          _mapController?.animateCamera(
            const CameraUpdate.position(bearing: 0.0, pitch: 0.0),
            animation: const CameraAnimation.ease(
              duration: Duration(milliseconds: 450),
            ),
          ),
        );
      }

      // Keep active Change Animation bounds synced if the user edits Start/End Year.
      final prevChange = previous.layer(GmwLayerId.mangroveChange);
      final nextChange = next.layer(GmwLayerId.mangroveChange);
      if (prevChange.primaryPeriodValue != nextChange.primaryPeriodValue ||
          prevChange.secondaryPeriodValue != nextChange.secondaryPeriodValue) {
        final s = int.tryParse(nextChange.primaryPeriodValue ?? '');
        final e = int.tryParse(nextChange.secondaryPeriodValue ?? '');
        if (s != null && e != null) {
          ref
              .read(changeAnimationProvider.notifier)
              .syncBounds(startYear: s, endYear: e);
        }
      }

      _rebuildStyleIfNeeded(
        mapState: next,
        portolan: ref.read(portolanCatalogProvider).asData?.value,
        planetMosaics:
            ref.read(planetTfoMosaicsProvider).asData?.value ??
            const <PlanetTfoMosaic>[],
        offlineSources:
            ref.read(localPackPmTilesProvider).asData?.value ??
            const ResolvedOfflineSources(),
        connectivity:
            ref.read(connectivityStatusProvider).asData?.value ??
            ConnectivityService.initialStatus,
        forceReload: false,
      );
    });

    ref.listen<AsyncValue<PortolanCatalog>>(portolanCatalogProvider, (
      previous,
      next,
    ) {
      final catalog = next.asData?.value;
      if (catalog == null) return;
      final catalogChanged = !identical(previous?.asData?.value, catalog);
      _syncCatalogTemporalBounds(catalog);
      _rebuildStyleIfNeeded(
        mapState: ref.read(mapStateProvider),
        portolan: catalog,
        planetMosaics:
            ref.read(planetTfoMosaicsProvider).asData?.value ??
            const <PlanetTfoMosaic>[],
        offlineSources:
            ref.read(localPackPmTilesProvider).asData?.value ??
            const ResolvedOfflineSources(),
        connectivity:
            ref.read(connectivityStatusProvider).asData?.value ??
            ConnectivityService.initialStatus,
        forceReload: catalogChanged,
      );
    });

    ref.listen<AsyncValue<List<PlanetTfoMosaic>>>(planetTfoMosaicsProvider, (
      _,
      next,
    ) {
      final mosaics = next.asData?.value;
      if (mosaics == null || mosaics.isEmpty) return;
      ref.read(mapStateProvider.notifier).syncAvailableMosaics(mosaics);
      _rebuildStyleIfNeeded(
        mapState: ref.read(mapStateProvider),
        portolan: ref.read(portolanCatalogProvider).asData?.value,
        planetMosaics: mosaics,
        offlineSources:
            ref.read(localPackPmTilesProvider).asData?.value ??
            const ResolvedOfflineSources(),
        connectivity:
            ref.read(connectivityStatusProvider).asData?.value ??
            ConnectivityService.initialStatus,
        forceReload: false,
      );
    });

    ref.listen<AsyncValue<ResolvedOfflineSources>>(localPackPmTilesProvider, (
      _,
      next,
    ) {
      final offlineSources = next.asData?.value;
      if (offlineSources == null) return;
      _rebuildStyleIfNeeded(
        mapState: ref.read(mapStateProvider),
        portolan: ref.read(portolanCatalogProvider).asData?.value,
        planetMosaics:
            ref.read(planetTfoMosaicsProvider).asData?.value ??
            const <PlanetTfoMosaic>[],
        offlineSources: offlineSources,
        connectivity:
            ref.read(connectivityStatusProvider).asData?.value ??
            ConnectivityService.initialStatus,
        forceReload: false,
      );
    });

    ref.listen<AsyncValue<ConnectivityStatus>>(connectivityStatusProvider, (
      _,
      next,
    ) {
      final status = next.asData?.value;
      if (status == null) return;
      final currentCatalog = ref.read(portolanCatalogProvider).asData?.value;
      final currentMosaics =
          ref.read(planetTfoMosaicsProvider).asData?.value ??
          const <PlanetTfoMosaic>[];
      if (status == ConnectivityStatus.online &&
          (currentCatalog == null || !currentCatalog.isRemote)) {
        unawaited(ref.read(portolanCatalogProvider.notifier).refreshCatalog());
      }
      if (status == ConnectivityStatus.online && currentMosaics.isEmpty) {
        unawaited(ref.read(planetTfoMosaicsProvider.notifier).refresh());
      }
      _rebuildStyleIfNeeded(
        mapState: ref.read(mapStateProvider),
        portolan: currentCatalog,
        planetMosaics: currentMosaics,
        offlineSources:
            ref.read(localPackPmTilesProvider).asData?.value ??
            const ResolvedOfflineSources(),
        connectivity: status,
        forceReload: false,
      );
    });

    ref.listen<ChangeAnimationState>(changeAnimationProvider, (_, next) {
      // Zero-reload GPU frame update: mutate filter/color/visibility in place.
      _applyLayerProperties(ref.read(mapStateProvider), next);
    });

    ref.listen<CustomAreaDrawState>(customAreaDrawProvider, (_, next) {
      _updateCustomDrawGeoJson(next);
    });

    ref.listen(customAreasProvider, (_, _) {
      _updateActiveCustomAreaGeoJson();
    });

    ref.listen<String>(mapStateProvider.select((s) => s.activeAoi.id), (_, _) {
      _updateActiveCustomAreaGeoJson();
    });

    final isExporting = ref.watch(
      changeAnimationExportProvider.select((s) => s.isExporting),
    );

    return MapLibreMap(
      options: MapOptions(
        style: MapStyle.json(_styleJson),
        initCamera: initCamera,
        minZoom: 2,
        maxZoom: 18,
      ),
      onMapCreated: (controller) {
        _mapController = controller;
        final source = _CanvasSnapshotSource(this);
        _snapshotSource = source;
        _snapshotBridge?.attach(source);
      },
      onRenderFrame: isExporting ? (_) => _completeRenderFrameWaiter() : null,
      onStyleLoaded: (style) {
        _styleController = style;
        _applyLayerProperties(ref.read(mapStateProvider));
        _updateActiveCustomAreaGeoJson();
        _updateCustomDrawGeoJson(ref.read(customAreaDrawProvider));
        _captureVisibleBounds();
      },
      onClick: (event) {
        final draw = ref.read(customAreaDrawProvider);
        if (!draw.isDrawing) return;
        final pt = (lon: event.point.lon, lat: event.point.lat);
        final notifier = ref.read(customAreaDrawProvider.notifier);
        if (draw.mode == CustomAreaDrawMode.polygon) {
          notifier.addPolygonVertex(pt);
        } else if (draw.mode == CustomAreaDrawMode.bbox) {
          if (draw.bboxCorner1 == null || draw.bboxCorner2 != null) {
            notifier.setBboxCorner1(pt);
          } else {
            notifier.setBboxCorner2(pt);
          }
        }
      },
      onDragStart: (event) {
        final draw = ref.read(customAreaDrawProvider);
        if (draw.mode != CustomAreaDrawMode.bbox) return;
        event.preventDefault();
        final pt = (lon: event.point.lon, lat: event.point.lat);
        ref.read(customAreaDrawProvider.notifier)
          ..setBboxCorner1(pt)
          ..setBboxCorner2(pt);
      },
      onDrag: (event) {
        final draw = ref.read(customAreaDrawProvider);
        if (draw.mode != CustomAreaDrawMode.bbox) return;
        ref.read(customAreaDrawProvider.notifier).setBboxCorner2((
          lon: event.point.lon,
          lat: event.point.lat,
        ));
      },
      onDragEnd: (event) {
        final draw = ref.read(customAreaDrawProvider);
        if (draw.mode != CustomAreaDrawMode.bbox) return;
        ref.read(customAreaDrawProvider.notifier).setBboxCorner2((
          lon: event.point.lon,
          lat: event.point.lat,
        ));
      },
      onCameraMove: (event) {
        ref.read(mapBearingProvider.notifier).update(event.camera.bearing);
        ref.read(mapZoomProvider.notifier).update(event.camera.zoom);
        ref
            .read(mapCenterProvider.notifier)
            .update(lon: event.camera.center.lon, lat: event.camera.center.lat);
      },
      onCameraMoveEnd: (event) {
        ref.read(mapBearingProvider.notifier).update(event.camera.bearing);
        ref.read(mapZoomProvider.notifier).update(event.camera.zoom);
        ref
            .read(mapCenterProvider.notifier)
            .update(lon: event.camera.center.lon, lat: event.camera.center.lat);
        _captureVisibleBounds();
      },
      onError: (event) {
        debugPrint('MapLibre error: ${event.message}');
      },
    );
  }

  void _captureVisibleBounds() {
    final controller = _mapController;
    if (controller == null) return;
    try {
      final bounds = controller.getVisibleBounds();
      final bbox = GeoBbox(
        west: bounds.west,
        south: bounds.south,
        east: bounds.east,
        north: bounds.north,
      );
      ref.read(visibleMapBoundsProvider.notifier).update(bbox);

      final cam = controller.getCamera();
      ref.read(mapZoomProvider.notifier).update(cam.zoom);
      ref
          .read(mapCenterProvider.notifier)
          .update(lon: cam.center.lon, lat: cam.center.lat);
      ref
          .read(mapStateProvider.notifier)
          .updateCamera(
            SavedMapCamera(
              lon: cam.center.lon,
              lat: cam.center.lat,
              zoom: cam.zoom,
              bearing: cam.bearing,
              pitch: cam.pitch,
              visibleBbox: bbox,
            ),
          );
    } catch (_) {
      // Ignore if map has not finished initial layout yet.
    }
  }

  void _applyLayerProperties(
    MapState state, [
    ChangeAnimationState? animation,
  ]) {
    final style = _styleController;
    if (style == null) return;
    final ChangeAnimationState anim =
        animation ?? ref.read(changeAnimationProvider);
    final portolan = ref.read(portolanCatalogProvider).asData?.value;

    style.batch(() {
      final extent = state.layer(GmwLayerId.mangroveExtent);
      _updateLayerOpacity(
        style: style,
        layerId: MapStyleBuilder.extentFillLayerId,
        config: anim.isActive ? extent.copyWith(enabled: false) : extent,
        fillMultiplier: 1.0,
      );
      if (style.layers[MapStyleBuilder.extentOutlineLayerId]
          case final LineStyleLayer lineLayer) {
        lineLayer
          ..visible = extent.enabled && !anim.isActive
          ..opacity = Expression.literal(extent.opacity);
      }

      final extent2020 = state.layer(GmwLayerId.mangroveExtent2020);
      _updateLayerOpacity(
        style: style,
        layerId: MapStyleBuilder.extent2020FillLayerId,
        config: anim.isActive
            ? extent2020.copyWith(enabled: false)
            : extent2020,
        fillMultiplier: 1.0,
      );
      if (style.layers[MapStyleBuilder.extent2020OutlineLayerId]
          case final LineStyleLayer lineLayer) {
        lineLayer
          ..visible = extent2020.enabled && !anim.isActive
          ..opacity = Expression.literal(extent2020.opacity);
      }

      final change = state.layer(GmwLayerId.mangroveChange);
      _updateLayerOpacity(
        style: style,
        layerId: MapStyleBuilder.changeFillLayerId,
        config: anim.isActive ? change.copyWith(enabled: false) : change,
        fillMultiplier: 1.0,
      );
      if (style.layers[MapStyleBuilder.changeFillLayerId]
          case final FillStyleLayer changeLayer
          when changeLayer.sourceLayerId != null) {
        final startYear = int.tryParse(change.primaryPeriodValue ?? '') ?? 1985;
        final endYear = int.tryParse(change.secondaryPeriodValue ?? '') ?? 2025;
        changeLayer
          ..filter = Expression<bool>.raw(
            MapStyleBuilder.buildStaticChangeFilter(
              startYear: startYear,
              endYear: endYear,
            ),
          )
          ..color = Expression<Color>.raw(
            MapStyleBuilder.buildStaticChangeColorExpression(
              startYear: startYear,
              endYear: endYear,
            ),
          );
      }

      if (style.layers[MapStyleBuilder.animStableFillLayerId]
          case final FillStyleLayer stableLayer) {
        stableLayer.visible = anim.isActive;
      }

      if (style.layers[MapStyleBuilder.animChangeFillLayerId]
          case final FillStyleLayer animChangeLayer) {
        animChangeLayer.visible = anim.isActive;
        if (anim.isActive) {
          animChangeLayer
            ..filter = Expression<bool>.raw(
              MapStyleBuilder.buildChangeAnimationFilter(
                startYear: anim.startYear,
                currentYear: anim.currentYear,
              ),
            )
            ..color = Expression<Color>.raw(
              MapStyleBuilder.buildChangeAnimationColorExpression(
                startYear: anim.startYear,
                currentYear: anim.currentYear,
              ),
            );
        }
      }

      final alerts = state.layer(GmwLayerId.deforestationAlerts);
      if (style.layers[MapStyleBuilder.alertsCircleLayerId]
          case final CircleStyleLayer alertsLayer) {
        alertsLayer
          ..visible = alerts.enabled && !anim.isActive
          ..opacity = Expression.literal(alerts.opacity);
        if (alertsLayer.sourceLayerId != null) {
          final alertsFilter = MapStyleBuilder.buildAlertsDateFilter(
            portolanCatalog: portolan,
            startLabel: alerts.primaryPeriodValue,
            endLabel: alerts.secondaryPeriodValue,
          );
          alertsLayer.filter = alertsFilter == null
              ? null
              : Expression<bool>.raw(alertsFilter);
        }
      }

      final mosaics = state.layer(GmwLayerId.monthlyMosaics);
      _updateLayerOpacity(
        style: style,
        layerId: MapStyleBuilder.mosaicsOverlayLayerId,
        config: anim.isActive ? mosaics.copyWith(enabled: false) : mosaics,
        fillMultiplier: 1.0,
      );

      final tidalMarshes = state.layer(GmwLayerId.tidalMarshes);
      _updateLayerOpacity(
        style: style,
        layerId: MapStyleBuilder.tidalMarshesLayerId,
        config: anim.isActive
            ? tidalMarshes.copyWith(enabled: false)
            : tidalMarshes,
        fillMultiplier: 1.0,
      );

      final sentinel2 = state.layer(GmwLayerId.sentinel2Cloudless);
      _updateLayerOpacity(
        style: style,
        layerId: MapStyleBuilder.sentinel2OverlayLayerId,
        config: anim.isActive ? sentinel2.copyWith(enabled: false) : sentinel2,
        fillMultiplier: 1.0,
      );
    });
  }

  void _updateLayerOpacity({
    required StyleController style,
    required String layerId,
    required MapLayerConfig config,
    required double fillMultiplier,
  }) {
    final layer = style.layers[layerId];
    if (layer is FillStyleLayer) {
      layer
        ..visible = config.enabled
        ..opacity = Expression.literal(fillMultiplier * config.opacity);
    } else if (layer is RasterStyleLayer) {
      layer
        ..visible = config.enabled
        ..opacity = Expression.literal(config.opacity);
    }
  }

  @override
  void dispose() {
    _completeRenderFrameWaiter();
    final source = _snapshotSource;
    if (source != null) {
      _snapshotBridge?.detach(source);
      _snapshotSource = null;
    }
    super.dispose();
  }

  void _completeRenderFrameWaiter() {
    final completer = _nextRenderFrameCompleter;
    _nextRenderFrameCompleter = null;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
  }

  Future<void> _waitForNextRenderFrame(Duration timeout) {
    final existing = _nextRenderFrameCompleter;
    if (existing != null && !existing.isCompleted) {
      existing.complete();
    }
    final completer = Completer<void>();
    _nextRenderFrameCompleter = completer;
    return completer.future.timeout(
      timeout,
      onTimeout: () {
        if (identical(_nextRenderFrameCompleter, completer)) {
          _nextRenderFrameCompleter = null;
        }
      },
    );
  }

  void _updateActiveCustomAreaGeoJson() {
    final style = _styleController;
    if (style == null ||
        style.sources[MapStyleBuilder.customAreaSourceId] == null) {
      return;
    }
    final activeAoi = ref.read(mapStateProvider).activeAoi;
    final areas = ref.read(customAreasProvider);
    final custom = findActiveCustomArea(areas, activeAoi);
    unawaited(
      style.sources.updateGeoJsonData(
        MapStyleBuilder.customAreaSourceId,
        GeoJsonData.json(
          MapStyleBuilder.buildCustomAreaFeatureCollection(custom?.geometry),
        ),
      ),
    );
  }

  void _updateCustomDrawGeoJson(CustomAreaDrawState drawState) {
    final style = _styleController;
    if (style == null ||
        style.sources[MapStyleBuilder.customDrawSourceId] == null) {
      return;
    }
    unawaited(
      style.sources.updateGeoJsonData(
        MapStyleBuilder.customDrawSourceId,
        GeoJsonData.json(
          MapStyleBuilder.buildCustomDrawFeatureCollection(drawState),
        ),
      ),
    );
  }

  bool _listEquals<T>(List<T> a, List<T> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

class _CanvasSnapshotSource implements MapSnapshotSource {
  _CanvasSnapshotSource(this._state);

  final _GmwMapCanvasState _state;

  @override
  Size? get logicalSize {
    if (!_state.mounted) return null;
    final box = _state.context.findRenderObject();
    return (box is RenderBox && box.hasSize) ? box.size : null;
  }

  @override
  double get devicePixelRatio {
    if (!_state.mounted) return 1.0;
    return MediaQuery.devicePixelRatioOf(_state.context);
  }

  @override
  Future<Uint8List?> takeSnapshot({double? pixelRatio}) async {
    final controller = _state._mapController;
    if (controller == null || !_state.mounted) return null;
    return controller.takeSnapshot(pixelRatio: pixelRatio);
  }

  @override
  Future<void> waitForNextRenderFrame({
    Duration timeout = const Duration(milliseconds: 300),
  }) {
    if (!_state.mounted) return Future<void>.value();
    return _state._waitForNextRenderFrame(timeout);
  }
}

/// Helper kept for diagnostics/tests when inspecting encoded GeoJSON payloads.
String encodeGeoJsonObject(Map<String, Object?> value) => jsonEncode(value);
