import 'dart:math' as math;

import 'package:gmw_mobile/core/theme/gmw_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// Always-visible 48×48 dp North Arrow / Compass control that rotates live
/// with the map bearing and resets orientation to North-up on tap.
class NorthArrowButton extends StatelessWidget {
  const NorthArrowButton({
    super.key,
    required this.bearingDegrees,
    required this.onPressed,
  });

  final double bearingDegrees;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final normalized = ((bearingDegrees % 360) + 360) % 360;
    final isRotated = normalized > 0.5 && normalized < 359.5;

    return Semantics(
      button: true,
      label: 'North arrow, reset map orientation to North',
      child: _FieldFab(
        key: const Key('fab_north_arrow'),
        tooltip: 'Reset map orientation to North',
        backgroundColor: scheme.surfaceContainerLowest,
        foregroundColor: scheme.onSurface,
        borderColor: isRotated ? scheme.primary : scheme.outlineVariant,
        onPressed: onPressed,
        child: Transform.rotate(
          angle: -bearingDegrees * math.pi / 180.0,
          child: CustomPaint(
            size: const Size(26, 26),
            painter: _CompassNeedlePainter(
              northColor: GmwColors.alertRed,
              southColor: scheme.outline,
              pivotColor: scheme.surfaceContainerLowest,
            ),
          ),
        ),
      ),
    );
  }
}

class _CompassNeedlePainter extends CustomPainter {
  const _CompassNeedlePainter({
    required this.northColor,
    required this.southColor,
    required this.pivotColor,
  });

  final Color northColor;
  final Color southColor;
  final Color pivotColor;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final halfW = size.width * 0.22;

    // North triangle (red)
    final northPath = Path()
      ..moveTo(cx, 1.5)
      ..lineTo(cx + halfW, cy)
      ..lineTo(cx - halfW, cy)
      ..close();
    canvas.drawPath(northPath, Paint()..color = northColor);

    // South triangle (slate)
    final southPath = Path()
      ..moveTo(cx, size.height - 1.5)
      ..lineTo(cx + halfW, cy)
      ..lineTo(cx - halfW, cy)
      ..close();
    canvas.drawPath(southPath, Paint()..color = southColor);

    // Crisp center pivot dot
    canvas.drawCircle(Offset(cx, cy), 2.3, Paint()..color = pivotColor);
  }

  @override
  bool shouldRepaint(covariant _CompassNeedlePainter oldDelegate) {
    return oldDelegate.northColor != northColor ||
        oldDelegate.southColor != southColor ||
        oldDelegate.pivotColor != pivotColor;
  }
}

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
