import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gmw_mobile/core/constants/gmw_aois.dart';
import 'package:gmw_mobile/core/theme/gmw_theme.dart';
import 'package:gmw_mobile/core/theme/gmw_tokens.dart';
import 'package:gmw_mobile/features/map/models/map_layer_state.dart';
import 'package:gmw_mobile/features/map/providers/map_state_provider.dart';
import 'package:gmw_mobile/features/offline_packs/models/offline_pack.dart';
import 'package:gmw_mobile/features/offline_packs/providers/offline_packs_provider.dart';
import 'package:gmw_mobile/features/offline_packs/services/basemap_tile_downloader.dart';
import 'package:gmw_mobile/features/offline_packs/services/pmtiles_v3.dart';
import 'package:gmw_mobile/features/portolan/models/portolan_catalog.dart';
import 'package:gmw_mobile/features/portolan/providers/portolan_provider.dart';
import 'package:gmw_mobile/features/stats/providers/stats_provider.dart';
import 'package:material_ui/material_ui.dart';

/// Offline Regions panel managing deduplicated, collapsible country cards with
/// 41-year extent grids, in-place batched updates, and Portolan SDI sync.
class OfflineRegionsSheet extends ConsumerWidget {
  const OfflineRegionsSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final packsAsync = ref.watch(offlinePacksProvider);
    final downloadState = ref.watch(packDownloadStateProvider);
    final activeAoi = ref.watch(mapStateProvider.select((s) => s.activeAoi));
    final packs = packsAsync.asData?.value ?? const <OfflinePack>[];
    final totalBytes = packs.fold<int>(0, (sum, p) => sum + p.bytesOnDisk);
    final countryWord = packs.length == 1 ? 'country' : 'countries';
    final isNewCountryDownload =
        downloadState.isDownloading &&
        !packs.any((p) => p.id == downloadState.packId);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: GmwSpacing.touchTarget),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  packs.isEmpty
                      ? 'No countries cached offline'
                      : '${OfflinePack.formatBytes(totalBytes)} cached · ${packs.length} $countryWord',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              IconButton(
                key: const Key('btn_portolan_settings'),
                tooltip: 'Portolan SDI Catalog & Sync Settings',
                constraints: const BoxConstraints(
                  minWidth: GmwSpacing.touchTarget,
                  minHeight: GmwSpacing.touchTarget,
                ),
                onPressed: () =>
                    unawaited(_showPortolanSettingsDialog(context, ref)),
                icon: Icon(Icons.cloud_sync_outlined, color: scheme.primary),
              ),
            ],
          ),
        ),
        const SizedBox(height: GmwSpacing.gutterMd),
        FilledButton.icon(
          key: const Key('btn_download_country'),
          onPressed: downloadState.isDownloading || activeAoi.isCustom
              ? null
              : () => unawaited(_showDownloadCountryDialog(context, ref)),
          icon: const Icon(Icons.download_for_offline_outlined),
          label: Text(
            downloadState.isDownloading
                ? 'Updating ${downloadState.packName ?? "Country"}…'
                : (activeAoi.isCustom || activeAoi.isGlobal)
                ? 'Download Country'
                : 'Download ${activeAoi.name}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (activeAoi.isCustom) ...[
          const SizedBox(height: GmwSpacing.gutterXs),
          Text(
            'Select a country to download an offline pack.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
        if (isNewCountryDownload) ...[
          const SizedBox(height: GmwSpacing.gutterMd),
          _DownloadProgressBanner(downloadState: downloadState),
        ],
        if (downloadState.error != null) ...[
          const SizedBox(height: GmwSpacing.gutterSm),
          Text(
            'Download error: ${downloadState.error}',
            style: theme.textTheme.bodyMedium?.copyWith(color: scheme.error),
          ),
        ],
        const SizedBox(height: GmwSpacing.gutterMd),
        if (packsAsync.isLoading && packs.isEmpty)
          const Padding(
            padding: EdgeInsets.all(GmwSpacing.gutterXl),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (packs.isEmpty)
          _EmptyOfflineStateCard(isDownloading: downloadState.isDownloading)
        else
          for (final pack in packs) ...[
            _CountryOfflineCard(
              key: Key('offline_card_${pack.id}'),
              pack: pack,
            ),
            const SizedBox(height: GmwSpacing.gutterMd),
          ],
      ],
    );
  }

  Future<void> _showDownloadCountryDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final countries = await ref.read(offlineCountriesProvider.future);
    if (!context.mounted) return;

    if (countries.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('No countries available in the offline database.'),
          ),
        );
      return;
    }

    final mapState = ref.read(mapStateProvider);
    final existingPacks =
        ref.read(offlinePacksProvider).asData?.value ?? const <OfflinePack>[];
    final existingById = {for (final p in existingPacks) p.id: p};
    final catalog = ref.read(portolanCatalogProvider).asData?.value;

    // Pre-select active country if not yet downloaded, else first un-downloaded country.
    AreaOfInterest selectedCountry = countries.first;
    final activeCountry = countries
        .where((c) => c.id == mapState.activeAoi.id)
        .firstOrNull;
    if (activeCountry != null &&
        !existingById.containsKey(
          OfflinePack.packIdForCountry(activeCountry.id),
        )) {
      selectedCountry = activeCountry;
    } else {
      final firstMissing = countries
          .where(
            (c) =>
                !existingById.containsKey(OfflinePack.packIdForCountry(c.id)),
          )
          .firstOrNull;
      selectedCountry = firstMissing ?? activeCountry ?? countries.first;
    }

    final selectedYears = <int>{OfflinePacksNotifier.maxYear};
    final selectedOtherLayers = <GmwLayerId>{
      if (catalog?.layers[GmwLayerId.deforestationAlerts]?.isRemote == true)
        GmwLayerId.deforestationAlerts,
    };
    var includeBasemap = true;
    var includeVectorBasemap = false;
    var maxZoom = 10;
    final filterController = TextEditingController();
    var countryFilter = '';

    final nonExtentOrder = mapState.layerOrder
        .where((id) => id != GmwLayerId.mangroveExtent)
        .toList();

    final String? action;
    try {
      action = await showDialog<String>(
        context: context,
        builder: (dialogContext) {
          return StatefulBuilder(
            builder: (context, setDialogState) {
              final theme = Theme.of(context);
              final scheme = theme.colorScheme;
              final filteredCountries = countryFilter.isEmpty
                  ? countries
                  : countries
                        .where(
                          (c) =>
                              c.name.toLowerCase().contains(
                                countryFilter.toLowerCase(),
                              ) ||
                              c.id.toLowerCase().contains(
                                countryFilter.toLowerCase(),
                              ),
                        )
                        .toList();
              final effectiveCountries = filteredCountries.isNotEmpty
                  ? filteredCountries
                  : countries;
              if (!effectiveCountries.contains(selectedCountry)) {
                selectedCountry = effectiveCountries.first;
              }

              final selectedPackId = OfflinePack.packIdForCountry(
                selectedCountry.id,
              );
              final existingPack = existingById[selectedPackId];
              final alreadyDownloaded = existingPack != null;
              final countryBbox = GeoBbox(
                west: selectedCountry.west,
                south: selectedCountry.south,
                east: selectedCountry.east,
                north: selectedCountry.north,
              );
              final basemapEst = BasemapTileDownloader.estimateForBbox(
                countryBbox,
              );

              return AlertDialog(
                title: const Text('Download Country'),
                content: SizedBox(
                  width: double.maxFinite,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Country (${countries.length} available)',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: GmwSpacing.gutterXs),
                        if (countries.length > 10) ...[
                          TextField(
                            key: const Key('input_filter_download_country'),
                            controller: filterController,
                            decoration: const InputDecoration(
                              isDense: true,
                              prefixIcon: Icon(Icons.search, size: 18),
                              hintText: 'Filter countries…',
                              border: OutlineInputBorder(),
                            ),
                            onChanged: (value) {
                              setDialogState(() {
                                countryFilter = value.trim();
                              });
                            },
                          ),
                          const SizedBox(height: GmwSpacing.gutterXs),
                        ],
                        KeyedSubtree(
                          key: const Key('dropdown_download_country'),
                          child: DropdownButtonFormField<AreaOfInterest>(
                            key: ValueKey(
                              'dropdown_download_country_${selectedCountry.id}_${effectiveCountries.length}',
                            ),
                            initialValue: selectedCountry,
                            isExpanded: true,
                            menuMaxHeight: 340,
                            decoration: const InputDecoration(
                              border: OutlineInputBorder(),
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: GmwSpacing.gutterMd,
                                vertical: GmwSpacing.gutterSm,
                              ),
                            ),
                            items: [
                              for (final c in effectiveCountries)
                                DropdownMenuItem<AreaOfInterest>(
                                  value: c,
                                  child: Text(
                                    existingById.containsKey(
                                          OfflinePack.packIdForCountry(c.id),
                                        )
                                        ? '${c.name} (Downloaded)'
                                        : c.name,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: (next) {
                              if (next != null) {
                                setDialogState(() => selectedCountry = next);
                              }
                            },
                          ),
                        ),
                        const SizedBox(height: GmwSpacing.gutterMd),
                        if (alreadyDownloaded)
                          Container(
                            padding: const EdgeInsets.all(GmwSpacing.gutterMd),
                            decoration: BoxDecoration(
                              color: scheme.secondaryContainer.withValues(
                                alpha: 0.45,
                              ),
                              borderRadius: BorderRadius.circular(GmwRadii.md),
                              border: Border.all(color: scheme.outlineVariant),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  Icons.offline_pin_outlined,
                                  color: scheme.primary,
                                ),
                                const SizedBox(width: GmwSpacing.gutterSm),
                                Expanded(
                                  child: Text(
                                    '${selectedCountry.name} is already cached (${existingPack.formattedSizeLabel}). Expand its card to add or remove years and layers without duplicate downloads.',
                                    style: theme.textTheme.bodyMedium,
                                  ),
                                ),
                              ],
                            ),
                          )
                        else ...[
                          _YearGridSelector(
                            idPrefix: 'dialog',
                            committedYears: const <int>{},
                            selectedYears: selectedYears,
                            onToggleYear: (year) {
                              setDialogState(() {
                                if (selectedYears.contains(year)) {
                                  selectedYears.remove(year);
                                } else {
                                  selectedYears.add(year);
                                }
                              });
                            },
                            onToggleAll: () {
                              setDialogState(() {
                                if (selectedYears.length == 41) {
                                  selectedYears.clear();
                                } else {
                                  selectedYears
                                    ..clear()
                                    ..addAll({
                                      for (
                                        var y = OfflinePacksNotifier.minYear;
                                        y <= OfflinePacksNotifier.maxYear;
                                        y++
                                      )
                                        y,
                                    });
                                }
                              });
                            },
                          ),
                          const SizedBox(height: GmwSpacing.gutterMd),
                          Text(
                            'Offline Basemaps',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: GmwSpacing.gutterXs),
                          CheckboxListTile(
                            key: const Key('dialog_checkbox_basemap'),
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            value: includeBasemap,
                            title: Text(
                              'Satellite Basemap',
                              style: theme.textTheme.bodyMedium,
                            ),
                            subtitle: Text(
                              'EOX Sentinel-2 2025 (${maxZoom <= 10 ? 'Low resolution' : 'High resolution'} · ~${basemapEst.estimatedMb} MB)',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: scheme.primary,
                              ),
                            ),
                            onChanged: (checked) {
                              setDialogState(
                                () => includeBasemap = checked == true,
                              );
                            },
                          ),
                          CheckboxListTile(
                            key: const Key('dialog_checkbox_vector_basemap'),
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            value: includeVectorBasemap,
                            title: Text(
                              'Light & Dark Basemap',
                              style: theme.textTheme.bodyMedium,
                            ),
                            subtitle: Text(
                              catalog?.basemapAsset?.isRemote == true
                                  ? 'Protomaps OSM vector (z0–z12 · ~3 MB)'
                                  : 'Not yet in S3 catalog',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: catalog?.basemapAsset?.isRemote == true
                                    ? scheme.primary
                                    : scheme.onSurfaceVariant,
                              ),
                            ),
                            onChanged: catalog?.basemapAsset?.isRemote == true
                                ? (checked) {
                                    setDialogState(
                                      () => includeVectorBasemap =
                                          checked == true,
                                    );
                                  }
                                : null,
                          ),
                          const SizedBox(height: GmwSpacing.gutterSm),
                          Text(
                            'Additional Offline Layers',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: GmwSpacing.gutterXs),
                          for (final id in nonExtentOrder)
                            _DialogLayerCheckboxRow(
                              layerId: id,
                              title: mapState.layer(id).title,
                              catalog: catalog,
                              selected: selectedOtherLayers.contains(id),
                              onChanged: (checked) {
                                setDialogState(() {
                                  if (checked) {
                                    selectedOtherLayers.add(id);
                                  } else {
                                    selectedOtherLayers.remove(id);
                                  }
                                });
                              },
                            ),
                          const SizedBox(height: GmwSpacing.gutterSm),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Flexible(
                                child: Text(
                                  'Resolution',
                                  style: theme.textTheme.labelMedium,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: GmwSpacing.gutterSm),
                              DropdownButton<int>(
                                key: const Key('dialog_resolution_dropdown'),
                                value: maxZoom,
                                items: const [
                                  DropdownMenuItem(
                                    value: 10,
                                    child: Text('Low resolution'),
                                  ),
                                  DropdownMenuItem(
                                    value: 12,
                                    child: Text('High resolution'),
                                  ),
                                ],
                                onChanged: (v) {
                                  if (v != null) {
                                    setDialogState(() => maxZoom = v);
                                  }
                                },
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(dialogContext).pop('cancel'),
                    child: const Text('Cancel'),
                  ),
                  if (alreadyDownloaded)
                    FilledButton(
                      key: const Key('btn_dialog_manage_existing'),
                      onPressed: () =>
                          Navigator.of(dialogContext).pop('manage'),
                      child: Text('Manage ${selectedCountry.name}'),
                    )
                  else
                    FilledButton(
                      key: const Key('btn_dialog_confirm_download'),
                      onPressed:
                          selectedYears.isEmpty &&
                              selectedOtherLayers.isEmpty &&
                              !includeBasemap &&
                              !includeVectorBasemap
                          ? null
                          : () => Navigator.of(dialogContext).pop('download'),
                      child: const Text('Download'),
                    ),
                ],
              );
            },
          );
        },
      );
    } finally {
      filterController.dispose();
    }
    if (!context.mounted) return;

    if (action == 'manage') {
      final packId = OfflinePack.packIdForCountry(selectedCountry.id);
      ref.read(expandedPackIdsProvider.notifier).expand(packId);
      return;
    }

    if (action != 'download') return;

    final created = await ref
        .read(offlinePacksProvider.notifier)
        .updateCountryPack(
          country: selectedCountry,
          targetYears: Set<int>.from(selectedYears),
          targetOtherLayers: Set<GmwLayerId>.from(selectedOtherLayers),
          includeBasemap: includeBasemap,
          includeVectorBasemap: includeVectorBasemap,
          minZoom: 2,
          maxZoom: maxZoom,
        );

    if (context.mounted && created != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              'Saved ${created.name} (${created.formattedSizeLabel}) for offline use.',
            ),
          ),
        );
    }
  }

  Future<void> _showPortolanSettingsDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final service = ref.read(portolanCatalogServiceProvider);
    final currentUrl = await service.getSavedCatalogUrl() ?? '';
    final activeCatalog = ref.read(portolanCatalogProvider).asData?.value;
    final remotePmTilesCount =
        activeCatalog?.layers.values.where((a) => a.isRemote).length ?? 0;
    final linkedSummary = remotePmTilesCount > 0
        ? 'Linked layers: $remotePmTilesCount global PMTiles'
        : 'Using local fixture';
    final db = ref.read(statsDatabaseProvider).asData?.value;
    final dbUpdated = db?.getMetadata('updated_at') ?? '2026-12-12T00:00:00Z';

    if (!context.mounted) return;
    final urlController = TextEditingController(text: currentUrl);

    final String? action;
    final String nextUrl;
    try {
      action = await showDialog<String>(
        context: context,
        builder: (dialogContext) {
          final theme = Theme.of(dialogContext);
          final scheme = theme.colorScheme;
          return AlertDialog(
            title: const Text('Portolan SDI v0.3.0 Catalog'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Point to your S3 Portolan STAC catalog.json to stream global vector/raster PMTiles and sync gmw_stats.sqlite.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: GmwSpacing.gutterMd),
                TextField(
                  key: const Key('input_portolan_url'),
                  controller: urlController,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: 'STAC catalog.json URL (optional)',
                    hintText:
                        'https://your-bucket.s3.amazonaws.com/catalog.json',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: GmwSpacing.gutterSm),
                Text(
                  linkedSummary,
                  style: GmwTheme.monoMd(
                    remotePmTilesCount > 0
                        ? scheme.primary
                        : scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: GmwSpacing.gutterXs),
                Text(
                  'SQLite stats updated: $dbUpdated',
                  style: GmwTheme.monoMd(scheme.onSurfaceVariant),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Close'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop('sync'),
                child: const Text('Save & Sync'),
              ),
            ],
          );
        },
      );
      nextUrl = urlController.text.trim();
    } finally {
      urlController.dispose();
    }

    if (action != 'sync' || !context.mounted) return;

    try {
      final catalog = await ref
          .read(portolanCatalogProvider.notifier)
          .setCatalogUrl(nextUrl.isEmpty ? null : nextUrl);
      var statsSynced = false;
      if (catalog.statsAsset?.hasRemoteSqlite == true) {
        final statsDb = await ref.read(statsDatabaseProvider.future);
        statsSynced = await statsDb.syncFromUrl(catalog.statsAsset!.sqliteUrl!);
        ref.invalidate(aoiSearchResultsProvider);
        ref.invalidate(offlineCountriesProvider);
        ref.invalidate(activeAoiStatsProvider);
      }
      ref.invalidate(offlinePacksProvider);

      if (context.mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                catalog.isRemote
                    ? 'Synced Portolan v${catalog.portolanVersion} (${catalog.layers.length} layers${statsSynced ? ', SQLite updated' : ''}).'
                    : 'Using bundled Portolan v0.3.0 fixture and local SQLite stats.',
              ),
            ),
          );
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text('Catalog sync failed: $error')),
          );
      }
    }
  }
}

