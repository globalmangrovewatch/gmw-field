import 'dart:convert';
import 'dart:math' as math;

import 'package:gmw_mobile/core/config/basemap_config.dart';
import 'package:gmw_mobile/core/connectivity/connectivity_service.dart';
import 'package:gmw_mobile/features/custom_area/models/custom_area.dart';
import 'package:gmw_mobile/features/custom_area/providers/custom_area_provider.dart';
import 'package:gmw_mobile/features/map/models/map_layer_state.dart';
import 'package:gmw_mobile/features/map/providers/change_animation_provider.dart';
import 'package:gmw_mobile/features/map/utils/month_period.dart';
import 'package:gmw_mobile/features/mosaics/models/planet_tfo_mosaic.dart';
import 'package:gmw_mobile/features/offline_packs/models/offline_pack.dart';
import 'package:gmw_mobile/features/portolan/models/portolan_catalog.dart';
import 'package:gmw_mobile/features/portolan/services/portolan_catalog_service.dart';

/// Builds a 100% offline-safe MapLibre Style v8 JSON document with strictly
/// separated basemap and Global Mangrove Watch overlay sources/layers.
///
/// For each GMW layer, resolves sources in priority order:
/// 1. Remote global Portolan `.pmtiles` (`pmtiles://https://...`, vector or raster)
///    when online and configured — supporting all 41 annual years and global panning.
/// 2. Local downloaded `.pmtiles` (`pmtiles://file:///...`) from an offline pack
///    when offline (or when no remote asset exists for that layer).
/// 3. Bundled Sundarbans local offline fallback (`LocalDataCatalog`).
class MapStyleBuilder {
  const MapStyleBuilder({
    this.basemapConfig = const BasemapConfig.fromEnvironment(),
  });

  final BasemapConfig basemapConfig;

  static const String basemapSourceId = 'gmw_basemap';
  static const String protomapsSourceId = 'protomaps';
  static const String onlineBasemapSourceId = 'gmw_online_basemap';
  static const String onlineBasemapLayerId = 'basemap-online-raster';
  static const String offlineBasemapSourceId = 'gmw_offline_basemap';
  static const String offlineBasemapLayerId = 'basemap-offline-raster';
  static const String defaultProtomapsPmTilesUrl =
      'https://gmw-portolan-sdi.s3.us-west-2.amazonaws.com/PortolanData/protomaps-basemap-z13/protomaps_basemap_z13.pmtiles';
  static const String defaultStableMangrovesPmTilesUrl =
      'https://gmw-portolan-sdi.s3.us-west-2.amazonaws.com/PortolanData/gmw-v4112-stable/gmw_v4112_stable.pmtiles';
  static const String defaultStableMangrovesSourceLayer = 'gmw_v4112_stable';
  static const String stableSourceId = 'gmw_stable';
  static const String extentSourceId = 'gmw_extent';
  static const String extent2020SourceId = 'gmw_extent_2020';
  static const String changeSourceId = 'gmw_change';
  static const String alertsSourceId = 'gmw_alerts';
  static const String mosaicsSourceId = 'gmw_mosaics';
  static const String tidalMarshesSourceId = 'gmw_tidal_marshes';
  static const String sentinel2SourceId = 'gmw_s2_cloudless';
  static const String customAreaSourceId = 'gmw_custom_area';
  static const String customDrawSourceId = 'gmw_custom_draw';
  static const String userLocationSourceId = 'gmw_user_location';

  static const String extentFillLayerId = 'gmw-extent-fill';
  static const String extentOutlineLayerId = 'gmw-extent-outline';
  static const String extent2020FillLayerId = 'gmw-extent-2020-fill';
  static const String extent2020OutlineLayerId = 'gmw-extent-2020-outline';
  static const String changeFillLayerId = 'gmw-change-fill';
  static const String alertsCircleLayerId = 'gmw-alerts-circle';
  static const String mosaicsOverlayLayerId = 'gmw-mosaics-overlay';
  static const String tidalMarshesLayerId = 'gmw-tidal-marshes-raster';
  static const String sentinel2OverlayLayerId = 'gmw-s2-cloudless-overlay';
  static const String animStableFillLayerId = 'gmw-anim-stable-fill';
  static const String animChangeFillLayerId = 'gmw-anim-change-fill';

  /// Small LRU-like cache (max 2 entries: Protomaps white + black) so the
  /// 237 KB Protomaps style JSONs are decoded at most once per asset string.
  static final Map<String, _ParsedProtomapsStyle> _protomapsStyleCache = {};

  /// Builds the static Mangrove Net Change filter comparing [startYear] and
  /// [endYear] bits inside the 41-year bitmask attribute `m`.
  static List<Object?> buildStaticChangeFilter({
    required int startYear,
    required int endYear,
  }) {
    final s = startYear.clamp(1985, 2024);
    final e = endYear.clamp(s + 1, 2025);
    final startIdx = s - 1985;
    final endIdx = e - 1985;
    return [
      '!=',
      [
        'slice',
        ['get', 'm'],
        startIdx,
        startIdx + 1,
      ],
      [
        'slice',
        ['get', 'm'],
        endIdx,
        endIdx + 1,
      ],
    ];
  }

