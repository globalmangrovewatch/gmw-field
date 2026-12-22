import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:gmw_mobile/core/storage/app_text_store.dart';
import 'package:gmw_mobile/features/map/models/map_layer_state.dart';
import 'package:gmw_mobile/features/portolan/models/portolan_catalog.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

/// Discovers and caches Portolan SDI v0.3.0 STAC catalogs (`catalog.json` →
/// child collections/items → global vector/raster `.pmtiles` & `gmw_stats.sqlite`).
class PortolanCatalogService {
  PortolanCatalogService({
    http.Client? httpClient,
    AssetBundle? assetBundle,
    DocumentsDirectoryProvider? documentsDirectoryProvider,
    this.defaultCatalogUrl,
  }) : _httpClient = httpClient ?? http.Client(),
       _ownsHttpClient = httpClient == null,
       _assetBundle = assetBundle ?? rootBundle,
       _store = AppTextStore(
         documentsDirectoryProvider: documentsDirectoryProvider,
       );

  static const String defaultProductionCatalogUrl =
      'https://gmw-portolan-sdi.s3.us-west-2.amazonaws.com/PortolanData/catalog.json';
  static const String compileTimeCatalogUrl = String.fromEnvironment(
    'PORTOLAN_CATALOG_URL',
  );
  static const String bundledCatalogAsset =
      'assets/sample_data/portolan/catalog.json';
  static const String _configFileName = 'portolan_config.json';
  static const String _cacheFileName = 'portolan_catalog_cache.json';

  final http.Client _httpClient;
  final bool _ownsHttpClient;
  final AssetBundle _assetBundle;
  final AppTextStore _store;
  final String? defaultCatalogUrl;

  static final RegExp _nonAlphaNum = RegExp(r'[^a-z0-9]');

  void close() {
    if (_ownsHttpClient) {
      _httpClient.close();
    }
  }