class _EmptyOfflineStateCard extends StatelessWidget {
  const _EmptyOfflineStateCard({required this.isDownloading});

  final bool isDownloading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      key: const Key('offline_empty_state'),
      padding: const EdgeInsets.all(GmwSpacing.gutterXl),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(GmwRadii.lg),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        children: [
          Icon(Icons.cloud_download_outlined, size: 36, color: scheme.primary),
          const SizedBox(height: GmwSpacing.gutterSm),
          Text(
            'No Offline Countries Yet',
            style: theme.textTheme.titleMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: GmwSpacing.gutterXs),
          Text(
            isDownloading ? 'Extracting PMTiles for offline field use…' : 'Tap "Download Country" above to cache mangrove extent years and disturbance alerts for Airplane Mode.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _DownloadProgressBanner extends StatelessWidget {
  const _DownloadProgressBanner({required this.downloadState});

  final ActiveDownloadState downloadState;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      key: const Key('offline_progress_banner'),
      padding: const EdgeInsets.all(GmwSpacing.gutterMd),
      decoration: BoxDecoration(
        color: GmwColors.statusOfflineBg,
        borderRadius: BorderRadius.circular(GmwRadii.md),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  downloadState.currentLayerLabel ?? 'Updating offline data…',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: GmwColors.statusOffline,
                  ),
                ),
              ),
              const SizedBox(width: GmwSpacing.gutterSm),
              Text(
                '${(downloadState.progress * 100).round()}%',
                style: GmwTheme.monoMd(
                  GmwColors.statusOffline,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: GmwSpacing.gutterSm),
          ClipRRect(
            borderRadius: BorderRadius.circular(GmwRadii.full),
            child: LinearProgressIndicator(
              value: downloadState.progress.clamp(0.0, 1.0),
              minHeight: 8,
              color: scheme.primary,
              backgroundColor: scheme.surfaceContainerLowest,
            ),
          ),
        ],
      ),
    );
  }
}