  /// Builds the static Mangrove Net Change Gain/Loss color expression for
  /// [startYear] → [endYear].
  static List<Object?> buildStaticChangeColorExpression({
    required int startYear,
    required int endYear,
  }) {
    final s = startYear.clamp(1985, 2024);
    final e = endYear.clamp(s + 1, 2025);
    final startIdx = s - 1985;
    final endIdx = e - 1985;
    return [
      'case',
      [
        'all',
        [
          '==',
          [
            'slice',
            ['get', 'm'],
            startIdx,
            startIdx + 1,
          ],
          '0',
        ],
        [
          '==',
          [
            'slice',
            ['get', 'm'],
            endIdx,
            endIdx + 1,
          ],
          '1',
        ],
      ],
      '#A6CB10',
      '#EB6240',
    ];
  }

  /// Builds the `months_since_alert` filter for vector disturbance alerts, or
  /// returns `null` when the full dataset range is selected.
  static List<Object?>? buildAlertsDateFilter({
    required PortolanCatalog? portolanCatalog,
    required String? startLabel,
    required String? endLabel,
  }) {
    final alertsAsset = portolanCatalog?.layers[GmwLayerId.deforestationAlerts];
    final dataMin =
        MonthYear.tryParseIso(alertsAsset?.temporalStart) ??
        const MonthYear(2020, 1);
    final dataMax =
        MonthYear.tryParseIso(alertsAsset?.temporalEnd) ??
        const MonthYear(2026, 10);
    final selectedStart = MonthYear.tryParseLabel(startLabel);
    final selectedEnd = MonthYear.tryParseLabel(endLabel);
    if (selectedStart == null || selectedEnd == null) return null;
    if (selectedStart.compareTo(dataMin) <= 0 &&
        selectedEnd.compareTo(dataMax) >= 0) {
      return null;
    }
    final minMonthsAgo = math.max(0, dataMax.monthsBetween(selectedEnd));
    final maxMonthsAgo = math.max(
      minMonthsAgo,
      dataMax.monthsBetween(selectedStart),
    );
    return [
      'all',
      [
        '>=',
        ['get', 'months_since_alert'],
        minMonthsAgo,
      ],
      [
        '<=',
        ['get', 'months_since_alert'],
        maxMonthsAgo,
      ],
    ];
  }

  static _ParsedProtomapsStyle? _parseProtomapsStyleCached(String rawJson) {
    final cached = _protomapsStyleCache[rawJson];
    if (cached != null) return cached;
    try {
      final decodedStyle = jsonDecode(rawJson) as Map<String, Object?>;
      final rawLayers = decodedStyle['layers'];
      if (rawLayers is List<Object?> && rawLayers.isNotEmpty) {
        final parsed = _ParsedProtomapsStyle(
          layers: rawLayers.whereType<Map<String, Object?>>().toList(
            growable: false,
          ),
          glyphs: decodedStyle['glyphs'] as String?,
          sprite: decodedStyle['sprite'] as String?,
        );
        if (_protomapsStyleCache.length >= 2) {
          _protomapsStyleCache.clear();
        }
        _protomapsStyleCache[rawJson] = parsed;
        return parsed;
      }
    } catch (_) {
      // Fall back cleanly if style JSON is malformed.
    }
    return null;
  }

  /// Builds a MapLibre GPU filter selecting every dynamic polygon in
  /// `gmw_v4112_change` that had mangrove presence at any year in
  /// `[startYear, currentYear]`.
  static List<Object?> buildChangeAnimationFilter({
    required int startYear,
    required int currentYear,
  }) {
    final startIdx = (startYear - 1985).clamp(0, 40);
    final currIdx = (currentYear - 1985).clamp(startIdx, 40);
    return [
      'in',
      '1',
      [
        'slice',
        ['get', 'm'],
        startIdx,
        currIdx + 1,
      ],
    ];
  }

  /// Builds a MapLibre GPU `case` color expression for `gmw_v4112_change`
  /// coloring current mangroves by persistence/gain recency and lost mangroves
  /// by loss recency — strictly relative to [startYear].
  static List<Object?> buildChangeAnimationColorExpression({
    required int startYear,
    required int currentYear,
  }) {
    final startIdx = (startYear - 1985).clamp(0, 40);
    final currIdx = (currentYear - 1985).clamp(startIdx, 40);
    final currBit = <Object?>[
      'slice',
      ['get', 'm'],
      currIdx,
      currIdx + 1,
    ];

    if (currIdx == startIdx) {
      return [
        'case',
        ['==', currBit, '1'],
        '#006A65',
        '#DC2626',
      ];
    }

    final elapsed = currIdx - startIdx;
    final presentExpr = <Object?>[
      'case',
      // Continuously mangrove from startYear through currentYear -> Persistent
      [
        '!',
        [
          'in',
          '0',
          [
            'slice',
            ['get', 'm'],
            startIdx,
            currIdx + 1,
          ],
        ],
      ],
      '#006A65',
      if (elapsed >= 20) ...[
        [
          '!',
          [
            'in',
            '0',
            [
              'slice',
              ['get', 'm'],
              currIdx - 20,
              currIdx + 1,
            ],
          ],
        ],
        '#00857F',
      ],
      if (elapsed >= 10) ...[
        [
          '!',
          [
            'in',
            '0',
            [
              'slice',
              ['get', 'm'],
              currIdx - 10,
              currIdx + 1,
            ],
          ],
        ],
        '#00A39B',
      ],
      if (elapsed >= 5) ...[
        [
          '!',
          [
            'in',
            '0',
            [
              'slice',
              ['get', 'm'],
              currIdx - 5,
              currIdx + 1,
            ],
          ],
        ],
        '#00C5BD',
      ],
      if (elapsed >= 2) ...[
        [
          '!',
          [
            'in',
            '0',
            [
              'slice',
              ['get', 'm'],
              currIdx - 2,
              currIdx + 1,
            ],
          ],
        ],
        '#4CE0D2',
      ],
      '#99F6EE',
    ];

    final lostExpr = <Object?>[
      'case',
      [
        'in',
        '1',
        [
          'slice',
          ['get', 'm'],
          math.max(startIdx, currIdx - 2),
          currIdx,
        ],
      ],
      '#DC2626',
      if (elapsed > 2) ...[
        [
          'in',
          '1',
          [
            'slice',
            ['get', 'm'],
            math.max(startIdx, currIdx - 5),
            currIdx,
          ],
        ],
        '#EB6240',
      ],
      if (elapsed > 5) ...[
        [
          'in',
          '1',
          [
            'slice',
            ['get', 'm'],
            math.max(startIdx, currIdx - 10),
            currIdx,
          ],
        ],
        '#F59E0B',
      ],
      if (elapsed > 10) ...[
        [
          'in',
          '1',
          [
            'slice',
            ['get', 'm'],
            math.max(startIdx, currIdx - 20),
            currIdx,
          ],
        ],
        '#FCD34D',
      ],
      '#FEF08A',
    ];

    return [
      'case',
      ['==', currBit, '1'],
      presentExpr,
      lostExpr,
    ];
  }