  Future<String?> getSavedCatalogUrl() async {
    try {
      final raw = await _store.read(_configFileName);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as Map<String, Object?>;
        final saved = (decoded['catalogUrl'] as String?)?.trim();
        if (saved != null && saved.isNotEmpty) return saved;
        return null;
      }
    } catch (_) {
      // Fall through to compile-time or default production URL.
    }
    if (compileTimeCatalogUrl.isNotEmpty) return compileTimeCatalogUrl;
    return defaultCatalogUrl;
  }

  Future<void> saveCatalogUrl(String? url) async {
    final normalized = url?.trim();
    await _store.write(
      _configFileName,
      jsonEncode({
        'catalogUrl': (normalized == null || normalized.isEmpty)
            ? null
            : normalized,
      }),
    );
  }

  /// Loads the active Portolan v0.3.0 catalog (remote S3 if configured & online,
  /// falling back to the cached remote catalog or bundled local fixture offline).
  Future<PortolanCatalog> loadCatalog({String? overrideUrl}) async {
    final targetUrl = (overrideUrl ?? await getSavedCatalogUrl())?.trim();

    if (targetUrl != null && targetUrl.isNotEmpty) {
      try {
        final remoteCatalog = await _fetchRemoteCatalog(Uri.parse(targetUrl));
        await _saveCatalogCache(remoteCatalog);
        return remoteCatalog;
      } catch (_) {
        final cached = await _loadCatalogCache(expectedUrl: targetUrl);
        if (cached != null) return cached;
      }
    }

    return _loadBundledFixtureCatalog();
  }

  Future<PortolanCatalog> _fetchRemoteCatalog(Uri catalogUri) async {
    final rootJson = await _fetchJson(catalogUri);
    final layers = <GmwLayerId, PortolanLayerAsset>{};
    PortolanStatsAsset? statsAsset;
    PortolanBasemapAsset? basemapAsset;
    PortolanStableMangrovesAsset? stableMangrovesAsset;

    final portolanVersion = _extractPortolanVersion(rootJson);
    final title =
        rootJson['title'] as String? ?? 'Global Mangrove Watch — Portolan SDI';
    final updatedAt = rootJson['updated'] as String? ?? '';

    // Inspect root assets if present, plus child collections / items.
    _extractAssetsFromStacObject(
      stacObj: rootJson,
      baseUri: catalogUri,
      layersOut: layers,
      onStatsFound: (stats) => statsAsset ??= stats,
    );

    final childUris = <Uri>[
      for (final link
          in (rootJson['links'] as List<Object?>? ?? const [])
              .whereType<Map<String, Object?>>())
        if (link['href'] is String &&
            (link['rel'] == 'child' || link['rel'] == 'item'))
          catalogUri.resolve(link['href']! as String),
    ];

    final childResults = await Future.wait(
      childUris.map(_crawlChildCollection),
    );
    for (final result in childResults) {
      if (result == null) continue;
      basemapAsset ??= result.basemapAsset;
      stableMangrovesAsset ??= result.stableMangrovesAsset;
      statsAsset ??= result.statsAsset;
      layers.addAll(result.layers);
    }

    return PortolanCatalog(
      catalogUrl: catalogUri.toString(),
      title: title,
      portolanVersion: portolanVersion,
      updatedAt: updatedAt,
      layers: layers,
      statsAsset: statsAsset,
      basemapAsset: basemapAsset,
      stableMangrovesAsset: stableMangrovesAsset,
    );
  }

  Future<_ChildCrawlResult?> _crawlChildCollection(Uri childUri) async {
    try {
      final childJson = await _fetchJson(childUri);
      final discoveredBasemap = _extractProtomapsBasemap(
        stacObj: childJson,
        baseUri: childUri,
      );
      if (discoveredBasemap != null) {
        return _ChildCrawlResult(basemapAsset: discoveredBasemap);
      }
      final discoveredStyle = await _discoverStyleMetadata(
        stacObj: childJson,
        baseUri: childUri,
      );
      final discoveredStable = _extractStableMangrovesAsset(
        stacObj: childJson,
        baseUri: childUri,
        discoveredStyle: discoveredStyle,
      );
      if (discoveredStable != null) {
        return _ChildCrawlResult(stableMangrovesAsset: discoveredStable);
      }

      final childLayers = <GmwLayerId, PortolanLayerAsset>{};
      PortolanStatsAsset? childStats;
      final childLinks = (childJson['links'] as List<Object?>? ?? const [])
          .whereType<Map<String, Object?>>()
          .toList();

      _extractAssetsFromStacObject(
        stacObj: childJson,
        baseUri: childUri,
        layersOut: childLayers,
        onStatsFound: (stats) => childStats ??= stats,
        discoveredStyle: discoveredStyle,
        childLinks: childLinks,
      );
      final collectionProducedPmTiles = childLayers.isNotEmpty;

      // Only crawl item links if the collection itself didn't already expose
      // a PMTiles visual asset, and cap at 10 items so we never crawl COG grids.
      if (!collectionProducedPmTiles) {
        final itemUris = <Uri>[
          for (final itemLink in childLinks)
            if (itemLink['rel'] == 'item' && itemLink['href'] is String)
              childUri.resolve(itemLink['href']! as String),
        ];
        if (itemUris.isNotEmpty && itemUris.length <= 10) {
          final itemJsons = await Future.wait(
            itemUris.map((itemUri) async {
              try {
                return (uri: itemUri, json: await _fetchJson(itemUri));
              } catch (_) {
                return null;
              }
            }),
          );
          for (final fetched in itemJsons) {
            if (fetched == null) continue;
            _extractAssetsFromStacObject(
              stacObj: fetched.json,
              baseUri: fetched.uri,
              fallbackCollectionId: childJson['id'] as String?,
              layersOut: childLayers,
              onStatsFound: (stats) => childStats ??= stats,
              discoveredStyle: discoveredStyle,
            );
          }
        }
      }

      return _ChildCrawlResult(layers: childLayers, statsAsset: childStats);
    } catch (_) {
      // Skip unreachable child collections gracefully.
      return null;
    }
  }

  PortolanBasemapAsset? _extractProtomapsBasemap({
    required Map<String, Object?> stacObj,
    required Uri baseUri,
  }) {
    final id = (stacObj['id'] as String? ?? '').toLowerCase();
    if (!id.contains('protomaps') && !id.contains('basemap')) {
      return null;
    }

    final links = (stacObj['links'] as List<Object?>? ?? const [])
        .whereType<Map<String, Object?>>();
    String? pmtilesUrl;
    String? whiteStyleUrl;
    String? blackStyleUrl;

    for (final link in links) {
      final rel = (link['rel'] as String? ?? '').toLowerCase();
      final href = link['href'] as String?;
      if (href == null || href.isEmpty) continue;
      final resolved = _resolveHref(href, baseUri);
      final title = (link['title'] as String? ?? '').toLowerCase();

      if (rel == 'pmtiles' || href.toLowerCase().endsWith('.pmtiles')) {
        pmtilesUrl ??= resolved;
      } else if (rel == 'style') {
        if (href.toLowerCase().contains('white') || title.contains('white')) {
          whiteStyleUrl ??= resolved;
        } else if (href.toLowerCase().contains('black') ||
            title.contains('black')) {
          blackStyleUrl ??= resolved;
        }
      }
    }

    if (pmtilesUrl == null) return null;
    return PortolanBasemapAsset(
      pmtilesUrl: pmtilesUrl,
      updatedAt: stacObj['updated'] as String? ?? '',
      whiteStyleUrl: whiteStyleUrl,
      blackStyleUrl: blackStyleUrl,
    );
  }

  PortolanStableMangrovesAsset? _extractStableMangrovesAsset({
    required Map<String, Object?> stacObj,
    required Uri baseUri,
    ({String? sourceLayer, String? pmtilesUrl, PortolanTileType? tileType})?
    discoveredStyle,
  }) {
    final objId = _normalizeKey(stacObj['id'] as String? ?? '');
    if (objId != 'gmwv4112stable' &&
        objId != 'stablemangroves' &&
        !objId.contains('gmwv4112stable')) {
      return null;
    }

    String? pmtilesUrl = discoveredStyle?.pmtilesUrl;
    if (pmtilesUrl == null || pmtilesUrl.isEmpty) {
      final assets = stacObj['assets'] as Map<String, Object?>?;
      if (assets != null) {
        for (final entry in assets.entries) {
          final asset = entry.value;
          if (asset is! Map<String, Object?>) continue;
          final href = asset['href'] as String?;
          if (href == null || href.isEmpty) continue;
          final mediaType = (asset['type'] as String? ?? '').toLowerCase();
          if (href.toLowerCase().endsWith('.pmtiles') ||
              mediaType.contains('pmtiles')) {
            pmtilesUrl = _resolveHref(href, baseUri);
            break;
          }
        }
      }
    }
    if (pmtilesUrl == null || pmtilesUrl.isEmpty) return null;

    final sourceLayer =
        discoveredStyle?.sourceLayer ??
        _inferSourceLayerStem(pmtilesUrl) ??
        'gmw_v4112_stable';
    final updatedAt =
        stacObj['updated'] as String? ??
        (stacObj['properties'] as Map<String, Object?>?)?['datetime']
            as String? ??
        '';
    return PortolanStableMangrovesAsset(
      pmtilesUrl: pmtilesUrl,
      sourceLayer: sourceLayer,
      updatedAt: updatedAt,
    );
  }

  String _extractPortolanVersion(Map<String, Object?> rootJson) {
    final explicit = rootJson['portolan:version'] as String?;
    if (explicit != null && explicit.isNotEmpty) return explicit;
    final extensions =
        (rootJson['stac_extensions'] as List<Object?>? ?? const [])
            .whereType<String>();
    final pattern = RegExp(r'portolan/v([0-9.]+)');
    for (final ext in extensions) {
      final match = pattern.firstMatch(ext);
      if (match != null) return match.group(1)!;
    }
    return '0.3.0';
  }

  Future<
    ({String? sourceLayer, String? pmtilesUrl, PortolanTileType? tileType})
  >
  _discoverStyleMetadata({
    required Map<String, Object?> stacObj,
    required Uri baseUri,
  }) async {
    final assets = stacObj['assets'] as Map<String, Object?>?;
    if (assets == null || assets.isEmpty) {
      return (sourceLayer: null, pmtilesUrl: null, tileType: null);
    }

    String? styleHref;
    for (final entry in assets.entries) {
      final asset = entry.value;
      if (asset is! Map<String, Object?>) continue;
      final href = asset['href'] as String?;
      if (href == null || href.isEmpty) continue;
      final mediaType = (asset['type'] as String? ?? '').toLowerCase();
      final roles = (asset['roles'] as List<Object?>? ?? const [])
          .whereType<String>()
          .map((r) => r.toLowerCase())
          .toSet();
      if (entry.key == 'style-default' ||
          mediaType.contains('mapbox.style') ||
          roles.contains('style')) {
        styleHref = href;
        break;
      }
    }
    if (styleHref == null) {
      return (sourceLayer: null, pmtilesUrl: null, tileType: null);
    }

    try {
      final styleUri = baseUri.resolve(styleHref);
      final styleJson = await _fetchJson(styleUri);

      String? discoveredSourceLayer;
      final layers = (styleJson['layers'] as List<Object?>? ?? const [])
          .whereType<Map<String, Object?>>();
      for (final layer in layers) {
        final sourceLayer = layer['source-layer'] as String?;
        if (sourceLayer != null && sourceLayer.isNotEmpty) {
          discoveredSourceLayer = sourceLayer;
          break;
        }
      }

      String? discoveredPmTilesUrl;
      PortolanTileType? discoveredTileType;
      final sources = styleJson['sources'];
      if (sources is Map<String, Object?>) {
        for (final value in sources.values) {
          if (value is! Map<String, Object?>) continue;
          final rawUrl = value['url'] as String?;
          if (rawUrl == null || rawUrl.isEmpty) continue;
          final isPmTiles =
              rawUrl.startsWith('pmtiles://') || rawUrl.endsWith('.pmtiles');
          if (!isPmTiles) continue;
          final stripped = rawUrl.startsWith('pmtiles://')
              ? rawUrl.substring('pmtiles://'.length)
              : rawUrl;
          discoveredPmTilesUrl = _resolveHref(stripped, styleUri);
          final sourceType = (value['type'] as String? ?? '').toLowerCase();
          if (sourceType == 'raster') {
            discoveredTileType = PortolanTileType.raster;
          } else if (sourceType == 'vector') {
            discoveredTileType = PortolanTileType.vector;
          }
          break;
        }
      }

      return (
        sourceLayer: discoveredSourceLayer,
        pmtilesUrl: discoveredPmTilesUrl,
        tileType: discoveredTileType,
      );
    } catch (_) {
      // Best-effort style inspection; fall back to direct assets or filename stem.
      return (sourceLayer: null, pmtilesUrl: null, tileType: null);
    }
  }

  Future<PortolanCatalog> _loadBundledFixtureCatalog() async {
    final rootText = await _assetBundle.loadString(bundledCatalogAsset);
    final rootJson = jsonDecode(rootText) as Map<String, Object?>;
    final layers = <GmwLayerId, PortolanLayerAsset>{};
    PortolanStatsAsset? statsAsset;

    final baseDir = p.posix.dirname(bundledCatalogAsset);
    final links = (rootJson['links'] as List<Object?>? ?? const [])
        .whereType<Map<String, Object?>>();

    for (final link in links) {
      final rel = link['rel'] as String?;
      final href = link['href'] as String?;
      if (href == null || rel != 'child') continue;

      final assetPath = p.posix.normalize(p.posix.join(baseDir, href));
      final childText = await _assetBundle.loadString(assetPath);
      final childJson = jsonDecode(childText) as Map<String, Object?>;
      _extractAssetsFromStacObject(
        stacObj: childJson,
        baseUri: null,
        layersOut: layers,
        onStatsFound: (stats) => statsAsset ??= stats,
      );
    }

    return PortolanCatalog(
      catalogUrl: null,
      title:
          rootJson['title'] as String? ??
          'Global Mangrove Watch — Portolan SDI (Local Fixture)',
      portolanVersion: rootJson['portolan:version'] as String? ?? '0.3.0',
      updatedAt: rootJson['updated'] as String? ?? '2026-12-12T00:00:00Z',
      layers: layers,
      statsAsset: statsAsset,
    );
  }

  void _extractAssetsFromStacObject({
    required Map<String, Object?> stacObj,
    required Uri? baseUri,
    required Map<GmwLayerId, PortolanLayerAsset> layersOut,
    required void Function(PortolanStatsAsset stats) onStatsFound,
    String? fallbackCollectionId,
    ({String? sourceLayer, String? pmtilesUrl, PortolanTileType? tileType})?
    discoveredStyle,
    List<Map<String, Object?>> childLinks = const [],
  }) {
    final assets = stacObj['assets'] as Map<String, Object?>?;
    if (assets == null || assets.isEmpty) return;

    final objId = stacObj['id'] as String? ?? fallbackCollectionId;
    final properties = stacObj['properties'] as Map<String, Object?>?;
    final objLayerHint =
        stacObj['gmw:layer_id'] as String? ??
        properties?['gmw:layer_id'] as String? ??
        objId;
    final objUpdated =
        stacObj['updated'] as String? ??
        properties?['updated'] as String? ??
        properties?['datetime'] as String? ??
        '';
    final isStatsCollection = (objId ?? '').toLowerCase().contains('stats');
    final (temporalStart, temporalEnd) = _extractTemporalBounds(stacObj);

    String? sqliteUrl;
    String? parquetUrl;
    String statsUpdated = objUpdated;
    var extractedPmTiles = false;

    for (final entry in assets.entries) {
      final asset = entry.value;
      if (asset is! Map<String, Object?>) continue;

      final href = asset['href'] as String?;
      if (href == null || href.isEmpty) continue;

      final mediaType = (asset['type'] as String? ?? '').toLowerCase();
      final roles = (asset['roles'] as List<Object?>? ?? const [])
          .whereType<String>()
          .map((r) => r.toLowerCase())
          .toSet();
      final resolvedHref = _resolveHref(href, baseUri);
      final assetUpdated = asset['updated'] as String? ?? objUpdated;

      // 1. SQLite or GeoParquet stats asset
      if (mediaType.contains('sqlite') ||
          href.endsWith('.sqlite') ||
          href.endsWith('.db') ||
          roles.contains('sqlite')) {
        sqliteUrl = resolvedHref;
        statsUpdated = assetUpdated;
        continue;
      }
      if ((mediaType.contains('parquet') || href.endsWith('.parquet')) &&
          (isStatsCollection || roles.contains('stats'))) {
        parquetUrl = resolvedHref;
        continue;
      }

      // 2. PMTiles visualization asset
      if (mediaType.contains('pmtiles') || href.endsWith('.pmtiles')) {
        final layerId = _resolveLayerId(
          asset['gmw:layer_id'] as String? ?? entry.key,
          fallbackHint: objLayerHint,
        );
        if (layerId == null) continue;

        final tileTypeStr = (asset['gmw:tile_type'] as String? ?? '')
            .toLowerCase();
        final tileType = switch (tileTypeStr) {
          'raster' => PortolanTileType.raster,
          'vector' => PortolanTileType.vector,
          _ => discoveredStyle?.tileType ?? defaultTileTypeFor(layerId),
        };

        final isRemoteHref =
            resolvedHref.startsWith('https://') ||
            resolvedHref.startsWith('http://');
        final stemFallback = _inferSourceLayerStem(resolvedHref);
        final resolvedSourceLayer =
            asset['gmw:source_layer'] as String? ??
            discoveredStyle?.sourceLayer ??
            stemFallback;

        final yearlyUrls = <int, String>{};
        final yearlyLayers = <int, String>{};
        if (isRemoteHref && childLinks.isNotEmpty) {
          final yearMatchInHref = RegExp(r'(19\d{2}|20\d{2})')
              .firstMatch(resolvedHref);
          final refYear = yearMatchInHref?.group(1);
          if (refYear != null) {
            final itemYearPattern = RegExp(r'year=(19\d{2}|20\d{2})');
            for (final link in childLinks) {
              if (link['rel'] != 'item') continue;
              final itemHref = link['href'] as String?;
              if (itemHref == null) continue;
              final m = itemYearPattern.firstMatch(itemHref);
              if (m == null) continue;
              final yrStr = m.group(1)!;
              final yr = int.parse(yrStr);
              yearlyUrls[yr] = resolvedHref.replaceAll(refYear, yrStr);
              if (resolvedSourceLayer != null) {
                yearlyLayers[yr] = resolvedSourceLayer.replaceAll(
                  refYear,
                  yrStr,
                );
              }
            }
          }
        }

        layersOut[layerId] = PortolanLayerAsset(
          layerId: layerId,
          title: asset['title'] as String? ?? entry.key,
          tileType: tileType,
          pmtilesUrl: isRemoteHref ? resolvedHref : null,
          sourceLayer: resolvedSourceLayer,
          updatedAt: assetUpdated,
          temporalStart: temporalStart,
          temporalEnd: temporalEnd,
          estimatedMbPerAoi:
              (asset['gmw:estimated_mb_per_aoi'] as num?)?.toInt() ?? 16,
          yearlyPmtilesUrls: yearlyUrls,
          yearlySourceLayers: yearlyLayers,
        );
        extractedPmTiles = true;
      }
    }

    // 3. Portolan v0.3.0 raster collections expose their PMTiles archive inside
    // `styles/default.json` rather than directly in `collection.json["assets"]`.
    final stylePmTilesUrl = discoveredStyle?.pmtilesUrl;
    if (!extractedPmTiles &&
        stylePmTilesUrl != null &&
        stylePmTilesUrl.isNotEmpty) {
      final layerId = _resolveLayerId(objLayerHint ?? '');
      if (layerId != null) {
        final isRemoteHref =
            stylePmTilesUrl.startsWith('https://') ||
            stylePmTilesUrl.startsWith('http://');
        layersOut[layerId] = PortolanLayerAsset(
          layerId: layerId,
          title: stacObj['title'] as String? ?? objId ?? layerId.name,
          tileType: discoveredStyle?.tileType ?? defaultTileTypeFor(layerId),
          pmtilesUrl: isRemoteHref ? stylePmTilesUrl : null,
          sourceLayer:
              discoveredStyle?.sourceLayer ??
              _inferSourceLayerStem(stylePmTilesUrl),
          updatedAt: objUpdated,
          temporalStart: temporalStart,
          temporalEnd: temporalEnd,
          estimatedMbPerAoi: 16,
        );
      }
    }

    if (sqliteUrl != null || parquetUrl != null) {
      onStatsFound(
        PortolanStatsAsset(
          sqliteUrl: sqliteUrl,
          parquetUrl: parquetUrl,
          updatedAt: statsUpdated,
        ),
      );
    }
  }

  (String?, String?) _extractTemporalBounds(Map<String, Object?> stacObj) {
    final extent = stacObj['extent'];
    if (extent is! Map<String, Object?>) return (null, null);
    final temporal = extent['temporal'];
    if (temporal is! Map<String, Object?>) return (null, null);
    final intervals = temporal['interval'];
    if (intervals is! List<Object?> || intervals.isEmpty) return (null, null);
    final first = intervals.first;
    if (first is! List<Object?> || first.length < 2) return (null, null);
    return (first[0] as String?, first[1] as String?);
  }

  String? _inferSourceLayerStem(String resolvedHref) {
    try {
      final path = Uri.parse(resolvedHref).path;
      final stem = p.posix.basenameWithoutExtension(path);
      return stem.isEmpty ? null : stem;
    } catch (_) {
      return null;
    }
  }

  String _resolveHref(String href, Uri? baseUri) {
    if (baseUri == null ||
        href.startsWith('http://') ||
        href.startsWith('https://') ||
        href.startsWith('local://')) {
      return href;
    }
    return baseUri.resolve(href).toString();
  }

  GmwLayerId? _resolveLayerId(String raw, {String? fallbackHint}) {
    final normalized = _normalizeKey(raw);
    final match = _layerAliases[normalized];
    if (match != null) return match;
    if (fallbackHint != null) {
      return _layerAliases[_normalizeKey(fallbackHint)];
    }
    return null;
  }

  String _normalizeKey(String input) =>
      input.toLowerCase().replaceAll(_nonAlphaNum, '');

  static const Map<String, GmwLayerId> _layerAliases = {
    'mangroveextent': GmwLayerId.mangroveExtent,
    'extent': GmwLayerId.mangroveExtent,
    'mangroveextent30m': GmwLayerId.mangroveExtent,
    'gmwv4112': GmwLayerId.mangroveExtent,
    'mangroveextent2020': GmwLayerId.mangroveExtent2020,
    'extent2020': GmwLayerId.mangroveExtent2020,
    'gmwv40232020': GmwLayerId.mangroveExtent2020,
    'mangrovechange': GmwLayerId.mangroveChange,
    'mangrovenetchange': GmwLayerId.mangroveChange,
    'netchange': GmwLayerId.mangroveChange,
    'gmwchange': GmwLayerId.mangroveChange,
    'gmwv4112change': GmwLayerId.mangroveChange,
    'gmwv4112netchange': GmwLayerId.mangroveChange,
    'deforestationalerts': GmwLayerId.deforestationAlerts,
    'gmwdisturbancealerts': GmwLayerId.deforestationAlerts,
    'alerts': GmwLayerId.deforestationAlerts,
    'monthlymosaics': GmwLayerId.monthlyMosaics,
    'mosaics': GmwLayerId.monthlyMosaics,
    'planettfo': GmwLayerId.monthlyMosaics,
    'planetnicfi': GmwLayerId.monthlyMosaics,
    'globaltidalmarshes2020': GmwLayerId.tidalMarshes,
    'tidalmarshes': GmwLayerId.tidalMarshes,
    'tidalmarshes2020': GmwLayerId.tidalMarshes,
    'saltmarsh': GmwLayerId.tidalMarshes,
    'sentinel2cloudless': GmwLayerId.sentinel2Cloudless,
    's2cloudless': GmwLayerId.sentinel2Cloudless,
    'eoxcloudless': GmwLayerId.sentinel2Cloudless,
  };

  static PortolanTileType defaultTileTypeFor(GmwLayerId id) {
    return switch (id) {
      GmwLayerId.tidalMarshes ||
      GmwLayerId.monthlyMosaics ||
      GmwLayerId.sentinel2Cloudless => PortolanTileType.raster,
      _ => PortolanTileType.vector,
    };
  }

  Future<Map<String, Object?>> _fetchJson(Uri uri) async {
    final response = await _httpClient
        .get(uri, headers: const {'Accept': 'application/json'})
        .timeout(const Duration(seconds: 12));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw http.ClientException(
        'HTTP ${response.statusCode} fetching $uri',
        uri,
      );
    }
    return jsonDecode(response.body) as Map<String, Object?>;
  }

  Future<void> _saveCatalogCache(PortolanCatalog catalog) async {
    try {
      await _store.write(_cacheFileName, jsonEncode(catalog.toJson()));
    } catch (_) {
      // Best-effort offline cache.
    }
  }

  Future<PortolanCatalog?> _loadCatalogCache({
    required String expectedUrl,
  }) async {
    try {
      final raw = await _store.read(_cacheFileName);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw) as Map<String, Object?>;
      if (decoded['catalogUrl'] != expectedUrl) return null;
      return PortolanCatalog.fromJson(decoded, loadedFromCache: true);
    } catch (_) {
      return null;
    }
  }
}

class _ChildCrawlResult {
  const _ChildCrawlResult({
    this.layers = const {},
    this.statsAsset,
    this.basemapAsset,
    this.stableMangrovesAsset,
  });

  final Map<GmwLayerId, PortolanLayerAsset> layers;
  final PortolanStatsAsset? statsAsset;
  final PortolanBasemapAsset? basemapAsset;
  final PortolanStableMangrovesAsset? stableMangrovesAsset;
}