class _DialogLayerCheckboxRow extends StatelessWidget {
  const _DialogLayerCheckboxRow({
    required this.layerId,
    required this.title,
    required this.catalog,
    required this.selected,
    required this.onChanged,
  });

  final GmwLayerId layerId;
  final String title;
  final PortolanCatalog? catalog;
  final bool selected;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final asset = catalog?.layers[layerId];
    final isRemoteCatalog = catalog?.isRemote == true;
    final isAvailable = !isRemoteCatalog || (asset?.isRemote == true);

    return CheckboxListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      value: selected,
      title: Text(title, style: theme.textTheme.bodyMedium),
      subtitle: Text(
        asset?.isRemote == true
            ? 'Global PMTiles on S3 (~${asset!.estimatedMbPerAoi} MB)'
            : isRemoteCatalog
            ? (layerId == GmwLayerId.monthlyMosaics
                  ? 'Online streaming only (Planet TFO)'
                  : layerId == GmwLayerId.sentinel2Cloudless
                  ? 'Online streaming only (EOX Sentinel-2)'
                  : 'Not yet in S3 catalog')
            : 'Local fixture',
        style: theme.textTheme.labelSmall?.copyWith(
          color: asset?.isRemote == true
              ? scheme.primary
              : scheme.onSurfaceVariant,
        ),
      ),
      onChanged: isAvailable ? (checked) => onChanged(checked == true) : null,
    );
  }
}

