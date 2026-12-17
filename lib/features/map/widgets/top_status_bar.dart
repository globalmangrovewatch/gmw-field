import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gmw_mobile/core/connectivity/connectivity_service.dart';
import 'package:gmw_mobile/core/constants/gmw_aois.dart';
import 'package:gmw_mobile/core/theme/gmw_tokens.dart';
import 'package:gmw_mobile/features/map/providers/map_state_provider.dart';
import 'package:gmw_mobile/features/map/widgets/gmw_logo_mark.dart';
import 'package:gmw_mobile/features/stats/providers/stats_provider.dart';
import 'package:material_ui/material_ui.dart';

/// Floating top status bar with live offline SQLite search across countries &
/// protected areas and reactive Offline/Online indicator pill.
class TopStatusBar extends ConsumerStatefulWidget {
  const TopStatusBar({super.key});

  @override
  ConsumerState<TopStatusBar> createState() => _TopStatusBarState();
}

class _TopStatusBarState extends ConsumerState<TopStatusBar> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  bool _dropdownOpen = false;

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _openSearch() {
    setState(() {
      _dropdownOpen = true;
      _searchController.clear();
    });
    ref.read(aoiSearchQueryProvider.notifier).clear();
    _searchFocusNode.requestFocus();
  }

  void _closeSearch() {
    _searchFocusNode.unfocus();
    setState(() => _dropdownOpen = false);
    ref.read(aoiSearchQueryProvider.notifier).clear();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final mapState = ref.watch(mapStateProvider);
    final connectivityAsync = ref.watch(connectivityStatusProvider);
    final connectivity =
        connectivityAsync.asData?.value ?? ConnectivityStatus.offline;
    final searchResultsAsync = ref.watch(aoiSearchResultsProvider);
    final results = searchResultsAsync.asData?.value ?? gmwSampleAois;

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: GmwSpacing.pageMargin,
        vertical: GmwSpacing.gutterSm,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            constraints: const BoxConstraints(
              minHeight: GmwSpacing.touchTarget,
            ),
            padding: const EdgeInsets.symmetric(
              horizontal: GmwSpacing.gutterMd,
              vertical: GmwSpacing.gutterXs,
            ),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(GmwRadii.lg),
              border: Border.all(color: scheme.outlineVariant),
              boxShadow: const [GmwShadows.floatingControl],
            ),
            child: Row(
              children: [
                const GmwLogoMark(size: 22),
                const SizedBox(width: GmwSpacing.gutterSm),
                Container(width: 1, height: 20, color: scheme.outlineVariant),
                const SizedBox(width: GmwSpacing.gutterSm),
                Expanded(
                  child: _dropdownOpen
                      ? Row(
                          children: [
                            Icon(Icons.search, size: 18, color: scheme.primary),
                            const SizedBox(width: GmwSpacing.gutterXs),
                            Expanded(
                              child: TextField(
                                key: const Key('aoi_search_input'),
                                controller: _searchController,
                                focusNode: _searchFocusNode,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontSize: 14,
                                ),
                                decoration: InputDecoration(
                                  isDense: true,
                                  border: InputBorder.none,
                                  hintText: 'Countries & protected areas',
                                  hintStyle: theme.textTheme.bodyMedium
                                      ?.copyWith(color: scheme.outline),
                                ),
                                onChanged: (value) => ref
                                    .read(aoiSearchQueryProvider.notifier)
                                    .setQuery(value),
                              ),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 32,
                                minHeight: 32,
                              ),
                              tooltip: 'Close search',
                              onPressed: _closeSearch,
                              icon: Icon(
                                Icons.close,
                                size: 18,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        )
                      : InkWell(
                          key: const Key('aoi_selector_button'),
                          borderRadius: BorderRadius.circular(GmwRadii.sm),
                          onTap: _openSearch,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: GmwSpacing.gutterSm,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.search,
                                  size: 18,
                                  color: scheme.onSurfaceVariant,
                                ),
                                const SizedBox(width: GmwSpacing.gutterXs),
                                Expanded(
                                  child: Text(
                                    mapState.activeAoi.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(fontSize: 14),
                                  ),
                                ),
                                Icon(
                                  Icons.keyboard_arrow_down,
                                  size: 18,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ],
                            ),
                          ),
                        ),
                ),
                const SizedBox(width: GmwSpacing.gutterSm),
                _ConnectivityPill(
                  status: connectivity,
                  aoiCached: mapState.activeAoi.isCachedOffline,
                ),
              ],
            ),
          ),
          if (_dropdownOpen) ...[
            const SizedBox(height: GmwSpacing.gutterSm),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 280),
              child: Container(
                padding: const EdgeInsets.all(GmwSpacing.gutterSm),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerLowest,
                  borderRadius: BorderRadius.circular(GmwRadii.lg),
                  border: Border.all(color: scheme.outlineVariant),
                  boxShadow: const [GmwShadows.floatingControl],
                ),
                child: results.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(GmwSpacing.gutterMd),
                        child: Text(
                          'No matching countries or protected areas in offline SQLite index.',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      )
                    : ListView.builder(
                        shrinkWrap: true,
                        padding: EdgeInsets.zero,
                        itemCount: results.length,
                        itemBuilder: (context, index) {
                          final aoi = results[index];
                          return InkWell(
                            borderRadius: BorderRadius.circular(GmwRadii.md),
                            onTap: () {
                              ref
                                  .read(mapStateProvider.notifier)
                                  .selectAoi(aoi);
                              _closeSearch();
                            },
                            child: Container(
                              constraints: const BoxConstraints(
                                minHeight: GmwSpacing.touchTarget,
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: GmwSpacing.gutterMd,
                                vertical: GmwSpacing.gutterSm,
                              ),
                              decoration: BoxDecoration(
                                color: aoi.id == mapState.activeAoi.id
                                    ? scheme.surfaceContainerLow
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(
                                  GmwRadii.md,
                                ),
                              ),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Text(
                                      aoi.name,
                                      style: theme.textTheme.labelLarge,
                                    ),
                                  ),
                                  const SizedBox(width: GmwSpacing.gutterSm),
                                  Text(
                                    aoi.category,
                                    style: theme.textTheme.labelMedium
                                        ?.copyWith(
                                          color: aoi.isCachedOffline
                                              ? scheme.primary
                                              : scheme.onSurfaceVariant,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ConnectivityPill extends StatelessWidget {
  const _ConnectivityPill({required this.status, required this.aoiCached});

  final ConnectivityStatus status;
  final bool aoiCached;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final (
      String label,
      String tooltip,
      IconData icon,
      Color bg,
      Color fg,
    ) = switch (status) {
      ConnectivityStatus.offline when aoiCached => (
        'Offline · Synced',
        'Offline data synced · Alerts updated Oct 2026',
        Icons.offline_pin,
        GmwColors.statusOfflineBg,
        GmwColors.statusOffline,
      ),
      ConnectivityStatus.offline => (
        'Offline',
        'Device offline · Area not cached locally',
        Icons.cloud_off,
        scheme.errorContainer,
        scheme.onErrorContainer,
      ),
      ConnectivityStatus.online => (
        'Online',
        'Connected · Local offline cache available',
        Icons.cloud_done_outlined,
        scheme.secondaryContainer,
        scheme.onSecondaryContainer,
      ),
    };

    return Tooltip(
      message: tooltip,
      child: Semantics(
        liveRegion: true,
        label: 'Connectivity status: $label',
        child: Container(
          key: const Key('connectivity_status_pill'),
          padding: const EdgeInsets.symmetric(
            horizontal: GmwSpacing.gutterSm,
            vertical: GmwSpacing.gutterXs,
          ),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(GmwRadii.full),
            border: Border.all(color: scheme.outlineVariant),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: fg),
              const SizedBox(width: GmwSpacing.gutterXs),
              Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(color: fg),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
