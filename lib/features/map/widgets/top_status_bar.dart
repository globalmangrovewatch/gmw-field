import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gmw_mobile/core/connectivity/connectivity_service.dart';
import 'package:gmw_mobile/core/constants/gmw_aois.dart';
import 'package:gmw_mobile/core/theme/gmw_tokens.dart';
import 'package:gmw_mobile/features/custom_area/models/custom_area.dart';
import 'package:gmw_mobile/features/custom_area/providers/custom_area_provider.dart';
import 'package:gmw_mobile/features/custom_area/widgets/custom_area_widgets.dart';
import 'package:gmw_mobile/features/map/providers/map_state_provider.dart';
import 'package:gmw_mobile/features/map/widgets/gmw_logo_mark.dart';
import 'package:gmw_mobile/features/stats/providers/stats_provider.dart';
import 'package:material_ui/material_ui.dart';

/// Floating (or sidebar-embedded) top status bar with live offline SQLite
/// search across countries & protected areas and reactive Offline/Online pill.
class TopStatusBar extends ConsumerStatefulWidget {
  const TopStatusBar({super.key, this.embedded = false});

  /// When true, renders flush inside the desktop sidebar without outer page
  /// margins or a double floating shadow.
  final bool embedded;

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

  Future<void> _showRenameDialog(CustomArea area) async {
    final newName = await showDialog<String>(
      context: context,
      builder: (_) => _RenameCustomAreaDialog(initialName: area.name),
    );
    if (newName == null || newName.isEmpty || newName == area.name) return;
    if (!mounted) return;
    await ref.read(customAreasProvider.notifier).renameArea(area.id, newName);
    if (!mounted) return;
    if (ref.read(mapStateProvider).activeAoi.id == area.id) {
      ref
          .read(mapStateProvider.notifier)
          .replaceActiveAoiMetadata(
            area.copyWith(name: newName).toAreaOfInterest(),
          );
    }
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
    final activeAoi = ref.watch(mapStateProvider.select((s) => s.activeAoi));
    final connectivityAsync = ref.watch(connectivityStatusProvider);
    final connectivity =
        connectivityAsync.asData?.value ?? ConnectivityService.initialStatus;
    final results = _dropdownOpen
        ? (ref.watch(aoiSearchResultsProvider).asData?.value ?? gmwSampleAois)
        : const <AreaOfInterest>[];
    final searchQuery = _dropdownOpen
        ? ref.watch(aoiSearchQueryProvider).trim().toLowerCase()
        : '';
    final customAreas = _dropdownOpen
        ? ref
              .watch(customAreasProvider)
              .where(
                (a) =>
                    searchQuery.isEmpty ||
                    a.name.toLowerCase().contains(searchQuery),
              )
              .toList()
        : const <CustomArea>[];

    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          constraints: const BoxConstraints(minHeight: GmwSpacing.touchTarget),
          padding: const EdgeInsets.symmetric(
            horizontal: GmwSpacing.gutterMd,
            vertical: GmwSpacing.gutterXs,
          ),
          decoration: BoxDecoration(
            color: widget.embedded
                ? scheme.surfaceContainerLow
                : scheme.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(GmwRadii.lg),
            border: Border.all(color: scheme.outlineVariant),
            boxShadow: widget.embedded
                ? null
                : const [GmwShadows.floatingControl],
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
                                hintStyle: theme.textTheme.bodyMedium?.copyWith(
                                  color: scheme.outline,
                                ),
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
                                  activeAoi.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontSize: 14,
                                  ),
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
              if (!kIsWeb) ...[
                const SizedBox(width: GmwSpacing.gutterSm),
                _ConnectivityPill(
                  status: connectivity,
                  aoiCached: activeAoi.isCachedOffline,
                ),
              ],
            ],
          ),
        ),
        if (_dropdownOpen) ...[
          const SizedBox(height: GmwSpacing.gutterSm),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 340),
            child: Container(
              padding: const EdgeInsets.all(GmwSpacing.gutterSm),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(GmwRadii.lg),
                border: Border.all(color: scheme.outlineVariant),
                boxShadow: const [GmwShadows.floatingControl],
              ),
              child: ListView(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                children: [
                  InkWell(
                    key: const Key('btn_search_custom_area'),
                    borderRadius: BorderRadius.circular(GmwRadii.md),
                    onTap: () {
                      _closeSearch();
                      unawaited(showCustomAreaActionSheet(context, ref));
                    },
                    child: Container(
                      constraints: const BoxConstraints(
                        minHeight: GmwSpacing.touchTarget,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: GmwSpacing.gutterMd,
                        vertical: GmwSpacing.gutterSm,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.polyline_outlined,
                            size: 18,
                            color: scheme.primary,
                          ),
                          const SizedBox(width: GmwSpacing.gutterSm),
                          Expanded(
                            child: Text(
                              'Analyze custom area…',
                              style: theme.textTheme.labelLarge?.copyWith(
                                color: scheme.primary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (customAreas.isNotEmpty) ...[
                    const Divider(height: 8),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        GmwSpacing.gutterMd,
                        GmwSpacing.gutterXs,
                        GmwSpacing.gutterMd,
                        GmwSpacing.gutterXs,
                      ),
                      child: Text(
                        'Saved Custom Areas',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    for (final area in customAreas)
                      InkWell(
                        borderRadius: BorderRadius.circular(GmwRadii.md),
                        onTap: () {
                          ref
                              .read(mapStateProvider.notifier)
                              .selectAoi(area.toAreaOfInterest());
                          _closeSearch();
                        },
                        child: Container(
                          constraints: const BoxConstraints(
                            minHeight: GmwSpacing.touchTarget,
                          ),
                          padding: const EdgeInsets.only(
                            left: GmwSpacing.gutterMd,
                          ),
                          decoration: BoxDecoration(
                            color: area.id == activeAoi.id
                                ? scheme.surfaceContainerLow
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(GmwRadii.md),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  area.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelLarge,
                                ),
                              ),
                              const SizedBox(width: GmwSpacing.gutterXs),
                              Text(
                                '${area.areaKm2.toStringAsFixed(area.areaKm2 >= 100 ? 0 : 1)} km²',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: scheme.primary,
                                ),
                              ),
                              IconButton(
                                key: Key('btn_rename_custom_area_${area.id}'),
                                tooltip: 'Rename ${area.name}',
                                constraints: const BoxConstraints(
                                  minWidth: GmwSpacing.touchTarget,
                                  minHeight: GmwSpacing.touchTarget,
                                ),
                                icon: Icon(
                                  Icons.edit_outlined,
                                  size: 18,
                                  color: scheme.onSurfaceVariant,
                                ),
                                onPressed: () =>
                                    unawaited(_showRenameDialog(area)),
                              ),
                              IconButton(
                                key: Key('btn_delete_custom_area_${area.id}'),
                                tooltip: 'Delete ${area.name}',
                                constraints: const BoxConstraints(
                                  minWidth: GmwSpacing.touchTarget,
                                  minHeight: GmwSpacing.touchTarget,
                                ),
                                icon: Icon(
                                  Icons.delete_outline,
                                  size: 18,
                                  color: scheme.onSurfaceVariant,
                                ),
                                onPressed: () {
                                  unawaited(
                                    ref
                                        .read(customAreasProvider.notifier)
                                        .deleteArea(area.id),
                                  );
                                  if (activeAoi.id == area.id) {
                                    ref
                                        .read(mapStateProvider.notifier)
                                        .selectAoi(gmwDefaultBangladeshAoi);
                                  }
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                  const Divider(height: 8),
                  if (results.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(GmwSpacing.gutterMd),
                      child: Text(
                        'No matching countries or protected areas in offline SQLite index.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  else
                    for (final aoi in results)
                      InkWell(
                        borderRadius: BorderRadius.circular(GmwRadii.md),
                        onTap: () {
                          ref.read(mapStateProvider.notifier).selectAoi(aoi);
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
                            color: aoi.id == activeAoi.id
                                ? scheme.surfaceContainerLow
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(GmwRadii.md),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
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
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: aoi.isCachedOffline
                                      ? scheme.primary
                                      : scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                ],
              ),
            ),
          ),
        ],
      ],
    );

    if (widget.embedded) return content;

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: GmwSpacing.pageMargin,
        vertical: GmwSpacing.gutterSm,
      ),
      child: content,
    );
  }
}

class _RenameCustomAreaDialog extends StatefulWidget {
  const _RenameCustomAreaDialog({required this.initialName});

  final String initialName;

  @override
  State<_RenameCustomAreaDialog> createState() =>
      _RenameCustomAreaDialogState();
}

class _RenameCustomAreaDialogState extends State<_RenameCustomAreaDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Rename Custom Area'),
      content: TextField(
        key: const Key('input_rename_custom_area'),
        controller: _controller,
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        decoration: const InputDecoration(
          labelText: 'Area name',
          border: OutlineInputBorder(),
        ),
        onSubmitted: (value) => Navigator.of(context).pop(value.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('btn_save_rename_custom_area'),
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: const Text('Save'),
        ),
      ],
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
