import 'dart:convert';

import 'package:gmw_mobile/core/config/basemap_config.dart';
import 'package:gmw_mobile/core/storage/app_text_store.dart';
import 'package:gmw_mobile/features/mosaics/models/planet_tfo_mosaic.dart';
import 'package:http/http.dart' as http;

/// Dynamically discovers available visual mosaics from the Planet Tropical
/// Forest Observatory (TFO) Basemaps API and caches only the metadata locally
/// (never persisting the API key to disk).
class PlanetTfoService {
  PlanetTfoService({
    http.Client? httpClient,
    DocumentsDirectoryProvider? documentsDirectoryProvider,
    this.basemapConfig = const BasemapConfig.fromEnvironment(),
  }) : _httpClient = httpClient ?? http.Client(),
       _ownsHttpClient = httpClient == null,
       _store = AppTextStore(
         documentsDirectoryProvider: documentsDirectoryProvider,
       );

  static const String _cacheFileName = 'planet_tfo_mosaics_cache.json';
  static const int _maxPages = 5;

  final http.Client _httpClient;
  final bool _ownsHttpClient;
  final AppTextStore _store;
  final BasemapConfig basemapConfig;

  void close() {
    if (_ownsHttpClient) {
      _httpClient.close();
    }
  }

  /// Fetches the latest visual mosaics from Planet TFO (newest first),
  /// falling back to the local metadata cache when offline.
  Future<List<PlanetTfoMosaic>> loadMosaics() async {
    if (!basemapConfig.hasPlanetTfoApiKey) {
      return const [];
    }

    try {
      final remote = await _fetchRemoteMosaics();
      if (remote.isNotEmpty) {
        await _saveCache(remote);
        return remote;
      }
    } catch (_) {
      // Fall back cleanly to cached mosaic list when offline or unreachable.
    }

    return _loadCache();
  }

  Future<List<PlanetTfoMosaic>> _fetchRemoteMosaics() async {
    final key = Uri.encodeQueryComponent(basemapConfig.planetTfoApiKey.trim());
    Uri? nextUri = Uri.parse(
      'https://api.planet.com/basemaps/v1/mosaics?api_key=$key&_page_size=250',
    );

    final byName = <String, PlanetTfoMosaic>{};
    var pages = 0;
    while (nextUri != null && pages < _maxPages) {
      pages++;
      final response = await _httpClient
          .get(nextUri, headers: const {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 12));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw http.ClientException(
          'HTTP ${response.statusCode} fetching Planet TFO mosaics',
          nextUri,
        );
      }

      final decoded = jsonDecode(response.body) as Map<String, Object?>;
      final rawList = decoded['mosaics'] as List<Object?>? ?? const [];
      for (final item in rawList) {
        if (item is! Map<String, Object?>) continue;
        final parsed = PlanetTfoMosaic.tryParseFromApi(item);
        if (parsed != null) {
          byName[parsed.name] = parsed;
        }
      }

      final links = decoded['_links'] as Map<String, Object?>?;
      final nextHref = links?['_next'] as String?;
      nextUri = (nextHref != null && nextHref.isNotEmpty)
          ? Uri.parse(nextHref)
          : null;
    }

    final sorted = byName.values.toList()
      ..sort((a, b) {
        final byLast = b.lastAcquired.compareTo(a.lastAcquired);
        if (byLast != 0) return byLast;
        return b.firstAcquired.compareTo(a.firstAcquired);
      });
    return sorted;
  }

  Future<void> _saveCache(List<PlanetTfoMosaic> mosaics) async {
    try {
      await _store.write(
        _cacheFileName,
        jsonEncode([for (final m in mosaics) m.toJson()]),
      );
    } catch (_) {
      // Best-effort offline cache.
    }
  }

  Future<List<PlanetTfoMosaic>> _loadCache() async {
    try {
      final rawText = await _store.read(_cacheFileName);
      if (rawText == null || rawText.isEmpty) return const [];
      final raw = jsonDecode(rawText) as List<Object?>;
      return [
        for (final item in raw)
          if (item is Map<String, Object?>) PlanetTfoMosaic.fromJson(item),
      ];
    } catch (_) {
      return const [];
    }
  }
}
