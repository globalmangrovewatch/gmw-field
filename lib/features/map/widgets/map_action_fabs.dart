import 'package:material_ui/material_ui.dart';
import 'package:gmw_mobile/core/theme/gmw_tokens.dart';

/// Right-side thumb-zone floating action buttons (48x48dp minimum touch targets).
class MapActionFabs extends StatelessWidget {
  const MapActionFabs({
    super.key,
    required this.isLocating,
    required this.onLocatePressed,
    required this.onLayersPressed,
    required this.onOfflineRegionsPressed,
  });

  final bool isLocating;
  final VoidCallback onLocatePressed;
  final VoidCallback onLayersPressed;
  final VoidCallback onOfflineRegionsPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _FieldFab(
          key: const Key('fab_gps_locate'),
          tooltip: 'Center map on GPS location',
          backgroundColor: scheme.surfaceContainerLowest,
          foregroundColor: isLocating ? scheme.primary : scheme.onSurface,
          borderColor: isLocating ? scheme.primary : scheme.outlineVariant,
          onPressed: isLocating ? null : onLocatePressed,
          child: isLocating
              ? SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: scheme.primary,
                  ),
                )
              : const Icon(Icons.my_location, size: 22),
        ),
        const SizedBox(height: GmwSpacing.gutterMd),
        _FieldFab(
          key: const Key('fab_layers'),
          tooltip: 'Open map layers',
          backgroundColor: scheme.surfaceContainerLowest,
          foregroundColor: scheme.onSurface,
          borderColor: scheme.outlineVariant,
          onPressed: onLayersPressed,
          child: const Icon(Icons.layers_outlined, size: 22),
        ),
        const SizedBox(height: GmwSpacing.gutterMd),
        _FieldFab(
          key: const Key('fab_offline_regions'),
          tooltip: 'Open offline regions',
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
          borderColor: scheme.primary,
          onPressed: onOfflineRegionsPressed,
          child: const Icon(Icons.download_for_offline_outlined, size: 22),
        ),
      ],
    );
  }
}

class _FieldFab extends StatelessWidget {
  const _FieldFab({
    super.key,
    required this.tooltip,
    required this.backgroundColor,
    required this.foregroundColor,
    required this.borderColor,
    required this.onPressed,
    required this.child,
  });

  final String tooltip;
  final Color backgroundColor;
  final Color foregroundColor;
  final Color borderColor;
  final VoidCallback? onPressed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: backgroundColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(GmwRadii.md),
          side: BorderSide(color: borderColor),
        ),
        elevation: 4,
        shadowColor: const Color(0x2E0F172A),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(GmwRadii.md),
          child: SizedBox(
            width: GmwSpacing.touchTarget,
            height: GmwSpacing.touchTarget,
            child: IconTheme(
              data: IconThemeData(color: foregroundColor),
              child: Center(child: child),
            ),
          ),
        ),
      ),
    );
  }
}
