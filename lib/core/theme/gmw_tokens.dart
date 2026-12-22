import 'package:material_ui/material_ui.dart';

/// Semantic, mode-agnostic brand & geospatial data colors from DESIGN.md.
abstract final class GmwColors {
  static const Color mangroveExtent = Color(0xFF006A65);
  static const Color mangroveExtent2020 = Color(0xFF00C5BD);
  static const Color mangroveGain = Color(0xFFA6CB10);
  static const Color mangroveLoss = Color(0xFFEB6240);
  static const Color tidalMarsh = Color(0xFFC8A96A);
  static const Color brandOcean = Color(0xFF12689B);
  static const Color brandLime = Color(0xFFD6E029);
  static const Color brandSlate = Color(0xFF728B92);

  static const Color alertYellow = Color(0xFFF5C400);
  static const Color alertAmber = Color(0xFFD97706);
  static const Color alertOrange = Color(0xFFEA580C);
  static const Color alertRed = Color(0xFFDC2626);
  static const Color alertMagenta = Color(0xFFA21CAF);

  static const Color statusOffline = Color(0xFF006A65);
  static const Color statusOfflineBg = Color(0xFFE0F7F5);
}

/// ThemeExtension exposing semantic GMW map/alert/status colors via `Theme.of(context)`.
@immutable
class GmwSemanticColors extends ThemeExtension<GmwSemanticColors> {
  const GmwSemanticColors({
    required this.mangroveExtent,
    required this.mangroveGain,
    required this.brandOcean,
    required this.brandLime,
    required this.brandSlate,
    required this.alertYellow,
    required this.alertAmber,
    required this.alertOrange,
    required this.alertRed,
    required this.alertMagenta,
    required this.statusOffline,
    required this.statusOfflineBg,
  });

  static const GmwSemanticColors standard = GmwSemanticColors(
    mangroveExtent: GmwColors.mangroveExtent,
    mangroveGain: GmwColors.mangroveGain,
    brandOcean: GmwColors.brandOcean,
    brandLime: GmwColors.brandLime,
    brandSlate: GmwColors.brandSlate,
    alertYellow: GmwColors.alertYellow,
    alertAmber: GmwColors.alertAmber,
    alertOrange: GmwColors.alertOrange,
    alertRed: GmwColors.alertRed,
    alertMagenta: GmwColors.alertMagenta,
    statusOffline: GmwColors.statusOffline,
    statusOfflineBg: GmwColors.statusOfflineBg,
  );

  final Color mangroveExtent;
  final Color mangroveGain;
  final Color brandOcean;
  final Color brandLime;
  final Color brandSlate;
  final Color alertYellow;
  final Color alertAmber;
  final Color alertOrange;
  final Color alertRed;
  final Color alertMagenta;
  final Color statusOffline;
  final Color statusOfflineBg;

  @override
  GmwSemanticColors copyWith({
    Color? mangroveExtent,
    Color? mangroveGain,
    Color? brandOcean,
    Color? brandLime,
    Color? brandSlate,
    Color? alertYellow,
    Color? alertAmber,
    Color? alertOrange,
    Color? alertRed,
    Color? alertMagenta,
    Color? statusOffline,
    Color? statusOfflineBg,
  }) {
    return GmwSemanticColors(
      mangroveExtent: mangroveExtent ?? this.mangroveExtent,
      mangroveGain: mangroveGain ?? this.mangroveGain,
      brandOcean: brandOcean ?? this.brandOcean,
      brandLime: brandLime ?? this.brandLime,
      brandSlate: brandSlate ?? this.brandSlate,
      alertYellow: alertYellow ?? this.alertYellow,
      alertAmber: alertAmber ?? this.alertAmber,
      alertOrange: alertOrange ?? this.alertOrange,
      alertRed: alertRed ?? this.alertRed,
      alertMagenta: alertMagenta ?? this.alertMagenta,
      statusOffline: statusOffline ?? this.statusOffline,
      statusOfflineBg: statusOfflineBg ?? this.statusOfflineBg,
    );
  }

  @override
  GmwSemanticColors lerp(ThemeExtension<GmwSemanticColors>? other, double t) {
    if (other is! GmwSemanticColors) return this;
    return GmwSemanticColors(
      mangroveExtent: Color.lerp(mangroveExtent, other.mangroveExtent, t)!,
      mangroveGain: Color.lerp(mangroveGain, other.mangroveGain, t)!,
      brandOcean: Color.lerp(brandOcean, other.brandOcean, t)!,
      brandLime: Color.lerp(brandLime, other.brandLime, t)!,
      brandSlate: Color.lerp(brandSlate, other.brandSlate, t)!,
      alertYellow: Color.lerp(alertYellow, other.alertYellow, t)!,
      alertAmber: Color.lerp(alertAmber, other.alertAmber, t)!,
      alertOrange: Color.lerp(alertOrange, other.alertOrange, t)!,
      alertRed: Color.lerp(alertRed, other.alertRed, t)!,
      alertMagenta: Color.lerp(alertMagenta, other.alertMagenta, t)!,
      statusOffline: Color.lerp(statusOffline, other.statusOffline, t)!,
      statusOfflineBg: Color.lerp(statusOfflineBg, other.statusOfflineBg, t)!,
    );
  }
}

/// 4px/8px spatial grid tokens from DESIGN.md.
abstract final class GmwSpacing {
  static const double gutterXs = 4.0;
  static const double gutterSm = 8.0;
  static const double gutterMd = 12.0;
  static const double gutterLg = 16.0;
  static const double gutterXl = 24.0;
  static const double touchTarget = 48.0;
  static const double sheetPadding = 20.0;
  static const double pageMargin = 16.0;
}

/// Material 3 rounded geometry tokens from DESIGN.md.
abstract final class GmwRadii {
  static const double sm = 8.0;
  static const double md = 12.0;
  static const double lg = 16.0;
  static const double xl = 24.0;
  static const double full = 9999.0;
}

/// Motion duration & easing tokens from DESIGN.md.
abstract final class GmwMotion {
  static const Duration stateChangeDuration = Duration(milliseconds: 100);
  static const Curve stateChangeCurve = Curves.easeOut;

  static const Duration surfaceEnterDuration = Duration(milliseconds: 250);
  static const Curve surfaceEnterCurve = Cubic(0.2, 0.0, 0.0, 1.0);

  static const Duration surfaceExitDuration = Duration(milliseconds: 150);
  static const Curve surfaceExitCurve = Cubic(0.3, 0.0, 1.0, 1.0);
}

/// Grounded ambient shadow for floating controls over satellite imagery.
abstract final class GmwShadows {
  static const BoxShadow floatingControl = BoxShadow(
    color: Color(0x2E0F172A),
    blurRadius: 16,
    offset: Offset(0, 4),
  );
}
