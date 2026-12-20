import 'dart:convert';
import 'dart:math' as math;

import 'package:gmw_mobile/core/config/basemap_config.dart';
import 'package:gmw_mobile/core/connectivity/connectivity_service.dart';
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
  static const String age2025SourceId = 'gmw_age_2025';
  static const String yearsSinceLossSourceId = 'gmw_years_since_loss';
  static const String alertsSourceId = 'gmw_alerts';
  static const String mosaicsSourceId = 'gmw_mosaics';
  static const String tidalMarshesSourceId = 'gmw_tidal_marshes';
  static const String userLocationSourceId = 'gmw_user_location';

  static const String extentFillLayerId = 'gmw-extent-fill';
  static const String extentOutlineLayerId = 'gmw-extent-outline';
  static const String extent2020FillLayerId = 'gmw-extent-2020-fill';
  static const String extent2020OutlineLayerId = 'gmw-extent-2020-outline';
  static const String changeFillLayerId = 'gmw-change-fill';
  static const String age2025FillLayerId = 'gmw-age-2025-fill';
  static const String yearsSinceLossFillLayerId = 'gmw-years-since-loss-fill';
  static const String alertsCircleLayerId = 'gmw-alerts-circle';
  static const String mosaicsOverlayLayerId = 'gmw-mosaics-overlay';
  static const String tidalMarshesLayerId = 'gmw-tidal-marshes-raster';
  static const String animStableFillLayerId = 'gmw-anim-stable-fill';
  static const String animChangeFillLayerId = 'gmw-anim-change-fill';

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
    final age2025Src = resolveSource(GmwLayerId.mangroveAge2025);
    final yearsLossSrc = resolveSource(GmwLayerId.yearsSinceLoss);
    final alertsSrc = resolveSource(GmwLayerId.deforestationAlerts);
    final mosaicsSrc = resolveSource(GmwLayerId.monthlyMosaics);
    final tidalMarshesSrc = resolveSource(GmwLayerId.tidalMarshes);

    final sources = <String, Object?>{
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
        'data': _buildUserLocationFeatureCollection(
          lon: state.userLon,
          lat: state.userLat,
        ),
      },
    };

    if (extent2020Src.isPmTiles) {
      sources[extent2020SourceId] = extent2020Src.toMapLibreSource();
    }
    if (age2025Src.isPmTiles) {
      sources[age2025SourceId] = age2025Src.toMapLibreSource();
    }
    if (yearsLossSrc.isPmTiles) {
      sources[yearsSinceLossSourceId] = yearsLossSrc.toMapLibreSource();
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
    // Resolve Protomaps vector basemap (white/black) for Light & Dark modes.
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

    String? protomapsGlyphs;
    String? protomapsSprite;
    List<Map<String, Object?>>? protomapsLayers;
    if (rawProtomapsStyleJson != null && protomapsPmTilesUri != null) {
      try {
        final decodedStyle =
            jsonDecode(rawProtomapsStyleJson) as Map<String, Object?>;
        final rawLayers = decodedStyle['layers'];
        if (rawLayers is List<Object?> && rawLayers.isNotEmpty) {
          protomapsLayers = rawLayers.whereType<Map<String, Object?>>().toList(
            growable: false,
          );
          protomapsGlyphs = decodedStyle['glyphs'] as String?;
          protomapsSprite = decodedStyle['sprite'] as String?;
        }
      } catch (_) {
        // Fall back cleanly if style JSON is malformed.
      }
    }
    final useProtomapsVector = protomapsLayers != null;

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
                'fill-color': '#00C5BD',
                'fill-opacity': _roundOpacity(config.opacity),
              },
            };
            final outlineLayer = <String, Object?>{
              'id': extentOutlineLayerId,
              'type': 'line',
              'source': extentSourceId,
              'layout': {'visibility': visibility},
              'paint': {
                'line-color': '#00C5BD',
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
                (int.tryParse(config.primaryPeriodValue ?? '') ?? 2015).clamp(
                  1985,
                  2024,
                );
            final endYear =
                (int.tryParse(config.secondaryPeriodValue ?? '') ?? 2025).clamp(
                  startYear + 1,
                  2025,
                );
            final startIdx = startYear - 1985;
            final endIdx = endYear - 1985;
            final startSlice = <Object?>[
              'slice',
              ['get', 'm'],
              startIdx,
              startIdx + 1,
            ];
            final endSlice = <Object?>[
              'slice',
              ['get', 'm'],
              endIdx,
              endIdx + 1,
            ];
            layers.add({
              'id': changeFillLayerId,
              'type': 'fill',
              'source': changeSourceId,
              'source-layer': changeSrc.sourceLayer,
              'layout': {'visibility': visibility},
              'filter': ['!=', startSlice, endSlice],
              'paint': {
                'fill-color': [
                  'case',
                  [
                    'all',
                    ['==', startSlice, '0'],
                    ['==', endSlice, '1'],
                  ],
                  '#A6CB10',
                  '#EB6240',
                ],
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

        case GmwLayerId.mangroveAge2025:
          if (age2025Src.isRasterPmTiles) {
            layers.add(
              _rasterLayer(
                id: age2025FillLayerId,
                sourceId: age2025SourceId,
                visibility: visibility,
                opacity: config.opacity,
                resampling: 'nearest',
              ),
            );
          } else {
            final srcId = age2025Src.isPmTiles
                ? age2025SourceId
                : extentSourceId;
            final ageLayer = <String, Object?>{
              'id': age2025FillLayerId,
              'type': 'fill',
              'source': srcId,
              'layout': {'visibility': visibility},
              'paint': {
                'fill-color': [
                  'match',
                  ['get', 'sector'],
                  'west_north',
                  '#006A65',
                  'west_south',
                  '#00857F',
                  'central_west',
                  '#679C42',
                  'central_east',
                  '#92B538',
                  'east_fringe',
                  '#D6E029',
                  '#679C42',
                ],
                'fill-opacity': _roundOpacity(config.opacity),
              },
            };
            if (age2025Src.isVectorPmTiles) {
              ageLayer['source-layer'] = age2025Src.sourceLayer;
            } else if (!age2025Src.isPmTiles && extentSrc.isVectorPmTiles) {
              ageLayer['source-layer'] = extentSrc.sourceLayer;
            }
            layers.add(ageLayer);
          }

        case GmwLayerId.yearsSinceLoss:
          if (yearsLossSrc.isRasterPmTiles) {
            layers.add(
              _rasterLayer(
                id: yearsSinceLossFillLayerId,
                sourceId: yearsSinceLossSourceId,
                visibility: visibility,
                opacity: config.opacity,
                resampling: 'nearest',
              ),
            );
          } else {
            final srcId = yearsLossSrc.isPmTiles
                ? yearsSinceLossSourceId
                : changeSourceId;
            final lossLayer = <String, Object?>{
              'id': yearsSinceLossFillLayerId,
              'type': 'fill',
              'source': srcId,
              'filter': [
                '==',
                ['get', 'change_type'],
                'loss',
              ],
              'layout': {'visibility': visibility},
              'paint': {
                'fill-color': '#EA580C',
                'fill-opacity': _roundOpacity(config.opacity),
              },
            };
            if (yearsLossSrc.isVectorPmTiles) {
              lossLayer['source-layer'] = yearsLossSrc.sourceLayer;
            } else if (!yearsLossSrc.isPmTiles && changeSrc.isVectorPmTiles) {
              lossLayer['source-layer'] = changeSrc.sourceLayer;
            }
            layers.add(lossLayer);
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
            final alertsAsset =
                portolanCatalog?.layers[GmwLayerId.deforestationAlerts];
            final dataMin =
                MonthYear.tryParseIso(alertsAsset?.temporalStart) ??
                const MonthYear(2020, 1);
            final dataMax =
                MonthYear.tryParseIso(alertsAsset?.temporalEnd) ??
                const MonthYear(2026, 10);
            final selectedStart = MonthYear.tryParseLabel(
              config.primaryPeriodValue,
            );
            final selectedEnd = MonthYear.tryParseLabel(
              config.secondaryPeriodValue,
            );
            if (selectedStart != null &&
                selectedEnd != null &&
                (selectedStart.compareTo(dataMin) > 0 ||
                    selectedEnd.compareTo(dataMax) < 0)) {
              final minMonthsAgo = math.max(
                0,
                dataMax.monthsBetween(selectedEnd),
              );
              final maxMonthsAgo = math.max(
                minMonthsAgo,
                dataMax.monthsBetween(selectedStart),
              );
              alertsLayer['filter'] = [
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
                // Shift paletted marsh green (#6AA84F) to Ocean Blue (#12689B)
                // so tidal marshes are visually distinct from mangrove layers.
                hueRotate: 120.0,
                saturation: 0.35,
                brightnessMax: 0.85,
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
        'raster-brightness-max': ?brightnessMax,
      },
    };
  }

  static double _roundOpacity(double value) =>
      double.parse(value.clamp(0.0, 1.0).toStringAsFixed(3));

  static Map<String, Object?> _buildUserLocationFeatureCollection({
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