  /// Generates a complete MapLibre Style v8 JSON string.
  String buildStyleJson(
    LocalDataCatalog catalog,
    MapState state, {
    PortolanCatalog? portolanCatalog,
    List<PlanetTfoMosaic> planetMosaics = const [],
    ResolvedOfflineSources offlineSources = const ResolvedOfflineSources(),
    Map<GmwLayerId, String> localPackPmTiles = const {},
    ConnectivityStatus connectivity = ConnectivityStatus.offline,
    ChangeAnimationState animation = const ChangeAnimationState(),
  }) {
    final (
      String bgColor,
      String landColor,
      String landOutlineColor,
      String waterColor,
    ) = switch (state.basemap) {
      BasemapMode.satellite => ('#0B1E29', '#1A342B', '#2C5446', '#091821'),
      BasemapMode.light => ('#C8DFEA', '#EEF2EB', '#B5C7C4', '#B4D4E4'),
      BasemapMode.dark => ('#0D141B', '#192027', '#3E4948', '#080F15'),
    };

    final extentPeriod = state
        .layer(GmwLayerId.mangroveExtent)
        .primaryPeriodValue;
    final extentYearMatch = extentPeriod == null
        ? null
        : RegExp(r'\b(19\d{2}|20\d{2})\b').firstMatch(extentPeriod);
    final selectedExtentYear = extentYearMatch != null
        ? int.tryParse(extentYearMatch.group(1)!)
        : null;

    _ResolvedSource resolveSource(GmwLayerId id) {
      final rawAsset = portolanCatalog?.layers[id];
      final asset = id == GmwLayerId.mangroveExtent
          ? rawAsset?.resolveForYear(selectedExtentYear)
          : rawAsset;
      if (connectivity == ConnectivityStatus.online &&
          asset != null &&
          asset.isRemote) {
        return _ResolvedSource(
          pmtilesUri: 'pmtiles://${asset.pmtilesUrl!}',
          tileType: asset.tileType,
          sourceLayer: asset.sourceLayer ?? catalog.pmtilesSourceLayer,
        );
      }
      if (id == GmwLayerId.mangroveExtent) {
        final localYear =
            offlineSources.extentByYear[selectedExtentYear ?? 2025];
        if (localYear != null) {
          return _ResolvedSource(
            pmtilesUri: localYear.uri,
            tileType: rawAsset?.tileType ?? PortolanTileType.vector,
            sourceLayer:
                localYear.sourceLayer ??
                asset?.sourceLayer ??
                catalog.pmtilesSourceLayer,
          );
        }
        if (offlineSources.extentByYear.isEmpty) {
          final legacyUri = localPackPmTiles[id];
          if (legacyUri != null) {
            return _ResolvedSource(
              pmtilesUri: legacyUri,
              tileType: rawAsset?.tileType ?? PortolanTileType.vector,
              sourceLayer: rawAsset?.sourceLayer ?? catalog.pmtilesSourceLayer,
            );
          }
        }
      } else {
        final localLayer = offlineSources.layers[id];
        if (localLayer != null) {
          return _ResolvedSource(
            pmtilesUri: localLayer.uri,
            tileType:
                rawAsset?.tileType ??
                PortolanCatalogService.defaultTileTypeFor(id),
            sourceLayer:
                localLayer.sourceLayer ??
                rawAsset?.sourceLayer ??
                catalog.pmtilesSourceLayer,
          );
        }
        final legacyUri = localPackPmTiles[id];
        if (legacyUri != null) {
          return _ResolvedSource(
            pmtilesUri: legacyUri,
            tileType:
                rawAsset?.tileType ??
                PortolanCatalogService.defaultTileTypeFor(id),
            sourceLayer: rawAsset?.sourceLayer ?? catalog.pmtilesSourceLayer,
          );
        }
      }
      if (id == GmwLayerId.mangroveExtent && catalog.usingPmTiles) {
        return _ResolvedSource(
          pmtilesUri: catalog.pmtilesUri,
          tileType: PortolanTileType.vector,
          sourceLayer: catalog.pmtilesSourceLayer,
        );
      }
      return const _ResolvedSource();
    }

    final extentSrc = resolveSource(GmwLayerId.mangroveExtent);
    final extent2020Src = resolveSource(GmwLayerId.mangroveExtent2020);
    final changeSrc = resolveSource(GmwLayerId.mangroveChange);
    final alertsSrc = resolveSource(GmwLayerId.deforestationAlerts);
    final mosaicsSrc = resolveSource(GmwLayerId.monthlyMosaics);
    final tidalMarshesSrc = resolveSource(GmwLayerId.tidalMarshes);
    final sentinel2Src = resolveSource(GmwLayerId.sentinel2Cloudless);

    // Resolve Protomaps vector basemap (white/black) for Light & Dark modes
    // first so we skip decoding the unused GeoJSON fallback basemap when active.
    final isVectorBasemapMode =
        state.basemap == BasemapMode.light || state.basemap == BasemapMode.dark;
    final rawProtomapsStyleJson = state.basemap == BasemapMode.light
        ? catalog.protomapsWhiteStyleJson
        : (state.basemap == BasemapMode.dark
              ? catalog.protomapsBlackStyleJson
              : null);
    final protomapsPmTilesUri = isVectorBasemapMode
        ? (connectivity == ConnectivityStatus.online
              ? 'pmtiles://${portolanCatalog?.basemapAsset?.pmtilesUrl ?? defaultProtomapsPmTilesUrl}'
              : offlineSources.vectorBasemap?.uri)
        : null;

    final parsedProtomaps =
        (rawProtomapsStyleJson != null && protomapsPmTilesUri != null)
        ? _parseProtomapsStyleCached(rawProtomapsStyleJson)
        : null;
    final protomapsGlyphs = parsedProtomaps?.glyphs;
    final protomapsSprite = parsedProtomaps?.sprite;
    final protomapsLayers = parsedProtomaps?.layers;
    final useProtomapsVector = protomapsLayers != null;

    final sources = <String, Object?>{
      if (!useProtomapsVector)
        basemapSourceId: {
          'type': 'geojson',
          'data': jsonDecode(catalog.basemapGeoJson),
        },
      extentSourceId: extentSrc.isPmTiles
          ? extentSrc.toMapLibreSource()
          : {'type': 'geojson', 'data': jsonDecode(catalog.extentGeoJson)},
      changeSourceId: changeSrc.isPmTiles
          ? changeSrc.toMapLibreSource()
          : {'type': 'geojson', 'data': jsonDecode(catalog.changeGeoJson)},
      alertsSourceId: alertsSrc.isPmTiles
          ? alertsSrc.toMapLibreSource()
          : {'type': 'geojson', 'data': jsonDecode(catalog.alertsGeoJson)},
      userLocationSourceId: {
        'type': 'geojson',
        'data': buildUserLocationFeatureCollection(
          lon: state.userLon,
          lat: state.userLat,
        ),
      },
      customAreaSourceId: {
        'type': 'geojson',
        'data': buildCustomAreaFeatureCollection(null),
      },
      customDrawSourceId: {
        'type': 'geojson',
        'data': buildCustomDrawFeatureCollection(const CustomAreaDrawState()),
      },
    };

    if (extent2020Src.isPmTiles) {
      sources[extent2020SourceId] = extent2020Src.toMapLibreSource();
    }
    // Resolve Planet Tropical Forest Observatory (TFO) monthly raster tiles
    // when online with a configured API key (and no Portolan PMTiles override).
    String? planetMosaicTileUrl;
    var planetMosaicMaxZoom = 15;
    if (!mosaicsSrc.isPmTiles &&
        connectivity == ConnectivityStatus.online &&
        basemapConfig.hasPlanetTfoApiKey) {
      final selectedLabel = state
          .layer(GmwLayerId.monthlyMosaics)
          .primaryPeriodValue;
      PlanetTfoMosaic? matched;
      if (selectedLabel != null) {
        for (final m in planetMosaics) {
          if (m.label == selectedLabel) {
            matched = m;
            break;
          }
        }
      }
      matched ??= planetMosaics.isNotEmpty ? planetMosaics.first : null;
      final mosaicName =
          matched?.name ?? PlanetTfoMosaic.mosaicNameFromLabel(selectedLabel);
      if (mosaicName != null) {
        planetMosaicTileUrl = basemapConfig.planetMosaicTileUrl(mosaicName);
        planetMosaicMaxZoom = matched?.maxZoom ?? 15;
      }
    }

    if (mosaicsSrc.isPmTiles) {
      sources[mosaicsSourceId] = mosaicsSrc.toMapLibreSource();
    } else if (planetMosaicTileUrl != null) {
      sources[mosaicsSourceId] = {
        'type': 'raster',
        'tiles': [planetMosaicTileUrl],
        'tileSize': 256,
        'maxzoom': planetMosaicMaxZoom,
      };
    }
    if (tidalMarshesSrc.isPmTiles) {
      sources[tidalMarshesSourceId] = tidalMarshesSrc.toMapLibreSource();
    }
    if (sentinel2Src.isPmTiles) {
      sources[sentinel2SourceId] = sentinel2Src.toMapLibreSource();
    } else if (connectivity == ConnectivityStatus.online) {
      final selectedYear =
          int.tryParse(
            state.layer(GmwLayerId.sentinel2Cloudless).primaryPeriodValue ?? '',
          ) ??
          BasemapConfig.eoxLatestYear;
      sources[sentinel2SourceId] = {
        'type': 'raster',
        'tiles': [BasemapConfig.eoxSatelliteTileUrl(selectedYear)],
        'tileSize': 256,
        'maxzoom': 14,
      };
    }
    String? stableSourceLayer;
    if (connectivity == ConnectivityStatus.online) {
      final stableAsset = portolanCatalog?.stableMangrovesAsset;
      final stableUrl = stableAsset?.isRemote == true
          ? stableAsset!.pmtilesUrl
          : defaultStableMangrovesPmTilesUrl;
      stableSourceLayer =
          stableAsset?.sourceLayer ?? defaultStableMangrovesSourceLayer;
      sources[stableSourceId] = {
        'type': 'vector',
        'url': 'pmtiles://$stableUrl',
      };
    }
    if (useProtomapsVector) {
      sources[protomapsSourceId] = {
        'type': 'vector',
        'url': protomapsPmTilesUri,
        'minzoom': 0,
        'maxzoom': 13,
      };
    } else if (connectivity == ConnectivityStatus.online &&
        state.basemap == BasemapMode.satellite) {
      final (String tileUrl, int maxZoom) = basemapConfig.hasMapboxToken
          ? (basemapConfig.mapboxSatelliteTileUrl!, 18)
          : (BasemapConfig.eox2025SatelliteTileUrl, 14);
      sources[onlineBasemapSourceId] = {
        'type': 'raster',
        'tiles': [tileUrl],
        'tileSize': 256,
        'maxzoom': maxZoom,
      };
    } else if (connectivity == ConnectivityStatus.online &&
        isVectorBasemapMode) {
      final (String tileUrl, int maxZoom) = switch (state.basemap) {
        BasemapMode.light => (
          'https://server.arcgisonline.com/ArcGIS/rest/services/Canvas/World_Light_Gray_Base/MapServer/tile/{z}/{y}/{x}',
          16,
        ),
        BasemapMode.dark => (
          'https://server.arcgisonline.com/ArcGIS/rest/services/Canvas/World_Dark_Gray_Base/MapServer/tile/{z}/{y}/{x}',
          16,
        ),
        BasemapMode.satellite => (BasemapConfig.eox2025SatelliteTileUrl, 14),
      };
      sources[onlineBasemapSourceId] = {
        'type': 'raster',
        'tiles': [tileUrl],
        'tileSize': 256,
        'maxzoom': maxZoom,
      };
    } else if (state.basemap == BasemapMode.satellite &&
        offlineSources.basemap != null) {
      sources[offlineBasemapSourceId] = {
        'type': 'raster',
        'url': offlineSources.basemap!.uri,
        'tileSize': 256,
      };
    }

    final layers = <Map<String, Object?>>[
      // 1. Basemap Group (strictly separated from GMW overlays)
      if (useProtomapsVector)
        ...protomapsLayers
      else ...[
        {
          'id': 'basemap-background',
          'type': 'background',
          'paint': {'background-color': bgColor},
        },
        {
          'id': 'basemap-land-fill',
          'type': 'fill',
          'source': basemapSourceId,
          'filter': [
            '==',
            ['get', 'kind'],
            'land',
          ],
          'paint': {'fill-color': landColor},
        },
        {
          'id': 'basemap-land-outline',
          'type': 'line',
          'source': basemapSourceId,
          'filter': [
            '==',
            ['get', 'kind'],
            'land',
          ],
          'paint': {'line-color': landOutlineColor, 'line-width': 1.2},
        },
        {
          'id': 'basemap-water-fill',
          'type': 'fill',
          'source': basemapSourceId,
          'filter': [
            '==',
            ['get', 'kind'],
            'water',
          ],
          'paint': {'fill-color': waterColor},
        },
        if (sources.containsKey(onlineBasemapSourceId))
          {
            'id': onlineBasemapLayerId,
            'type': 'raster',
            'source': onlineBasemapSourceId,
            'paint': {'raster-opacity': 1.0},
          }
        else if (sources.containsKey(offlineBasemapSourceId))
          {
            'id': offlineBasemapLayerId,
            'type': 'raster',
            'source': offlineBasemapSourceId,
            'paint': {'raster-opacity': 1.0},
          },
      ],
    ];

    // 2. GMW Data Overlays (bottom-to-top = reverse of UI layer order)
    for (final layerId in state.layerOrder.reversed) {
      final config = state.layer(layerId);
      final visibility = (config.enabled && !animation.isActive)
          ? 'visible'
          : 'none';

      switch (layerId) {
        case GmwLayerId.mangroveExtent:
          if (extentSrc.isRasterPmTiles) {
            layers.add(
              _rasterLayer(
                id: extentFillLayerId,
                sourceId: extentSourceId,
                visibility: visibility,
                opacity: config.opacity,
              ),
            );
          } else {
            final fillLayer = <String, Object?>{
              'id': extentFillLayerId,
              'type': 'fill',
              'source': extentSourceId,
              'layout': {'visibility': visibility},
              'paint': {
                'fill-color': '#006A65',
                'fill-opacity': _roundOpacity(config.opacity),
              },
            };
            final outlineLayer = <String, Object?>{
              'id': extentOutlineLayerId,
              'type': 'line',
              'source': extentSourceId,
              'layout': {'visibility': visibility},
              'paint': {
                'line-color': '#006A65',
                'line-width': 1.8,
                'line-opacity': _roundOpacity(config.opacity),
              },
            };
            if (extentSrc.isVectorPmTiles) {
              fillLayer['source-layer'] = extentSrc.sourceLayer;
              outlineLayer['source-layer'] = extentSrc.sourceLayer;
            }
            layers.addAll([fillLayer, outlineLayer]);
          }

        case GmwLayerId.mangroveExtent2020:
          if (extent2020Src.isRasterPmTiles) {
            layers.add(
              _rasterLayer(
                id: extent2020FillLayerId,
                sourceId: extent2020SourceId,
                visibility: visibility,
                opacity: config.opacity,
              ),
            );
          } else {
            final srcId = extent2020Src.isPmTiles
                ? extent2020SourceId
                : extentSourceId;
            final fillLayer = <String, Object?>{
              'id': extent2020FillLayerId,
              'type': 'fill',
              'source': srcId,
              'layout': {'visibility': visibility},
              'paint': {
                'fill-color': '#00C5BD',
                'fill-opacity': _roundOpacity(config.opacity),
              },
            };
            final outlineLayer = <String, Object?>{
              'id': extent2020OutlineLayerId,
              'type': 'line',
              'source': srcId,
              'layout': {'visibility': visibility},
              'paint': {
                'line-color': '#006A65',
                'line-width': 2.2,
                'line-opacity': _roundOpacity(config.opacity),
              },
            };
            if (extent2020Src.isVectorPmTiles) {
              fillLayer['source-layer'] = extent2020Src.sourceLayer;
              outlineLayer['source-layer'] = extent2020Src.sourceLayer;
            } else if (!extent2020Src.isPmTiles && extentSrc.isVectorPmTiles) {
              fillLayer['source-layer'] = extentSrc.sourceLayer;
              outlineLayer['source-layer'] = extentSrc.sourceLayer;
            }
            layers.addAll([fillLayer, outlineLayer]);
          }

        case GmwLayerId.mangroveChange:
          if (changeSrc.isRasterPmTiles) {
            layers.add(
              _rasterLayer(
                id: changeFillLayerId,
                sourceId: changeSourceId,
                visibility: visibility,
                opacity: config.opacity,
              ),
            );
          } else if (changeSrc.isVectorPmTiles) {
            final startYear =
                int.tryParse(config.primaryPeriodValue ?? '') ?? 1985;
            final endYear =
                int.tryParse(config.secondaryPeriodValue ?? '') ?? 2025;
            layers.add({
              'id': changeFillLayerId,
              'type': 'fill',
              'source': changeSourceId,
              'source-layer': changeSrc.sourceLayer,
              'layout': {'visibility': visibility},
              'filter': buildStaticChangeFilter(
                startYear: startYear,
                endYear: endYear,
              ),
              'paint': {
                'fill-color': buildStaticChangeColorExpression(
                  startYear: startYear,
                  endYear: endYear,
                ),
                'fill-opacity': _roundOpacity(config.opacity),
              },
            });
          } else {
            layers.add({
              'id': changeFillLayerId,
              'type': 'fill',
              'source': changeSourceId,
              'layout': {'visibility': visibility},
              'paint': {
                'fill-color': [
                  'match',
                  ['get', 'change_type'],
                  'gain',
                  '#A6CB10',
                  'loss',
                  '#EB6240',
                  '#A6CB10',
                ],
                'fill-opacity': _roundOpacity(config.opacity),
              },
            });
          }

        case GmwLayerId.deforestationAlerts:
          final alertsPaint = alertsSrc.isVectorPmTiles
              ? <String, Object?>{
                  'circle-radius': [
                    'interpolate',
                    ['linear'],
                    ['zoom'],
                    0,
                    1.5,
                    4,
                    2.5,
                    8,
                    3.5,
                    12,
                    5.0,
                    14,
                    6.5,
                  ],
                  'circle-color': [
                    'step',
                    ['get', 'months_since_alert'],
                    '#C62AD6',
                    3,
                    '#DC3982',
                    6,
                    '#ED4F3F',
                    12,
                    '#F78E1C',
                    25,
                    '#FFC201',
                  ],
                  'circle-stroke-color': '#FFFFFF',
                  'circle-stroke-width': [
                    'interpolate',
                    ['linear'],
                    ['zoom'],
                    6,
                    0.0,
                    10,
                    0.5,
                    14,
                    1.0,
                  ],
                  'circle-opacity': _roundOpacity(config.opacity),
                  'circle-stroke-opacity': _roundOpacity(config.opacity),
                }
              : <String, Object?>{
                  'circle-radius': 8.0,
                  'circle-color': [
                    'match',
                    ['get', 'age_bucket'],
                    '>24m',
                    '#F5C400',
                    '12-24',
                    '#D97706',
                    '6-12',
                    '#EA580C',
                    '3-6m',
                    '#DC2626',
                    '<3m',
                    '#A21CAF',
                    '#DC2626',
                  ],
                  'circle-stroke-color': '#FFFFFF',
                  'circle-stroke-width': 2.0,
                  'circle-opacity': _roundOpacity(config.opacity),
                  'circle-stroke-opacity': _roundOpacity(config.opacity),
                };
          final alertsLayer = <String, Object?>{
            'id': alertsCircleLayerId,
            'type': 'circle',
            'source': alertsSourceId,
            'layout': {'visibility': visibility},
            'paint': alertsPaint,
          };
          if (alertsSrc.isVectorPmTiles) {
            alertsLayer['source-layer'] = alertsSrc.sourceLayer;
            final alertsFilter = buildAlertsDateFilter(
              portolanCatalog: portolanCatalog,
              startLabel: config.primaryPeriodValue,
              endLabel: config.secondaryPeriodValue,
            );
            if (alertsFilter != null) {
              alertsLayer['filter'] = alertsFilter;
            }
          }
          layers.add(alertsLayer);

        case GmwLayerId.monthlyMosaics:
          if (mosaicsSrc.isRasterPmTiles || planetMosaicTileUrl != null) {
            layers.add(
              _rasterLayer(
                id: mosaicsOverlayLayerId,
                sourceId: mosaicsSourceId,
                visibility: visibility,
                opacity: config.opacity,
              ),
            );
          }

        case GmwLayerId.tidalMarshes:
          if (tidalMarshesSrc.isPmTiles) {
            layers.add(
              _rasterLayer(
                id: tidalMarshesLayerId,
                sourceId: tidalMarshesSourceId,
                visibility: visibility,
                opacity: config.opacity,
                resampling: 'nearest',
                // Shift paletted marsh green (#6AA84F) to Warm Sand (#C8A96A)
                // so tidal marshes are visually distinct from mangrove teal layers.
                hueRotate: 304.0,
                saturation: 0.0,
                brightnessMin: 0.2,
                brightnessMax: 1.0,
              ),
            );
          }

        case GmwLayerId.sentinel2Cloudless:
          if (sources.containsKey(sentinel2SourceId)) {
            layers.add(
              _rasterLayer(
                id: sentinel2OverlayLayerId,
                sourceId: sentinel2SourceId,
                visibility: visibility,
                opacity: config.opacity,
              ),
            );
          }
      }
    }

    // 2b. Change Since <startYear> GPU Animation Layers (spatially disjoint)
    if (sources.containsKey(stableSourceId) && stableSourceLayer != null) {
      layers.add({
        'id': animStableFillLayerId,
        'type': 'fill',
        'source': stableSourceId,
        'source-layer': stableSourceLayer,
        'layout': {'visibility': animation.isActive ? 'visible' : 'none'},
        'paint': {'fill-color': '#006A65', 'fill-opacity': 0.95},
      });
    }
    if (changeSrc.isVectorPmTiles) {
      layers.add({
        'id': animChangeFillLayerId,
        'type': 'fill',
        'source': changeSourceId,
        'source-layer': changeSrc.sourceLayer,
        'layout': {'visibility': animation.isActive ? 'visible' : 'none'},
        'filter': buildChangeAnimationFilter(
          startYear: animation.startYear,
          currentYear: animation.currentYear,
        ),
        'paint': {
          'fill-color': buildChangeAnimationColorExpression(
            startYear: animation.startYear,
            currentYear: animation.currentYear,
          ),
          'fill-color-transition': {'duration': 0},
          'fill-opacity': 0.95,
        },
      });
    }

    // 2c. Active Custom Area Boundary & Live Drawing Overlays
    layers.addAll([
      {
        'id': 'gmw-custom-area-fill',
        'type': 'fill',
        'source': customAreaSourceId,
        'paint': {'fill-color': '#00C5BD', 'fill-opacity': 0.08},
      },
      {
        'id': 'gmw-custom-area-outline-halo',
        'type': 'line',
        'source': customAreaSourceId,
        'paint': {
          'line-color': '#FFFFFF',
          'line-width': 4.5,
          'line-opacity': 0.85,
        },
      },
      {
        'id': 'gmw-custom-area-outline',
        'type': 'line',
        'source': customAreaSourceId,
        'paint': {'line-color': '#00C5BD', 'line-width': 2.5},
      },
      {
        'id': 'gmw-custom-draw-fill',
        'type': 'fill',
        'source': customDrawSourceId,
        'filter': [
          '==',
          ['geometry-type'],
          'Polygon',
        ],
        'paint': {'fill-color': '#00C5BD', 'fill-opacity': 0.2},
      },
      {
        'id': 'gmw-custom-draw-outline',
        'type': 'line',
        'source': customDrawSourceId,
        'filter': [
          'in',
          ['geometry-type'],
          [
            'literal',
            ['LineString', 'Polygon'],
          ],
        ],
        'paint': {
          'line-color': '#006A65',
          'line-width': 2.5,
          'line-dasharray': [2, 1.5],
        },
      },
      {
        'id': 'gmw-custom-draw-vertices',
        'type': 'circle',
        'source': customDrawSourceId,
        'filter': [
          '==',
          ['geometry-type'],
          'Point',
        ],
        'paint': {
          'circle-radius': 5.5,
          'circle-color': '#FFFFFF',
          'circle-stroke-color': '#006A65',
          'circle-stroke-width': 2.5,
        },
      },
    ]);

    // 3. GPS User Location Puck (always on top)
    layers.addAll([
      {
        'id': 'gmw-user-halo',
        'type': 'circle',
        'source': userLocationSourceId,
        'paint': {
          'circle-radius': 18.0,
          'circle-color': '#006A65',
          'circle-opacity': 0.24,
        },
      },
      {
        'id': 'gmw-user-puck',
        'type': 'circle',
        'source': userLocationSourceId,
        'paint': {
          'circle-radius': 7.0,
          'circle-color': '#006A65',
          'circle-stroke-color': '#FFFFFF',
          'circle-stroke-width': 3.0,
        },
      },
    ]);

    final styleDocument = <String, Object?>{
      'version': 8,
      'name': 'Global Mangrove Watch Offline Field Style',
      'glyphs': ?protomapsGlyphs,
      'sprite': ?protomapsSprite,
      'sources': sources,
      'layers': layers,
    };

    return jsonEncode(styleDocument);
  }

