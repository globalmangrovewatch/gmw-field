import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gmw_mobile/core/theme/gmw_tokens.dart';
import 'package:gmw_mobile/features/map/models/map_layer_state.dart';
import 'package:gmw_mobile/features/map/providers/map_state_provider.dart';
import 'package:gmw_mobile/features/map/services/location_service.dart';
import 'package:gmw_mobile/features/map/widgets/gmw_map_canvas.dart';
import 'package:gmw_mobile/features/map/widgets/layers_panel.dart';
import 'package:gmw_mobile/features/map/widgets/map_action_fabs.dart';
import 'package:gmw_mobile/features/map/widgets/region_overview_panel.dart';
import 'package:gmw_mobile/features/map/widgets/top_status_bar.dart';
import 'package:gmw_mobile/features/offline_packs/models/offline_pack.dart';
import 'package:gmw_mobile/features/offline_packs/providers/offline_packs_provider.dart';
import 'package:gmw_mobile/features/offline_packs/widgets/offline_regions_sheet.dart';

typedef MapCanvasBuilder = Widget Function(
  BuildContext context,
  LocalDataCatalog catalog,
);

/// Primary Phase 1 field map screen combining the full-bleed MapLibre canvas,
/// floating top AOI/connectivity bar, thumb-zone FABs, and draggable bottom sheet.
class MapScreen extends ConsumerStatefulWidget {
  const MapScreen({super.key, this.mapBuilder});

  /// Optional override for widget tests (defaults to [GmwMapCanvas]).
  final MapCanvasBuilder? mapBuilder;

  @override
  ConsumerState<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends ConsumerState<MapScreen>
    with WidgetsBindingObserver {
  static const double _minSheetSize = 0.14;
  static const double _initialSheetSize = 0.36;
  static const double _layersExpandedSize = 0.62;
  static const double _maxSheetSize = 0.85;

  final DraggableScrollableController _sheetController =
      DraggableScrollableController();
  final ValueNotifier<double> _sheetExtent = ValueNotifier<double>(
    _initialSheetSize,
  );
  Timer? _sessionSaveDebounce;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sheetController.addListener(_onSheetExtentChanged);
  }

  void _onSheetExtentChanged() {
    if (_sheetController.isAttached) {
      _sheetExtent.value = _sheetController.size;
    }
  }

  void _scheduleSessionSave() {
    if (ref.read(mapSessionStorageProvider) == null) return;
    _sessionSaveDebounce?.cancel();
    _sessionSaveDebounce = Timer(const Duration(milliseconds: 300), () {
      if (mounted) {
        unawaited(_flushSessionSave());
      }
    });
  }

  Future<void> _flushSessionSave() async {
    final storage = ref.read(mapSessionStorageProvider);
    if (storage == null) return;
    final mapState = ref.read(mapStateProvider);
    final expandedIds = ref.read(expandedPackIdsProvider);
    await storage.save(
      mapState.toPersistedSession(expandedOfflinePackIds: expandedIds),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _sessionSaveDebounce?.cancel();
      unawaited(_flushSessionSave());
    }
  }

  @override
  void dispose() {
    _sessionSaveDebounce?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _sheetController
      ..removeListener(_onSheetExtentChanged)
      ..dispose();
    _sheetExtent.dispose();
    super.dispose();
  }

  Future<void> _animateSheetTo(double targetSize) async {
    if (!_sheetController.isAttached) return;
    await _sheetController.animateTo(
      targetSize,
      duration: GmwMotion.surfaceEnterDuration,
      curve: GmwMotion.surfaceEnterCurve,
    );
  }