class _CountryOfflineCard extends ConsumerStatefulWidget {
  const _CountryOfflineCard({super.key, required this.pack});

  final OfflinePack pack;

  @override
  ConsumerState<_CountryOfflineCard> createState() =>
      _CountryOfflineCardState();
}

class _CountryOfflineCardState extends ConsumerState<_CountryOfflineCard> {
  late Set<int> _draftYears;
  late Set<GmwLayerId> _draftOtherLayers;
  late bool _draftIncludeBasemap;
  late bool _draftIncludeVectorBasemap;

  @override
  void initState() {
    super.initState();
    _draftYears = Set<int>.from(widget.pack.downloadedYears);
    _draftOtherLayers = Set<GmwLayerId>.from(
      widget.pack.downloadedNonExtentLayers,
    );
    _draftIncludeBasemap = widget.pack.hasOfflineBasemap;
    _draftIncludeVectorBasemap = widget.pack.hasOfflineVectorBasemap;
  }

  @override
  void didUpdateWidget(covariant _CountryOfflineCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final yearsChanged =
        oldWidget.pack.downloadedYears.length !=
            widget.pack.downloadedYears.length ||
        !oldWidget.pack.downloadedYears.containsAll(
          widget.pack.downloadedYears,
        );
    final oldLayers = oldWidget.pack.downloadedNonExtentLayers;
    final newLayers = widget.pack.downloadedNonExtentLayers;
    final layersChanged =
        oldLayers.length != newLayers.length ||
        !oldLayers.containsAll(newLayers);
    final basemapChanged =
        oldWidget.pack.hasOfflineBasemap != widget.pack.hasOfflineBasemap ||
        oldWidget.pack.hasOfflineVectorBasemap !=
            widget.pack.hasOfflineVectorBasemap;
    if (yearsChanged || layersChanged || basemapChanged) {
      _draftYears = Set<int>.from(widget.pack.downloadedYears);
      _draftOtherLayers = Set<GmwLayerId>.from(newLayers);
      _draftIncludeBasemap = widget.pack.hasOfflineBasemap;
      _draftIncludeVectorBasemap = widget.pack.hasOfflineVectorBasemap;
    }
  }

  void _resetDraft() {
    setState(() {
      _draftYears = Set<int>.from(widget.pack.downloadedYears);
      _draftOtherLayers = Set<GmwLayerId>.from(
        widget.pack.downloadedNonExtentLayers,
      );
      _draftIncludeBasemap = widget.pack.hasOfflineBasemap;
      _draftIncludeVectorBasemap = widget.pack.hasOfflineVectorBasemap;
    });
  }

  Future<AreaOfInterest> _resolveCountryForPack() async {
    final countries =
        ref.read(offlineCountriesProvider).asData?.value ??
        const <AreaOfInterest>[];
    final match = countries.where((c) => c.id == widget.pack.aoiId).firstOrNull;
    if (match != null) return match;

    final bbox = widget.pack.bbox;
    final lon = bbox != null ? (bbox.west + bbox.east) / 2 : 0.0;
    final lat = bbox != null ? (bbox.south + bbox.north) / 2 : 0.0;
    return AreaOfInterest(
      id: widget.pack.aoiId,
      name: widget.pack.name,
      category: 'Country',
      coordinatesLabel: '',
      lon: lon,
      lat: lat,
      minLon: bbox?.west,
      minLat: bbox?.south,
      maxLon: bbox?.east,
      maxLat: bbox?.north,
      defaultZoom: 7.0,
      extentLabel: '—',
      extentDeltaLabel: '',
      recentAlerts: 0,
      netChangeLabel: '—',
      gainLabel: '—',
      lossLabel: '—',
      gainRatio: 0.5,
      alertAgeBuckets: const [0, 0, 0, 0, 0],
      biodiversitySubtitle: '',
      speciesCount: 0,
      isCachedOffline: true,
    );
  }