  static Map<String, Object?> _rasterLayer({
    required String id,
    required String sourceId,
    required String visibility,
    required double opacity,
    String? resampling,
    double? hueRotate,
    double? saturation,
    double? brightnessMin,
    double? brightnessMax,
  }) {
    return {
      'id': id,
      'type': 'raster',
      'source': sourceId,
      'layout': {'visibility': visibility},
      'paint': {
        'raster-opacity': _roundOpacity(opacity),
        'raster-resampling': ?resampling,
        'raster-hue-rotate': ?hueRotate,
        'raster-saturation': ?saturation,
        'raster-brightness-min': ?brightnessMin,
        'raster-brightness-max': ?brightnessMax,
      },
    };
  }

  static double _roundOpacity(double value) =>
      double.parse(value.clamp(0.0, 1.0).toStringAsFixed(3));

  static Map<String, Object?> buildCustomAreaFeatureCollection(
    GeoMultiPolygon? geometry,
  ) {
    if (geometry == null || geometry.isEmpty) {
      return const {'type': 'FeatureCollection', 'features': <Object?>[]};
    }
    return geometry.toFeatureCollection();
  }

  static Map<String, Object?> buildCustomDrawFeatureCollection(
    CustomAreaDrawState drawState,
  ) {
    if (!drawState.isDrawing) {
      return const {'type': 'FeatureCollection', 'features': <Object?>[]};
    }
    final features = <Map<String, Object?>>[];
    final geom = drawState.buildGeometry();
    if (geom != null && geom.isNotEmpty) {
      final fc = geom.toFeatureCollection();
      final fList = fc['features'] as List<Object?>;
      for (final f in fList) {
        if (f is Map<String, Object?>) features.add(f);
      }
    }

    if (drawState.mode == CustomAreaDrawMode.polygon) {
      final verts = drawState.vertices;
      if (verts.length == 2) {
        features.add({
          'type': 'Feature',
          'properties': const <String, Object?>{},
          'geometry': {
            'type': 'LineString',
            'coordinates': [
              for (final v in verts) [v.lon, v.lat],
            ],
          },
        });
      }
      for (final v in verts) {
        features.add({
          'type': 'Feature',
          'properties': const <String, Object?>{},
          'geometry': {
            'type': 'Point',
            'coordinates': [v.lon, v.lat],
          },
        });
      }
    } else if (drawState.mode == CustomAreaDrawMode.bbox) {
      if (drawState.bboxCorner1 != null) {
        features.add({
          'type': 'Feature',
          'properties': const <String, Object?>{},
          'geometry': {
            'type': 'Point',
            'coordinates': [
              drawState.bboxCorner1!.lon,
              drawState.bboxCorner1!.lat,
            ],
          },
        });
      }
      if (drawState.bboxCorner2 != null) {
        features.add({
          'type': 'Feature',
          'properties': const <String, Object?>{},
          'geometry': {
            'type': 'Point',
            'coordinates': [
              drawState.bboxCorner2!.lon,
              drawState.bboxCorner2!.lat,
            ],
          },
        });
      }
    }

    return {'type': 'FeatureCollection', 'features': features};
  }

