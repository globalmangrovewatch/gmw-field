import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gmw_mobile/core/config/basemap_config.dart';
import 'package:gmw_mobile/core/connectivity/connectivity_service.dart';
import 'package:gmw_mobile/core/theme/gmw_theme.dart';
import 'package:gmw_mobile/core/theme/gmw_tokens.dart';
import 'package:gmw_mobile/features/custom_area/providers/custom_area_provider.dart';
import 'package:gmw_mobile/features/custom_area/widgets/custom_area_widgets.dart';
import 'package:gmw_mobile/features/map/models/map_layer_state.dart';
import 'package:gmw_mobile/features/map/providers/change_animation_provider.dart';
import 'package:gmw_mobile/features/map/providers/map_state_provider.dart';
import 'package:gmw_mobile/features/map/services/location_service.dart';
import 'package:gmw_mobile/features/map/widgets/change_animation_bar.dart';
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
  static const double _desktopBreakpoint = 768.0;
  static const double _desktopSidebarWidth = 396.0;

  static const double _minSheetSize = 0.14;
  static const double _initialSheetSize = 0.36;
  static const double _layersExpandedSize = 0.62;
  static const double _maxSheetSize = 0.85;

  final DraggableScrollableController _sheetController =
      DraggableScrollableController();
  final ValueNotifier<double> _sheetExtent = ValueNotifier<double>(
    _initialSheetSize,
  );
  ScrollController? _activeSheetScrollController;
  double? _preAnimSheetSize;
  bool _sidebarOpen = true;
  bool _showCopyCrosshair = false;
  Timer? _sessionSaveDebounce;
  Timer? _crosshairTimer;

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

  void _triggerCopyCrosshair() {
    setState(() => _showCopyCrosshair = true);
    _crosshairTimer?.cancel();
    _crosshairTimer = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) {
        setState(() => _showCopyCrosshair = false);
      }
    });
  }

  @override
  void dispose() {
    _sessionSaveDebounce?.cancel();
    _crosshairTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _sheetController
      ..removeListener(_onSheetExtentChanged)
      ..dispose();
    _sheetExtent.dispose();
    super.dispose();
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

  @override
  Widget build(BuildContext context) {
    ref.listen<MapState>(mapStateProvider, (_, _) => _scheduleSessionSave());
    ref.listen<Set<String>>(
      expandedPackIdsProvider,
      (_, _) => _scheduleSessionSave(),
    );
    ref.listen<int>(changeAnimationProvider.select((s) => s.startRequestId), (
      previous,
      next,
    ) {
      if (next > (previous ?? 0) && _sheetController.isAttached) {
        _preAnimSheetSize ??= _sheetController.size;
        if (_activeSheetScrollController?.hasClients ?? false) {
          _activeSheetScrollController!.jumpTo(0.0);
        }
        unawaited(
          _sheetController.animateTo(
            _minSheetSize,
            duration: GmwMotion.stateChangeDuration,
            curve: GmwMotion.stateChangeCurve,
          ),
        );
      }
    });
    ref.listen<bool>(changeAnimationProvider.select((s) => s.isActive), (
      previous,
      next,
    ) {
      final wasActive = previous ?? false;
      if (wasActive && !next && _sheetController.isAttached) {
        final restoreSize = (_preAnimSheetSize ?? _initialSheetSize).clamp(
          _minSheetSize,
          _maxSheetSize,
        );
        _preAnimSheetSize = null;
        unawaited(
          _sheetController.animateTo(
            restoreSize,
            duration: GmwMotion.stateChangeDuration,
            curve: GmwMotion.stateChangeCurve,
          ),
        );
      }
    });

    ref.listen<bool>(customAreaDrawProvider.select((s) => s.isDrawing), (
      previous,
      next,
    ) {
      if (!(previous ?? false) && next && _sheetController.isAttached) {
        if (_activeSheetScrollController?.hasClients ?? false) {
          _activeSheetScrollController!.jumpTo(0.0);
        }
        unawaited(
          _sheetController.animateTo(
            _minSheetSize,
            duration: GmwMotion.stateChangeDuration,
            curve: GmwMotion.stateChangeCurve,
          ),
        );
      }
    });
    ref.listen<String?>(
      customAreaAnalysisProvider.select((s) => s.errorMessage),
      (_, message) {
        if (message != null && mounted) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(message)));
          ref.read(customAreaAnalysisProvider.notifier).clearError();
        }
      },
    );

    final scheme = Theme.of(context).colorScheme;
    final catalogAsync = ref.watch(localDataCatalogProvider);
    final isAnimActive = ref.watch(
      changeAnimationProvider.select((s) => s.isActive),
    );
    final isDrawingCustom = ref.watch(
      customAreaDrawProvider.select((s) => s.isDrawing),
    );
    final isAnalyzingCustom = ref.watch(
      customAreaAnalysisProvider.select((s) => s.isRunning),
    );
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
        // Prevent the soft keyboard from shrinking the MapLibre surface
        // (which wastes ImageReaders and shrinks fitBounds height mid-tap).
        resizeToAvoidBottomInset: false,
        body: LayoutBuilder(
          builder: (context, constraints) {
            final screenHeight = constraints.maxHeight;
            final isWide = constraints.maxWidth >= _desktopBreakpoint;
            final mediaPadding = MediaQuery.paddingOf(context);
            final topPadding = mediaPadding.top;
            final bottomPadding = mediaPadding.bottom;
            final effectiveTab =
                kIsWeb && activeTab == MapSheetTab.offlineRegions
                ? MapSheetTab.layers
                : activeTab;

            Widget buildTabContent() => switch (effectiveTab) {
              MapSheetTab.layers => const LayersPanel(),
              MapSheetTab.offlineRegions => const OfflineRegionsSheet(),
              MapSheetTab.overview => const RegionOverviewPanel(),
            };

            final mapControls = Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Consumer(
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
                const SizedBox(height: GmwSpacing.gutterMd),
                GpsLocateButton(
                  isLocating: isLocating,
                  onPressed: () => unawaited(_handleLocateMe()),
                ),
                const SizedBox(height: GmwSpacing.gutterMd),
                CustomAreaDrawButton(
                  isDrawing: isDrawingCustom,
                  onPressed: () =>
                      unawaited(showCustomAreaActionSheet(context, ref)),
                ),
              ],
            );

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

                // Brief non-interactive crosshair indicating copied map center
                Positioned.fill(
                  child: IgnorePointer(
                    child: Center(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 180),
                        child: _showCopyCrosshair
                            ? const _MapCenterCrosshair(
                                key: Key('map_copy_crosshair'),
                              )
                            : const SizedBox.shrink(
                                key: ValueKey('no_copy_crosshair'),
                              ),
                      ),
                    ),
                  ),
                ),

                if (isWide) ...[
                  // 2a. Desktop/Landscape Floating Left Sidebar
                  AnimatedPositioned(
                    duration: GmwMotion.stateChangeDuration,
                    curve: GmwMotion.stateChangeCurve,
                    top: topPadding + GmwSpacing.pageMargin,
                    bottom: bottomPadding + GmwSpacing.pageMargin,
                    left: _sidebarOpen
                        ? GmwSpacing.pageMargin
                        : -(_desktopSidebarWidth + GmwSpacing.pageMargin),
                    width: _desktopSidebarWidth,
                    child: Container(
                      key: const Key('desktop_sidebar'),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerLowest,
                        borderRadius: BorderRadius.circular(GmwRadii.xl),
                        border: Border.all(color: scheme.outlineVariant),
                        boxShadow: const [GmwShadows.floatingControl],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(GmwRadii.xl),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(
                                GmwSpacing.sheetPadding,
                                GmwSpacing.sheetPadding,
                                GmwSpacing.sheetPadding,
                                GmwSpacing.gutterMd,
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  const TopStatusBar(embedded: true),
                                  const SizedBox(height: GmwSpacing.gutterMd),
                                  _SheetTabSwitcher(
                                    activeTab: effectiveTab,
                                    showOfflineTab: !kIsWeb,
                                    onTabSelected: (tab) => ref
                                        .read(mapStateProvider.notifier)
                                        .setActiveSheetTab(tab),
                                  ),
                                ],
                              ),
                            ),
                            Divider(height: 1, color: scheme.outlineVariant),
                            Expanded(
                              child: SingleChildScrollView(
                                padding: const EdgeInsets.fromLTRB(
                                  GmwSpacing.sheetPadding,
                                  GmwSpacing.gutterLg,
                                  GmwSpacing.sheetPadding,
                                  GmwSpacing.gutterXl,
                                ),
                                child: buildTabContent(),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                  // 2b. Desktop Sidebar Collapse / Expand Toggle
                  AnimatedPositioned(
                    duration: GmwMotion.stateChangeDuration,
                    curve: GmwMotion.stateChangeCurve,
                    top: topPadding + GmwSpacing.pageMargin,
                    left: _sidebarOpen
                        ? GmwSpacing.pageMargin +
                              _desktopSidebarWidth +
                              GmwSpacing.gutterSm
                        : GmwSpacing.pageMargin,
                    child: _SidebarToggleButton(
                      isOpen: _sidebarOpen,
                      onPressed: () =>
                          setState(() => _sidebarOpen = !_sidebarOpen),
                    ),
                  ),

                  // 2c. Top-right North Arrow & GPS Locate controls
                  Positioned(
                    top: topPadding + GmwSpacing.pageMargin,
                    right: GmwSpacing.pageMargin,
                    child: mapControls,
                  ),

                  // 2d. Bottom-right basemap attribution & live coordinate copy pills
                  Positioned(
                    right: GmwSpacing.pageMargin,
                    bottom: bottomPadding + GmwSpacing.pageMargin,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const _MapAttributionChip(),
                        const SizedBox(width: GmwSpacing.gutterXs),
                        _CoordinatesCopyPill(onCopied: _triggerCopyCrosshair),
                      ],
                    ),
                  ),

                  // 2e. Floating Change Since <startYear> Timeline Bar
                  if (isAnimActive)
                    AnimatedPositioned(
                      duration: GmwMotion.stateChangeDuration,
                      curve: GmwMotion.stateChangeCurve,
                      left: _sidebarOpen
                          ? GmwSpacing.pageMargin +
                                _desktopSidebarWidth +
                                GmwSpacing.pageMargin
                          : GmwSpacing.pageMargin,
                      right: constraints.maxWidth >= 1360
                          ? 340.0
                          : GmwSpacing.pageMargin,
                      bottom: constraints.maxWidth >= 1360
                          ? bottomPadding + GmwSpacing.pageMargin
                          : bottomPadding + 52.0,
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 480),
                          child: const ChangeAnimationBar(),
                        ),
                      ),
                    ),

                  // 2f. Floating Custom Area Draw Bar / Analysis Progress Banner
                  if (isDrawingCustom || isAnalyzingCustom)
                    AnimatedPositioned(
                      duration: GmwMotion.stateChangeDuration,
                      curve: GmwMotion.stateChangeCurve,
                      left: _sidebarOpen
                          ? GmwSpacing.pageMargin +
                                _desktopSidebarWidth +
                                GmwSpacing.pageMargin
                          : GmwSpacing.pageMargin,
                      right: GmwSpacing.pageMargin,
                      bottom: bottomPadding + 52.0,
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 460),
                          child: isAnalyzingCustom
                              ? const CustomAreaProgressBanner()
                              : const CustomAreaDrawBar(),
                        ),
                      ),
                    ),
                ] else ...[
                  // 2. Top-right North Arrow & GPS Locate controls below search bar
                  Positioned(
                    top: topPadding + 76.0,
                    right: GmwSpacing.pageMargin,
                    child: mapControls,
                  ),

                  // 3. Bottom attribution & coordinate pills (or full-width Animation Bar) tracking above sheet
                  ValueListenableBuilder<double>(
                    valueListenable: _sheetExtent,
                    builder: (context, extent, child) {
                      final chipHeight = isAnimActive ? 172.0 : 32.0;
                      final upperBound = screenHeight > GmwSpacing.gutterLg
                          ? screenHeight
                          : GmwSpacing.gutterLg;
                      final maxBottom =
                          (screenHeight - topPadding - 140.0 - chipHeight)
                              .clamp(GmwSpacing.gutterLg, upperBound);
                      final desiredBottom =
                          (screenHeight * extent) + GmwSpacing.gutterMd;
                      final clampedBottom = desiredBottom.clamp(
                        GmwSpacing.gutterMd,
                        maxBottom,
                      );

                      if (isAnimActive) {
                        return Positioned(
                          left: GmwSpacing.pageMargin,
                          right: GmwSpacing.pageMargin,
                          bottom: clampedBottom,
                          child: const ChangeAnimationBar(),
                        );
                      }

                      if (isDrawingCustom || isAnalyzingCustom) {
                        return Positioned(
                          left: GmwSpacing.pageMargin,
                          right: GmwSpacing.pageMargin,
                          bottom: clampedBottom,
                          child: isAnalyzingCustom
                              ? const CustomAreaProgressBanner()
                              : const CustomAreaDrawBar(),
                        );
                      }

                      return Positioned(
                        left: GmwSpacing.pageMargin,
                        right: GmwSpacing.pageMargin,
                        bottom: clampedBottom,
                        child: child!,
                      );
                    },
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Flexible(child: _MapAttributionChip()),
                        const SizedBox(width: GmwSpacing.gutterXs),
                        _CoordinatesCopyPill(onCopied: _triggerCopyCrosshair),
                      ],
                    ),
                  ),

                  // 4. Draggable Bottom Sheet (Layers, Offline Regions, Overview)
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
                      _activeSheetScrollController = scrollController;
                      return Container(
                        decoration: BoxDecoration(
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(GmwRadii.xl),
                          ),
                          border: Border(
                            top: BorderSide(color: scheme.outlineVariant),
                          ),
                          boxShadow: const [GmwShadows.floatingControl],
                        ),
                        child: ClipRRect(
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(GmwRadii.xl),
                          ),
                          child: Material(
                            color: scheme.surfaceContainerLowest,
                            clipBehavior: Clip.antiAlias,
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
                                  activeTab: effectiveTab,
                                  showOfflineTab: !kIsWeb,
                                  onTabSelected: (tab) => ref
                                      .read(mapStateProvider.notifier)
                                      .setActiveSheetTab(tab),
                                ),
                                const SizedBox(height: GmwSpacing.gutterLg),
                                buildTabContent(),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),

                  // 5. Floating Top Status Bar (always on top for AOI dropdown)
                  const Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: SafeArea(bottom: false, child: TopStatusBar()),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _SidebarToggleButton extends StatelessWidget {
  const _SidebarToggleButton({required this.isOpen, required this.onPressed});

  final bool isOpen;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final label = isOpen ? 'Collapse panel' : 'Expand panel';

    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        label: label,
        child: Material(
          color: scheme.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(GmwRadii.md),
          child: InkWell(
            key: const Key('btn_sidebar_toggle'),
            borderRadius: BorderRadius.circular(GmwRadii.md),
            onTap: onPressed,
            child: Container(
              width: GmwSpacing.touchTarget,
              height: GmwSpacing.touchTarget,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(GmwRadii.md),
                border: Border.all(color: scheme.outlineVariant),
                boxShadow: const [GmwShadows.floatingControl],
              ),
              child: Icon(
                isOpen ? Icons.chevron_left : Icons.chevron_right,
                color: scheme.onSurface,
                size: 24,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SheetTabSwitcher extends StatelessWidget {
  const _SheetTabSwitcher({
    required this.activeTab,
    required this.onTabSelected,
    this.showOfflineTab = true,
  });

  final MapSheetTab activeTab;
  final ValueChanged<MapSheetTab> onTabSelected;
  final bool showOfflineTab;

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
          if (showOfflineTab)
            _TabPill(
              key: const Key('sheet_tab_offline'),
              label: 'Download',
              icon: Icons.download_for_offline_outlined,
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

/// Unobtrusive bottom-left attribution badge dynamically crediting the active
/// online or offline basemap provider and Global Mangrove Watch.
class _MapAttributionChip extends ConsumerWidget {
  const _MapAttributionChip();

  static const _basemapConfig = BasemapConfig.fromEnvironment();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final basemap = ref.watch(mapStateProvider.select((s) => s.basemap));
    final mosaicsEnabled = ref.watch(
      mapStateProvider.select(
        (s) => s.layer(GmwLayerId.monthlyMosaics).enabled,
      ),
    );
    final sentinel2Enabled = ref.watch(
      mapStateProvider.select(
        (s) => s.layer(GmwLayerId.sentinel2Cloudless).enabled,
      ),
    );
    final sentinel2Year = ref.watch(
      mapStateProvider.select(
        (s) => s.layer(GmwLayerId.sentinel2Cloudless).primaryPeriodValue,
      ),
    );
    final connectivity =
        ref.watch(connectivityStatusProvider).asData?.value ??
        ConnectivityService.initialStatus;
    final offlineSources = ref.watch(localPackPmTilesProvider).asData?.value;
    final hasOfflineBasemap = offlineSources?.basemap != null;
    final hasOfflineVectorBasemap = offlineSources?.vectorBasemap != null;

    final String baseCredit;
    if (connectivity == ConnectivityStatus.online) {
      baseCredit = switch (basemap) {
        BasemapMode.satellite =>
          _basemapConfig.hasMapboxToken
              ? '© Mapbox · © OSM'
              : 'EOxCloudless 2025 · Sentinel-2',
        BasemapMode.light || BasemapMode.dark => '© Protomaps · © OSM',
      };
    } else if (basemap == BasemapMode.satellite && hasOfflineBasemap) {
      baseCredit = 'EOxCloudless 2025 · Sentinel-2';
    } else if ((basemap == BasemapMode.light || basemap == BasemapMode.dark) &&
        hasOfflineVectorBasemap) {
      baseCredit = '© Protomaps · © OSM';
    } else {
      baseCredit = 'Global Mangrove Watch';
    }

    final showPlanetCredit =
        connectivity == ConnectivityStatus.online &&
        mosaicsEnabled &&
        _basemapConfig.hasPlanetTfoApiKey;
    final showSentinel2Credit =
        connectivity == ConnectivityStatus.online &&
        sentinel2Enabled &&
        !baseCredit.contains('EOxCloudless');
    final creditParts = <String>[
      if (showPlanetCredit) '© Planet Labs PBC',
      if (showSentinel2Credit)
        'EOxCloudless ${sentinel2Year ?? BasemapConfig.eoxLatestYear} · Sentinel-2',
      baseCredit,
    ];
    final shortCredit = creditParts.join(' · ');

    return Semantics(
      button: true,
      label: 'Map attribution: $shortCredit',
      child: Material(
        color: scheme.surfaceContainerLowest.withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(GmwRadii.full),
        child: InkWell(
          key: const Key('btn_map_attribution'),
          borderRadius: BorderRadius.circular(GmwRadii.full),
          onTap: () => _showAttributionDialog(context),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(GmwRadii.full),
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.7),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  size: 13,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    shortCredit,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurface,
                      fontSize: 10.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showAttributionDialog(BuildContext context) {
    final theme = Theme.of(context);
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Map Data & Attribution'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Global Mangrove Watch (GMW v4.1.12 & v4.0.23) · CC-BY-4.0',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: GmwSpacing.gutterSm),
            Text(
              'Online Satellite: © Mapbox, © OpenStreetMap contributors, © Maxar.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: GmwSpacing.gutterSm),
            Text(
              'EOxCloudless (2018–2025 annual mosaics & offline satellite fallback): https://cloudless.eox.at by EOX IT Services GmbH (Contains modified Copernicus Sentinel data) · CC BY-NC-SA 4.0.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: GmwSpacing.gutterSm),
            Text(
              'Light / Dark Vector Basemaps: Protomaps (BSD-3-Clause), © OpenStreetMap contributors (ODbL-1.0), Natural Earth.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: GmwSpacing.gutterSm),
            Text(
              'Monthly Satellite Mosaics: Imagery © Planet Labs PBC — Planet Tropical Forest Observatory (Non-Commercial Use). https://www.planet.com',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}

/// Compact floating pill showing live 4-decimal `lat, long` map center
/// coordinates and copying them to the clipboard on tap.
class _CoordinatesCopyPill extends ConsumerStatefulWidget {
  const _CoordinatesCopyPill({required this.onCopied});

  final VoidCallback onCopied;

  @override
  ConsumerState<_CoordinatesCopyPill> createState() =>
      _CoordinatesCopyPillState();
}

class _CoordinatesCopyPillState extends ConsumerState<_CoordinatesCopyPill> {
  bool _copied = false;
  Timer? _copiedResetTimer;

  @override
  void dispose() {
    _copiedResetTimer?.cancel();
    super.dispose();
  }

  Future<void> _copyCoordinates(String coords) async {
    await Clipboard.setData(ClipboardData(text: coords));
    if (!mounted) return;
    widget.onCopied();
    setState(() => _copied = true);
    _copiedResetTimer?.cancel();
    _copiedResetTimer = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) {
        setState(() => _copied = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final liveCenter = ref.watch(mapCenterProvider);
    final fallbackLat = ref.watch(
      mapStateProvider.select((s) => s.activeAoi.lat),
    );
    final fallbackLon = ref.watch(
      mapStateProvider.select((s) => s.activeAoi.lon),
    );
    final coordsText = formatCoordinatesLabel(
      lat: liveCenter?.lat ?? fallbackLat,
      lon: liveCenter?.lon ?? fallbackLon,
    );

    return Tooltip(
      message: 'Copy center coordinates (lat, long)',
      child: Semantics(
        button: true,
        label: 'Copy center coordinates: $coordsText',
        child: Material(
          color: scheme.surfaceContainerLowest.withValues(alpha: 0.88),
          borderRadius: BorderRadius.circular(GmwRadii.full),
          child: InkWell(
            key: const Key('btn_copy_coords'),
            borderRadius: BorderRadius.circular(GmwRadii.full),
            onTap: () => unawaited(_copyCoordinates(coordsText)),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(GmwRadii.full),
                border: Border.all(
                  color: scheme.outlineVariant.withValues(alpha: 0.7),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    coordsText,
                    key: const Key('map_center_coords'),
                    maxLines: 1,
                    style: GmwTheme.monoMd(scheme.onSurface)
                        .copyWith(fontSize: 10.5, height: 1.25),
                  ),
                  const SizedBox(width: 5),
                  Icon(
                    _copied ? Icons.check_rounded : Icons.content_copy_rounded,
                    size: 13,
                    color: _copied ? scheme.primary : scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Crisp high-contrast crosshair briefly displayed at map center when copying
/// coordinates so the user sees the exact point captured.
class _MapCenterCrosshair extends StatelessWidget {
  const _MapCenterCrosshair({super.key});

  @override
  Widget build(BuildContext context) {
    return const SizedBox(
      width: 28,
      height: 28,
      child: CustomPaint(painter: _CrosshairPainter()),
    );
  }
}

class _CrosshairPainter extends CustomPainter {
  const _CrosshairPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    const outer = 12.0;
    const gap = 4.0;

    final haloPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.92)
      ..strokeWidth = 4.0
      ..strokeCap = StrokeCap.round;
    final corePaint = Paint()
      ..color = const Color(0xFF111827)
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;

    void drawArms(Paint paint) {
      canvas
        ..drawLine(
          Offset(center.dx - outer, center.dy),
          Offset(center.dx - gap, center.dy),
          paint,
        )
        ..drawLine(
          Offset(center.dx + gap, center.dy),
          Offset(center.dx + outer, center.dy),
          paint,
        )
        ..drawLine(
          Offset(center.dx, center.dy - outer),
          Offset(center.dx, center.dy - gap),
          paint,
        )
        ..drawLine(
          Offset(center.dx, center.dy + gap),
          Offset(center.dx, center.dy + outer),
          paint,
        );
    }

    drawArms(haloPaint);
    canvas.drawCircle(
      center,
      3.0,
      Paint()..color = Colors.white.withValues(alpha: 0.92),
    );
    drawArms(corePaint);
    canvas.drawCircle(center, 1.5, Paint()..color = const Color(0xFF111827));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