  Future<void> _handleLocateMe() async {
    final notifier = ref.read(mapStateProvider.notifier);
    notifier.setLocating(true);
    final result = await ref.read(locationServiceProvider).getCurrentLocation();
    if (!mounted) return;

    if (result.isSuccess) {
      notifier.setUserLocation(lon: result.lon!, lat: result.lat!);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              'Centered on GPS (${result.lat!.toStringAsFixed(4)}°, '
              '${result.lon!.toStringAsFixed(4)}°)',
            ),
          ),
        );
    } else {
      final message = result.errorMessage ?? 'Unable to acquire GPS fix.';
      notifier.setLocationError(message);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    }
  }

  void _openSheetTab(MapSheetTab tab, double targetSize) {
    ref.read(mapStateProvider.notifier).setActiveSheetTab(tab);
    unawaited(_animateSheetTo(targetSize));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<MapState>(mapStateProvider, (_, _) => _scheduleSessionSave());
    ref.listen<Set<String>>(
      expandedPackIdsProvider,
      (_, _) => _scheduleSessionSave(),
    );

    final scheme = Theme.of(context).colorScheme;
    final catalogAsync = ref.watch(localDataCatalogProvider);
    final activeTab = ref.watch(
      mapStateProvider.select((s) => s.activeSheetTab),
    );
    final isLocating = ref.watch(mapStateProvider.select((s) => s.isLocating));
    final basemap = ref.watch(mapStateProvider.select((s) => s.basemap));
    final overlayStyle = basemap == BasemapMode.light
        ? SystemUiOverlayStyle.dark
        : SystemUiOverlayStyle.light;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
      child: Scaffold(
        body: LayoutBuilder(
          builder: (context, constraints) {
            final screenHeight = constraints.maxHeight;
            final topPadding = MediaQuery.paddingOf(context).top;

            return Stack(
              children: [
                // 1. Full-bleed MapLibre Canvas
                Positioned.fill(
                  child: catalogAsync.when(
                    data: (catalog) => widget.mapBuilder != null
                        ? widget.mapBuilder!(context, catalog)
                        : GmwMapCanvas(catalog: catalog),
                    loading: () => ColoredBox(
                      color: const Color(0xFF0B1E29),
                      child: Center(
                        child: CircularProgressIndicator(color: scheme.primary),
                      ),
                    ),
                    error: (error, _) => ColoredBox(
                      color: scheme.surface,
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.all(GmwSpacing.gutterXl),
                          child: Text(
                            'Failed to prepare offline map data: $error',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

                // 2. Always-visible North Arrow positioned between search bar and GPS button
                Positioned(
                  top: topPadding + 76.0,
                  right: GmwSpacing.pageMargin,
                  child: Consumer(
                    builder: (context, ref, _) {
                      final bearing = ref.watch(mapBearingProvider);
                      return NorthArrowButton(
                        bearingDegrees: bearing,
                        onPressed: () {
                          ref.read(mapBearingProvider.notifier).update(0.0);
                          ref.read(mapStateProvider.notifier).resetNorth();
                        },
                      );
                    },
                  ),
                ),

                // 3. Right-side thumb-zone FABs tracking above the draggable sheet
                ValueListenableBuilder<double>(
                  valueListenable: _sheetExtent,
                  builder: (context, extent, child) {
                    const fabStackHeight = 168.0;
                    final upperBound = screenHeight > GmwSpacing.gutterLg
                        ? screenHeight
                        : GmwSpacing.gutterLg;
                    final maxBottom =
                        (screenHeight - topPadding - 140.0 - fabStackHeight)
                            .clamp(GmwSpacing.gutterLg, upperBound);
                    final desiredBottom =
                        (screenHeight * extent) + GmwSpacing.gutterLg;
                    final clampedBottom = desiredBottom.clamp(
                      GmwSpacing.gutterLg,
                      maxBottom,
                    );

                    return Positioned(
                      right: GmwSpacing.pageMargin,
                      bottom: clampedBottom,
                      child: child!,
                    );
                  },
                  child: MapActionFabs(
                    isLocating: isLocating,
                    onLocatePressed: () => unawaited(_handleLocateMe()),
                    onLayersPressed: () =>
                        _openSheetTab(MapSheetTab.layers, _layersExpandedSize),
                    onOfflineRegionsPressed: () => _openSheetTab(
                      MapSheetTab.offlineRegions,
                      _layersExpandedSize,
                    ),
                  ),
                ),

                // 3. Draggable Bottom Sheet (Layers, Offline Regions, Overview)
                DraggableScrollableSheet(
                  controller: _sheetController,
                  initialChildSize: _initialSheetSize,
                  minChildSize: _minSheetSize,
                  maxChildSize: _maxSheetSize,
                  snap: true,
                  snapSizes: const [
                    _minSheetSize,
                    _initialSheetSize,
                    _layersExpandedSize,
                    _maxSheetSize,
                  ],
                  builder: (context, scrollController) {
                    return DecoratedBox(
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerLowest,
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(GmwRadii.xl),
                        ),
                        border: Border(
                          top: BorderSide(color: scheme.outlineVariant),
                        ),
                        boxShadow: const [GmwShadows.floatingControl],
                      ),
                      child: ListView(
                        controller: scrollController,
                        padding: const EdgeInsets.fromLTRB(
                          GmwSpacing.sheetPadding,
                          GmwSpacing.gutterMd,
                          GmwSpacing.sheetPadding,
                          GmwSpacing.gutterXl,
                        ),
                        children: [
                          Center(
                            child: Container(
                              width: 36,
                              height: 4,
                              decoration: BoxDecoration(
                                color: scheme.outlineVariant,
                                borderRadius: BorderRadius.circular(
                                  GmwRadii.full,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: GmwSpacing.gutterMd),
                          _SheetTabSwitcher(
                            activeTab: activeTab,
                            onTabSelected: (tab) => ref
                                .read(mapStateProvider.notifier)
                                .setActiveSheetTab(tab),
                          ),
                          const SizedBox(height: GmwSpacing.gutterLg),
                          switch (activeTab) {
                            MapSheetTab.layers => const LayersPanel(),
                            MapSheetTab.offlineRegions =>
                              const OfflineRegionsSheet(),
                            MapSheetTab.overview => const RegionOverviewPanel(),
                          },
                        ],
                      ),
                    );
                  },
                ),

                // 4. Floating Top Status Bar (always on top for AOI dropdown)
                const Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: SafeArea(bottom: false, child: TopStatusBar()),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _SheetTabSwitcher extends StatelessWidget {
  const _SheetTabSwitcher({
    required this.activeTab,
    required this.onTabSelected,
  });

  final MapSheetTab activeTab;
  final ValueChanged<MapSheetTab> onTabSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(GmwSpacing.gutterXs),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(GmwRadii.full),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        children: [
          _TabPill(
            key: const Key('sheet_tab_layers'),
            label: 'Layers',
            icon: Icons.layers_outlined,
            selected: activeTab == MapSheetTab.layers,
            onTap: () => onTabSelected(MapSheetTab.layers),
          ),
          _TabPill(
            key: const Key('sheet_tab_overview'),
            label: 'Stats',
            icon: Icons.insights_outlined,
            selected: activeTab == MapSheetTab.overview,
            onTap: () => onTabSelected(MapSheetTab.overview),
          ),
          _TabPill(
            key: const Key('sheet_tab_offline'),
            label: 'Offline',
            icon: Icons.offline_pin_outlined,
            selected: activeTab == MapSheetTab.offlineRegions,
            onTap: () => onTabSelected(MapSheetTab.offlineRegions),
          ),
        ],
      ),
    );
  }
}

class _TabPill extends StatelessWidget {
  const _TabPill({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(GmwRadii.full),
        child: AnimatedContainer(
          duration: GmwMotion.stateChangeDuration,
          curve: GmwMotion.stateChangeCurve,
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: GmwSpacing.gutterSm),
          decoration: BoxDecoration(
            color: selected ? scheme.primary : Colors.transparent,
            borderRadius: BorderRadius.circular(GmwRadii.full),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 16,
                color: selected ? scheme.onPrimary : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: GmwSpacing.gutterXs),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: selected
                        ? scheme.onPrimary
                        : scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