  Future<void> _confirmAndDeleteCountry() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Remove ${widget.pack.name}?'),
        content: Text(
          'This will delete all cached offline files (${widget.pack.formattedSizeLabel}) for ${widget.pack.name} from this device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await ref.read(offlinePacksProvider.notifier).removePack(widget.pack.id);
    }
  }

  Future<void> _commitUpdate() async {
    final removesEverything =
        _draftYears.isEmpty &&
        _draftOtherLayers.isEmpty &&
        !_draftIncludeBasemap &&
        !_draftIncludeVectorBasemap;
    if (removesEverything) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('Remove all data for ${widget.pack.name}?'),
          content: Text(
            'No datasets remain selected. This will delete the ${widget.pack.name} card and free ${widget.pack.formattedSizeLabel}.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(dialogContext).colorScheme.error,
                foregroundColor: Theme.of(dialogContext).colorScheme.onError,
              ),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Remove Country'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    final country = await _resolveCountryForPack();
    final updated = await ref
        .read(offlinePacksProvider.notifier)
        .updateCountryPack(
          country: country,
          targetYears: Set<int>.from(_draftYears),
          targetOtherLayers: Set<GmwLayerId>.from(_draftOtherLayers),
          includeBasemap: _draftIncludeBasemap,
          includeVectorBasemap: _draftIncludeVectorBasemap,
          minZoom: widget.pack.minZoom,
          maxZoom: widget.pack.maxZoom,
        );

    if (mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              updated == null
                  ? 'Removed ${widget.pack.name} from offline storage.'
                  : 'Updated ${updated.name} (${updated.formattedSizeLabel}).',
            ),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final pack = widget.pack;
    final isExpanded = ref.watch(
      expandedPackIdsProvider.select((ids) => ids.contains(pack.id)),
    );
    final downloadState = ref.watch(packDownloadStateProvider);
    final isUpdatingThisCard =
        downloadState.isDownloading && downloadState.packId == pack.id;
    final mapState = ref.watch(mapStateProvider);
    final catalog = ref.watch(portolanCatalogProvider).asData?.value;

    final committedYears = pack.downloadedYears;
    final committedOther = pack.downloadedNonExtentLayers;
    final committedBasemap = pack.hasOfflineBasemap;
    final committedVectorBasemap = pack.hasOfflineVectorBasemap;
    final addBasemap = _draftIncludeBasemap && !committedBasemap;
    final removeBasemap = !_draftIncludeBasemap && committedBasemap;
    final addVectorBasemap =
        _draftIncludeVectorBasemap && !committedVectorBasemap;
    final removeVectorBasemap =
        !_draftIncludeVectorBasemap && committedVectorBasemap;
    final addCount =
        _draftYears.difference(committedYears).length +
        _draftOtherLayers.difference(committedOther).length +
        (addBasemap ? 1 : 0) +
        (addVectorBasemap ? 1 : 0);
    final removeCount =
        committedYears.difference(_draftYears).length +
        committedOther.difference(_draftOtherLayers).length +
        (removeBasemap ? 1 : 0) +
        (removeVectorBasemap ? 1 : 0);
    final hasPendingChanges = addCount > 0 || removeCount > 0;

    final pendingParts = <String>[
      if (addCount > 0) '+$addCount to download',
      if (removeCount > 0) '-$removeCount to remove',
    ];

    final nonExtentOrder = mapState.layerOrder
        .where((id) => id != GmwLayerId.mangroveExtent)
        .toList();

    return Container(
      padding: const EdgeInsets.all(GmwSpacing.gutterLg),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(GmwRadii.lg),
        border: Border.all(
          color: hasPendingChanges ? scheme.primary : scheme.outlineVariant,
          width: hasPendingChanges ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Always-visible collapsed header
          InkWell(
            onTap: () =>
                ref.read(expandedPackIdsProvider.notifier).toggle(pack.id),
            borderRadius: BorderRadius.circular(GmwRadii.md),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(pack.name, style: theme.textTheme.titleMedium),
                      const SizedBox(height: 2),
                      Text(
                        pack.updatedLabel,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        pack.collapsedSummaryLabel,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: scheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: GmwSpacing.gutterSm),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      pack.formattedSizeLabel,
                      style: GmwTheme.monoMd(
                        scheme.onSurface,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    IconButton(
                      key: Key('btn_expand_${pack.id}'),
                      tooltip: isExpanded
                          ? 'Collapse ${pack.name}'
                          : 'Manage ${pack.name} datasets',
                      constraints: const BoxConstraints(
                        minWidth: GmwSpacing.touchTarget,
                        minHeight: GmwSpacing.touchTarget,
                      ),
                      onPressed: () => ref
                          .read(expandedPackIdsProvider.notifier)
                          .toggle(pack.id),
                      icon: Icon(
                        isExpanded ? Icons.expand_less : Icons.expand_more,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          if (isUpdatingThisCard) ...[
            const SizedBox(height: GmwSpacing.gutterMd),
            _DownloadProgressBanner(downloadState: downloadState),
          ],

          // Expanded body: 41-year grid + Offline Layers checklist + batched Update button
          if (isExpanded) ...[
            const SizedBox(height: GmwSpacing.gutterMd),
            _YearGridSelector(
              idPrefix: pack.id,
              committedYears: committedYears,
              selectedYears: _draftYears,
              enabled: !downloadState.isDownloading,
              onToggleYear: (year) {
                setState(() {
                  if (_draftYears.contains(year)) {
                    _draftYears.remove(year);
                  } else {
                    _draftYears.add(year);
                  }
                });
              },
              onToggleAll: () {
                setState(() {
                  if (_draftYears.length == pack.totalYears) {
                    _draftYears.clear();
                  } else {
                    _draftYears = {
                      for (
                        var y = OfflinePacksNotifier.minYear;
                        y <= OfflinePacksNotifier.maxYear;
                        y++
                      )
                        y,
                    };
                  }
                });
              },
            ),
            const SizedBox(height: GmwSpacing.gutterMd),
            _CountryLayersChecklist(
              pack: pack,
              layerOrder: nonExtentOrder,
              mapState: mapState,
              catalog: catalog,
              committedLayers: committedOther,
              draftLayers: _draftOtherLayers,
              committedBasemap: committedBasemap,
              draftBasemap: _draftIncludeBasemap,
              committedVectorBasemap: committedVectorBasemap,
              draftVectorBasemap: _draftIncludeVectorBasemap,
              enabled: !downloadState.isDownloading,
              onToggleBasemap: () {
                setState(() => _draftIncludeBasemap = !_draftIncludeBasemap);
              },
              onToggleVectorBasemap: () {
                setState(
                  () =>
                      _draftIncludeVectorBasemap = !_draftIncludeVectorBasemap,
                );
              },
              onToggleLayer: (id) {
                setState(() {
                  if (_draftOtherLayers.contains(id)) {
                    _draftOtherLayers.remove(id);
                  } else {
                    _draftOtherLayers.add(id);
                  }
                });
              },
            ),
            if (hasPendingChanges && !isUpdatingThisCard) ...[
              const SizedBox(height: GmwSpacing.gutterMd),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: GmwSpacing.gutterMd,
                  vertical: GmwSpacing.gutterSm,
                ),
                decoration: BoxDecoration(
                  color: scheme.secondaryContainer.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(GmwRadii.md),
                  border: Border.all(color: scheme.outlineVariant),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Pending: ${pendingParts.join(' · ')}',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: scheme.onSurface,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: downloadState.isDownloading
                          ? null
                          : _resetDraft,
                      child: const Text('Reset'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: GmwSpacing.gutterSm),
              FilledButton.icon(
                key: Key('btn_update_offline_${pack.id}'),
                onPressed: downloadState.isDownloading
                    ? null
                    : () => unawaited(_commitUpdate()),
                icon: const Icon(Icons.sync),
                label: const Text('Update Offline Data'),
              ),
            ],
          ],

          const SizedBox(height: GmwSpacing.gutterSm),
          Divider(height: 1, color: scheme.outlineVariant),
          const SizedBox(height: GmwSpacing.gutterXs),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _SyncStatusBadge(status: pack.syncStatus),
              IconButton(
                key: Key('btn_delete_${pack.id}'),
                tooltip: 'Remove ${pack.name}',
                constraints: const BoxConstraints(
                  minWidth: GmwSpacing.touchTarget,
                  minHeight: GmwSpacing.touchTarget,
                ),
                onPressed: downloadState.isDownloading
                    ? null
                    : () => unawaited(_confirmAndDeleteCountry()),
                icon: Icon(Icons.delete_outline, color: scheme.error),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CountryLayersChecklist extends StatelessWidget {
  const _CountryLayersChecklist({
    required this.pack,
    required this.layerOrder,
    required this.mapState,
    required this.catalog,
    required this.committedLayers,
    required this.draftLayers,
    required this.committedBasemap,
    required this.draftBasemap,
    required this.committedVectorBasemap,
    required this.draftVectorBasemap,
    required this.enabled,
    required this.onToggleBasemap,
    required this.onToggleVectorBasemap,
    required this.onToggleLayer,
  });

  final OfflinePack pack;
  final List<GmwLayerId> layerOrder;
  final MapState mapState;
  final PortolanCatalog? catalog;
  final Set<GmwLayerId> committedLayers;
  final Set<GmwLayerId> draftLayers;
  final bool committedBasemap;
  final bool draftBasemap;
  final bool committedVectorBasemap;
  final bool draftVectorBasemap;
  final bool enabled;
  final VoidCallback onToggleBasemap;
  final VoidCallback onToggleVectorBasemap;
  final ValueChanged<GmwLayerId> onToggleLayer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isRemoteCatalog = catalog?.isRemote == true;
    final basemapEst = pack.bbox != null
        ? BasemapTileDownloader.estimateForBbox(pack.bbox!)
        : (effectiveMaxZoom: 11, tileCount: 200, estimatedMb: 4);
    final isBasemapQueuedAdd = !committedBasemap && draftBasemap;
    final isBasemapQueuedRemove = committedBasemap && !draftBasemap;

    final String basemapStatus;
    final Color basemapStatusColor;
    final String basemapTrailing;
    final basemapResLabel = basemapEst.effectiveMaxZoom <= 10
        ? 'Low resolution'
        : 'High resolution';
    if (isBasemapQueuedAdd) {
      basemapStatus = 'Will download ($basemapResLabel)';
      basemapStatusColor = scheme.primary;
      basemapTrailing = '~${basemapEst.estimatedMb} MB';
    } else if (isBasemapQueuedRemove) {
      basemapStatus = 'Will remove';
      basemapStatusColor = scheme.error;
      basemapTrailing = '-${OfflinePack.formatBytes(pack.basemapBytes)}';
    } else if (committedBasemap) {
      basemapStatus = 'Cached · EOX Sentinel-2 2025';
      basemapStatusColor = GmwColors.statusOffline;
      basemapTrailing = OfflinePack.formatBytes(pack.basemapBytes);
    } else {
      basemapStatus = 'Available ($basemapResLabel)';
      basemapStatusColor = scheme.onSurfaceVariant;
      basemapTrailing = '~${basemapEst.estimatedMb} MB';
    }

    final isVectorAvailable = catalog?.basemapAsset?.isRemote == true;
    final isVecQueuedAdd = !committedVectorBasemap && draftVectorBasemap;
    final isVecQueuedRemove = committedVectorBasemap && !draftVectorBasemap;
    final canToggleVector =
        enabled && (committedVectorBasemap || isVectorAvailable);

    final String vecStatus;
    final Color vecStatusColor;
    final String vecTrailing;
    if (isVecQueuedAdd) {
      vecStatus = 'Will download (z0–z12)';
      vecStatusColor = scheme.primary;
      vecTrailing = '~3 MB';
    } else if (isVecQueuedRemove) {
      vecStatus = 'Will remove';
      vecStatusColor = scheme.error;
      vecTrailing = '-${OfflinePack.formatBytes(pack.vectorBasemapBytes)}';
    } else if (committedVectorBasemap) {
      vecStatus = 'Cached · Protomaps OSM';
      vecStatusColor = GmwColors.statusOffline;
      vecTrailing = OfflinePack.formatBytes(pack.vectorBasemapBytes);
    } else if (isVectorAvailable) {
      vecStatus = 'Available on S3 (z0–z12)';
      vecStatusColor = scheme.onSurfaceVariant;
      vecTrailing = '~3 MB';
    } else {
      vecStatus = 'Not yet in S3 catalog';
      vecStatusColor = scheme.onSurfaceVariant;
      vecTrailing = '—';
    }

    return Container(
      padding: const EdgeInsets.all(GmwSpacing.gutterMd),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(GmwRadii.md),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Offline Basemaps', style: theme.textTheme.labelMedium),
          const SizedBox(height: GmwSpacing.gutterXs),
          InkWell(
            onTap: enabled ? onToggleBasemap : null,
            borderRadius: BorderRadius.circular(GmwRadii.sm),
            child: Row(
              children: [
                SizedBox(
                  width: GmwSpacing.touchTarget,
                  height: GmwSpacing.touchTarget,
                  child: Checkbox(
                    key: Key('pack_basemap_${pack.id}'),
                    value: draftBasemap,
                    activeColor: scheme.primary,
                    onChanged: enabled ? (_) => onToggleBasemap() : null,
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Satellite Basemap',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          decoration: isBasemapQueuedRemove
                              ? TextDecoration.lineThrough
                              : null,
                          color: enabled
                              ? scheme.onSurface
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                      Text(
                        basemapStatus,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: basemapStatusColor,
                          fontWeight:
                              isBasemapQueuedAdd || isBasemapQueuedRemove
                              ? FontWeight.w700
                              : null,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: GmwSpacing.gutterXs),
                Text(
                  basemapTrailing,
                  style: GmwTheme.monoMd(
                    isBasemapQueuedRemove
                        ? scheme.error
                        : draftBasemap
                        ? scheme.primary
                        : scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          InkWell(
            onTap: canToggleVector ? onToggleVectorBasemap : null,
            borderRadius: BorderRadius.circular(GmwRadii.sm),
            child: Row(
              children: [
                SizedBox(
                  width: GmwSpacing.touchTarget,
                  height: GmwSpacing.touchTarget,
                  child: Checkbox(
                    key: Key('pack_vector_basemap_${pack.id}'),
                    value: draftVectorBasemap,
                    activeColor: scheme.primary,
                    onChanged: canToggleVector
                        ? (_) => onToggleVectorBasemap()
                        : null,
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Light & Dark Basemap',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          decoration: isVecQueuedRemove
                              ? TextDecoration.lineThrough
                              : null,
                          color: canToggleVector
                              ? scheme.onSurface
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                      Text(
                        vecStatus,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: vecStatusColor,
                          fontWeight: isVecQueuedAdd || isVecQueuedRemove
                              ? FontWeight.w700
                              : null,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: GmwSpacing.gutterXs),
                Text(
                  vecTrailing,
                  style: GmwTheme.monoMd(
                    isVecQueuedRemove
                        ? scheme.error
                        : draftVectorBasemap
                        ? scheme.primary
                        : scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: GmwSpacing.gutterXs),
            child: Divider(height: 1, color: scheme.outlineVariant),
          ),
          Text('Offline Layers', style: theme.textTheme.labelMedium),
          const SizedBox(height: GmwSpacing.gutterXs),
          for (final id in layerOrder)
            Builder(
              builder: (context) {
                final asset = catalog?.layers[id];
                final isCommitted = committedLayers.contains(id);
                final isSelected = draftLayers.contains(id);
                final isQueuedAdd = !isCommitted && isSelected;
                final isQueuedRemove = isCommitted && !isSelected;
                final canToggle =
                    enabled &&
                    (isCommitted ||
                        !isRemoteCatalog ||
                        (asset?.isRemote == true));

                final String statusText;
                final Color statusColor;
                final String trailingText;

                if (isQueuedAdd) {
                  statusText = 'Will download';
                  statusColor = scheme.primary;
                  trailingText = '~${asset?.estimatedMbPerAoi ?? 12} MB';
                } else if (isQueuedRemove) {
                  statusText = 'Will remove';
                  statusColor = scheme.error;
                  trailingText =
                      '-${OfflinePack.formatBytes(pack.layerFileBytes[id] ?? 0)}';
                } else if (isCommitted) {
                  statusText = 'Cached';
                  statusColor = GmwColors.statusOffline;
                  trailingText = OfflinePack.formatBytes(
                    pack.layerFileBytes[id] ?? 0,
                  );
                } else if (!canToggle && isRemoteCatalog) {
                  statusText = id == GmwLayerId.monthlyMosaics
                      ? 'Online streaming only (Planet TFO)'
                      : id == GmwLayerId.sentinel2Cloudless
                      ? 'Online streaming only (EOX Sentinel-2)'
                      : 'Not yet in S3 catalog';
                  statusColor = scheme.onSurfaceVariant;
                  trailingText = '—';
                } else {
                  statusText = asset?.isRemote == true
                      ? 'Available on S3'
                      : 'Available';
                  statusColor = scheme.onSurfaceVariant;
                  trailingText = '~${asset?.estimatedMbPerAoi ?? 12} MB';
                }

                return InkWell(
                  onTap: canToggle ? () => onToggleLayer(id) : null,
                  borderRadius: BorderRadius.circular(GmwRadii.sm),
                  child: Row(
                    children: [
                      SizedBox(
                        width: GmwSpacing.touchTarget,
                        height: GmwSpacing.touchTarget,
                        child: Checkbox(
                          key: Key('pack_layer_${pack.id}_${id.name}'),
                          value: isSelected,
                          activeColor: scheme.primary,
                          onChanged: canToggle
                              ? (_) => onToggleLayer(id)
                              : null,
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              mapState.layer(id).title,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                decoration: isQueuedRemove
                                    ? TextDecoration.lineThrough
                                    : null,
                                color: canToggle
                                    ? scheme.onSurface
                                    : scheme.onSurfaceVariant,
                              ),
                            ),
                            Text(
                              statusText,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: statusColor,
                                fontWeight: isQueuedAdd || isQueuedRemove
                                    ? FontWeight.w700
                                    : null,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: GmwSpacing.gutterXs),
                      Text(
                        trailingText,
                        style: GmwTheme.monoMd(
                          isQueuedRemove
                              ? scheme.error
                              : isSelected
                              ? scheme.primary
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

class _SyncStatusBadge extends StatelessWidget {
  const _SyncStatusBadge({required this.status});

  final OfflinePackSyncStatus status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final (
      String label,
      IconData icon,
      Color bg,
      Color border,
      Color fg,
    ) = switch (status) {
      OfflinePackSyncStatus.synced => (
        'Offline · Synced',
        Icons.offline_pin,
        GmwColors.statusOfflineBg,
        scheme.outlineVariant,
        GmwColors.statusOffline,
      ),
      OfflinePackSyncStatus.outdated => (
        'Offline · Outdated',
        Icons.sync_problem,
        GmwColors.alertYellow.withValues(alpha: 0.30),
        GmwColors.alertAmber,
        scheme.onSurface,
      ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: GmwSpacing.gutterMd,
        vertical: GmwSpacing.gutterXs,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(GmwRadii.full),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: fg),
          const SizedBox(width: GmwSpacing.gutterXs),
          Text(label, style: theme.textTheme.labelMedium?.copyWith(color: fg)),
        ],
      ),
    );
  }
}

enum _YearChipState { cached, queuedAdd, queuedRemove, unselected }

class _YearGridSelector extends StatelessWidget {
  const _YearGridSelector({
    required this.idPrefix,
    required this.committedYears,
    required this.selectedYears,
    required this.onToggleYear,
    required this.onToggleAll,
    this.enabled = true,
  });

  final String idPrefix;
  final Set<int> committedYears;
  final Set<int> selectedYears;
  final ValueChanged<int> onToggleYear;
  final VoidCallback onToggleAll;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    const totalYears =
        OfflinePacksNotifier.maxYear - OfflinePacksNotifier.minYear + 1;
    final allSelected = selectedYears.length == totalYears;
    final hasQueued =
        selectedYears.difference(committedYears).isNotEmpty ||
        committedYears.difference(selectedYears).isNotEmpty;

    return Container(
      padding: const EdgeInsets.all(GmwSpacing.gutterMd),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(GmwRadii.md),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Mangrove Extent Years (1985–2025)',
                  style: theme.textTheme.labelMedium,
                ),
              ),
              Text(
                '${selectedYears.length} / $totalYears yrs',
                style: GmwTheme.monoMd(
                  scheme.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: GmwSpacing.gutterSm),
          Wrap(
            spacing: GmwSpacing.gutterXs,
            runSpacing: GmwSpacing.gutterXs,
            children: [
              for (
                var year = OfflinePacksNotifier.minYear;
                year <= OfflinePacksNotifier.maxYear;
                year++
              )
                _YearChip(
                  key: Key('year_chip_${idPrefix}_$year'),
                  year: year,
                  state: _resolveChipState(year),
                  onTap: enabled ? () => onToggleYear(year) : null,
                ),
            ],
          ),
          const SizedBox(height: GmwSpacing.gutterSm),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: hasQueued && committedYears.isNotEmpty
                    ? Wrap(
                        spacing: GmwSpacing.gutterSm,
                        runSpacing: 2,
                        children: [
                          _LegendSwatch(color: scheme.primary, label: 'Cached'),
                          _LegendSwatch(
                            color: scheme.secondaryContainer,
                            borderColor: scheme.primary,
                            label: 'Add',
                          ),
                          _LegendSwatch(
                            color: scheme.errorContainer,
                            borderColor: scheme.error,
                            label: 'Remove',
                          ),
                        ],
                      )
                    : Text(
                        _formatSelectedSummary(selectedYears),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
              ),
              TextButton(
                onPressed: enabled ? onToggleAll : null,
                child: Text(allSelected ? 'Clear All' : 'Select All 41'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  _YearChipState _resolveChipState(int year) {
    final isCommitted = committedYears.contains(year);
    final isSelected = selectedYears.contains(year);
    if (isCommitted && isSelected) return _YearChipState.cached;
    if (!isCommitted && isSelected) return _YearChipState.queuedAdd;
    if (isCommitted && !isSelected) return _YearChipState.queuedRemove;
    return _YearChipState.unselected;
  }

  static String _formatSelectedSummary(Set<int> years) {
    if (years.isEmpty) return 'No years selected';
    final sorted = years.toList()..sort();
    if (sorted.length <= 3) return 'Selected: ${sorted.join(', ')}';
    return 'Selected: ${sorted.first}–${sorted.last} (${sorted.length} yrs)';
  }
}

class _LegendSwatch extends StatelessWidget {
  const _LegendSwatch({
    required this.color,
    required this.label,
    this.borderColor,
  });

  final Color color;
  final Color? borderColor;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
            border: borderColor != null
                ? Border.all(color: borderColor!, width: 1.5)
                : null,
          ),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _YearChip extends StatelessWidget {
  const _YearChip({
    super.key,
    required this.year,
    required this.state,
    required this.onTap,
  });

  final int year;
  final _YearChipState state;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final label = "'${year.toString().substring(2)}";

    final (
      Color bg,
      Color fg,
      Border? border,
      TextDecoration? decoration,
      FontWeight weight,
    ) = switch (state) {
      _YearChipState.cached => (
        scheme.primary,
        scheme.onPrimary,
        null,
        null,
        FontWeight.w700,
      ),
      _YearChipState.queuedAdd => (
        scheme.secondaryContainer,
        scheme.onSecondaryContainer,
        Border.all(color: scheme.primary, width: 1.8),
        null,
        FontWeight.w700,
      ),
      _YearChipState.queuedRemove => (
        scheme.errorContainer,
        scheme.onErrorContainer,
        Border.all(color: scheme.error, width: 1.5),
        TextDecoration.lineThrough,
        FontWeight.w600,
      ),
      _YearChipState.unselected => (
        scheme.surfaceContainerLow,
        scheme.onSurfaceVariant,
        Border.all(color: scheme.outlineVariant),
        null,
        FontWeight.w500,
      ),
    };

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(GmwRadii.sm),
      child: Container(
        width: 40,
        padding: const EdgeInsets.symmetric(vertical: 6),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(GmwRadii.sm),
          border: border,
        ),
        child: Text(
          state == _YearChipState.queuedAdd ? '+$label' : label,
          style: GmwTheme.monoMd(
            fg,
            fontWeight: weight,
          ).copyWith(fontSize: 11, decoration: decoration),
        ),
      ),
    );
  }
}
