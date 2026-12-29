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
          child: RepaintBoundary(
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

/// 48x48dp GPS Locate button positioned directly below the North Arrow.
class GpsLocateButton extends StatelessWidget {
  const GpsLocateButton({
    super.key,
    required this.isLocating,
    required this.onPressed,
  });

  final bool isLocating;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return _FieldFab(
      key: const Key('fab_gps_locate'),
      tooltip: 'Center map on GPS location',
      backgroundColor: scheme.surfaceContainerLowest,
      foregroundColor: isLocating ? scheme.primary : scheme.onSurface,
      borderColor: isLocating ? scheme.primary : scheme.outlineVariant,
      onPressed: isLocating ? null : onPressed,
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
    );
  }
}

/// 48x48dp floating button to draw or upload a custom area for analysis.
class CustomAreaDrawButton extends StatelessWidget {
  const CustomAreaDrawButton({
    super.key,
    required this.isDrawing,
    required this.onPressed,
  });

  final bool isDrawing;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Semantics(
      button: true,
      label: 'Analyze custom area',
      child: _FieldFab(
        key: const Key('btn_custom_area_draw'),
        tooltip: 'Analyze custom area',
        backgroundColor: isDrawing
            ? scheme.primaryContainer
            : scheme.surfaceContainerLowest,
        foregroundColor: isDrawing ? scheme.primary : scheme.onSurface,
        borderColor: isDrawing ? scheme.primary : scheme.outlineVariant,
        onPressed: onPressed,
        child: const Icon(Icons.polyline_outlined, size: 22),
      ),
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