  static Map<String, Object?> buildUserLocationFeatureCollection({
    double? lon,
    double? lat,
  }) {
    if (lon == null || lat == null) {
      return const {'type': 'FeatureCollection', 'features': <Object?>[]};
    }
    return {
      'type': 'FeatureCollection',
      'features': [
        {
          'type': 'Feature',
          'properties': const <String, Object?>{},
          'geometry': {
            'type': 'Point',
            'coordinates': [lon, lat],
          },
        },
      ],
    };
  }
}

class _ParsedProtomapsStyle {
  const _ParsedProtomapsStyle({
    required this.layers,
    required this.glyphs,
    required this.sprite,
  });

  final List<Map<String, Object?>> layers;
  final String? glyphs;
  final String? sprite;
}

class _ResolvedSource {
  const _ResolvedSource({
    this.pmtilesUri,
    this.tileType = PortolanTileType.vector,
    this.sourceLayer,
  });

  final String? pmtilesUri;
  final PortolanTileType tileType;
  final String? sourceLayer;

  bool get isPmTiles => pmtilesUri != null;
  bool get isRasterPmTiles => isPmTiles && tileType == PortolanTileType.raster;
  bool get isVectorPmTiles => isPmTiles && tileType == PortolanTileType.vector;

  Map<String, Object?> toMapLibreSource() {
    if (tileType == PortolanTileType.raster) {
      return {'type': 'raster', 'url': pmtilesUri, 'tileSize': 256};
    }
    return {'type': 'vector', 'url': pmtilesUri};
  }
}
