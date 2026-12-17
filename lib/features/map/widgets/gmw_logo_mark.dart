import 'package:material_ui/material_ui.dart';

/// Renders the Global Mangrove Watch 8-dot mangrove mark from `.stitch/main_map/code.html`.
class GmwLogoMark extends StatelessWidget {
  const GmwLogoMark({super.key, this.size = 24, this.color});

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final effectiveColor = color ?? Theme.of(context).colorScheme.primary;
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _GmwLogoMarkPainter(color: effectiveColor)),
    );
  }
}

class _GmwLogoMarkPainter extends CustomPainter {
  const _GmwLogoMarkPainter({required this.color});

  final Color color;

  // Normalized from the 36x49 SVG dot-arc in Stitch main_map/code.html.
  static const List<(double, double, double)> _dots = [
    (0.50, 0.93, 0.056),
    (0.50, 0.10, 0.101),
    (0.18, 0.24, 0.090),
    (0.11, 0.50, 0.079),
    (0.30, 0.74, 0.067),
    (0.73, 0.74, 0.067),
    (0.82, 0.24, 0.090),
    (0.89, 0.50, 0.079),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    for (final (cx, cy, r) in _dots) {
      canvas.drawCircle(
        Offset(cx * size.width, cy * size.height),
        r * size.shortestSide,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_GmwLogoMarkPainter oldDelegate) =>
      oldDelegate.color != color;
}
