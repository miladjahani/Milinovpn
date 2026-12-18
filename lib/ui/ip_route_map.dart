import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'mili_i18n.dart';

/// Lightweight, GPU-friendly animated Source → Destination vector world map
/// for the IP inspector card. Uses a [RepaintBoundary] and respects
/// [MediaQuery.disableAnimations] as well as the user's [motionEnabled] toggle
/// so it stays silky smooth even on low-end phones.
class IpRouteMap extends StatefulWidget {
  final double? originLat;
  final double? originLon;
  final String originLabel;
  final String originCountry;

  final double? destLat;
  final double? destLon;
  final String destLabel;
  final String destCountry;

  final String engineLabel;
  final bool connected;
  final bool motionEnabled;
  final double height;

  const IpRouteMap({
    super.key,
    this.originLat,
    this.originLon,
    required this.originLabel,
    required this.originCountry,
    this.destLat,
    this.destLon,
    required this.destLabel,
    required this.destCountry,
    required this.engineLabel,
    required this.connected,
    this.motionEnabled = true,
    this.height = 178,
  });

  /// Parses an ipinfo.io `"lat,lon"` coordinate string if present.
  static ({double lat, double lon})? parseLoc(String? loc) {
    if (loc == null || !loc.contains(',')) return null;
    final parts = loc.split(',');
    if (parts.length != 2) return null;
    final lat = double.tryParse(parts[0].trim());
    final lon = double.tryParse(parts[1].trim());
    if (lat == null || lon == null) return null;
    return (lat: lat, lon: lon);
  }

  /// Approximate capital coordinates for common origin/exit ISO-2 codes when
  /// exact latitude/longitude is not returned by an IP provider.
  static ({double lat, double lon})? coordsForCountry(String code) =>
      _countryCoords[code.trim().toUpperCase()];

  static const _countryCoords = <String, ({double lat, double lon})>{
    'IR': (lat: 35.69, lon: 51.39),
    'US': (lat: 39.04, lon: -77.49),
    'DE': (lat: 50.11, lon: 8.68),
    'NL': (lat: 52.37, lon: 4.90),
    'GB': (lat: 51.51, lon: -0.13),
    'FR': (lat: 48.86, lon: 2.35),
    'FI': (lat: 60.17, lon: 24.94),
    'SE': (lat: 59.33, lon: 18.07),
    'CH': (lat: 47.37, lon: 8.54),
    'AT': (lat: 48.21, lon: 16.37),
    'PL': (lat: 52.23, lon: 21.01),
    'IT': (lat: 45.46, lon: 9.19),
    'ES': (lat: 40.42, lon: -3.70),
    'TR': (lat: 41.01, lon: 28.98),
    'AE': (lat: 25.20, lon: 55.27),
    'QA': (lat: 25.29, lon: 51.53),
    'OM': (lat: 23.59, lon: 58.38),
    'AM': (lat: 40.18, lon: 44.51),
    'GE': (lat: 41.72, lon: 44.79),
    'CA': (lat: 43.65, lon: -79.38),
    'JP': (lat: 35.68, lon: 139.69),
    'SG': (lat: 1.35, lon: 103.82),
    'KR': (lat: 37.57, lon: 126.98),
    'HK': (lat: 22.32, lon: 114.17),
    'AU': (lat: -33.87, lon: 151.21),
    'IN': (lat: 19.08, lon: 72.88),
    'RU': (lat: 55.76, lon: 37.62),
    'UA': (lat: 50.45, lon: 30.52),
    'RO': (lat: 44.43, lon: 26.10),
    'BG': (lat: 42.70, lon: 23.32),
    'NO': (lat: 59.91, lon: 10.75),
    'DK': (lat: 55.68, lon: 12.57),
    'BE': (lat: 50.85, lon: 4.35),
    'CZ': (lat: 50.08, lon: 14.44),
    'IE': (lat: 53.35, lon: -6.26),
    'BR': (lat: -23.55, lon: -46.63),
    'ZA': (lat: -26.20, lon: 28.05),
  };

  @override
  State<IpRouteMap> createState() => _IpRouteMapState();
}

class _IpRouteMapState extends State<IpRouteMap>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2800),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant IpRouteMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncAnimation();
  }

  void _syncAnimation() {
    final reduce = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final shouldRun = widget.connected && widget.motionEnabled && !reduce;
    if (shouldRun && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!shouldRun && _controller.isAnimating) {
      _controller.stop();
      _controller.value = 0.65;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final origin =
        (widget.originLat != null && widget.originLon != null)
            ? (lat: widget.originLat!, lon: widget.originLon!)
            : IpRouteMap.coordsForCountry(widget.originCountry) ??
                  const (lat: 35.69, lon: 51.39);
    final dest =
        (widget.destLat != null && widget.destLon != null)
            ? (lat: widget.destLat!, lon: widget.destLon!)
            : IpRouteMap.coordsForCountry(widget.destCountry);

    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Container(
          height: widget.height,
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: scheme.outlineVariant.withValues(alpha: 0.45),
            ),
          ),
          child: Stack(
            children: [
              Positioned.fill(
                child: AnimatedBuilder(
                  animation: _controller,
                  builder: (context, _) => CustomPaint(
                    painter: _WorldRoutePainter(
                      originLat: origin.lat,
                      originLon: origin.lon,
                      destLat: dest?.lat,
                      destLon: dest?.lon,
                      progress: _controller.value,
                      connected: widget.connected,
                      landColor: scheme.onSurface.withValues(alpha: 0.10),
                      gridColor: scheme.outlineVariant.withValues(alpha: 0.22),
                      originColor: scheme.tertiary,
                      destColor: scheme.primary,
                      surfaceColor: scheme.surfaceContainerHigh,
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 10,
                left: 10,
                right: 10,
                child: Row(
                  children: [
                    _MapBadge(
                      icon: Symbols.my_location_rounded,
                      label: widget.originLabel,
                      color: scheme.tertiary,
                    ),
                    const SizedBox(width: 6),
                    Icon(
                      Symbols.arrow_forward_rounded,
                      size: 14,
                      color: scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: _MapBadge(
                        icon: Symbols.public_rounded,
                        label: widget.destLabel,
                        color: scheme.primary,
                      ),
                    ),
                  ],
                ),
              ),
              Positioned(
                bottom: 8,
                left: 10,
                right: 10,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _MapMetaChip(
                      text: widget.connected
                          ? MiliLocale.t('مسیر رمزنگاری‌شده فعال', 'Encrypted tunnel')
                          : MiliLocale.t('اتصال مستقیم', 'Direct route'),
                      accent: widget.connected
                          ? scheme.primary
                          : scheme.onSurfaceVariant,
                    ),
                    _MapMetaChip(
                      text: widget.engineLabel,
                      accent: scheme.secondary,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MapBadge extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;

  const _MapBadge({
    required this.icon,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: scheme.surface.withValues(alpha: 0.86),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: scheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MapMetaChip extends StatelessWidget {
  final String text;
  final Color accent;

  const _MapMetaChip({required this.text, required this.accent});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: scheme.surface.withValues(alpha: 0.82),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
          color: accent,
        ),
      ),
    );
  }
}

class _WorldRoutePainter extends CustomPainter {
  final double originLat;
  final double originLon;
  final double? destLat;
  final double? destLon;
  final double progress;
  final bool connected;
  final Color landColor;
  final Color gridColor;
  final Color originColor;
  final Color destColor;
  final Color surfaceColor;

  const _WorldRoutePainter({
    required this.originLat,
    required this.originLon,
    required this.destLat,
    required this.destLon,
    required this.progress,
    required this.connected,
    required this.landColor,
    required this.gridColor,
    required this.originColor,
    required this.destColor,
    required this.surfaceColor,
  });

  /// Equirectangular projection cropped to populated latitudes (-58..+76) for
  /// crisp continental visibility inside a compact card.
  Offset _project(double lat, double lon, Size size) {
    final x = ((lon + 180.0) / 360.0) * size.width;
    final normLat = (76.0 - lat.clamp(-58.0, 76.0)) / (76.0 + 58.0);
    final y = normLat * size.height;
    return Offset(x, y);
  }

  @override
  void paint(Canvas canvas, Size size) {
    // Subtle latitude/longitude graticule
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 0.7;
    for (final lat in const [-30.0, 0.0, 30.0, 60.0]) {
      final y = _project(lat, 0, size).dy;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
    for (final lon in const [-120.0, -60.0, 0.0, 60.0, 120.0]) {
      final x = _project(0, lon, size).dx;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }

    // Simplified vector continent silhouettes
    final landPaint = Paint()
      ..color = landColor
      ..style = PaintingStyle.fill;
    for (final poly in _continents) {
      final path = Path();
      for (var i = 0; i < poly.length; i++) {
        final pt = _project(poly[i].$1, poly[i].$2, size);
        if (i == 0) {
          path.moveTo(pt.dx, pt.dy);
        } else {
          path.lineTo(pt.dx, pt.dy);
        }
      }
      path.close();
      canvas.drawPath(path, landPaint);
    }

    final start = _project(originLat, originLon, size);
    final end = (destLat != null && destLon != null)
        ? _project(destLat!, destLon!, size)
        : null;

    if (end != null) {
      final mid = Offset((start.dx + end.dx) / 2, (start.dy + end.dy) / 2);
      final dist = (end - start).distance;
      final lift = math.min(size.height * 0.38, math.max(18.0, dist * 0.26));
      final ctrl = Offset(mid.dx, math.max(14.0, mid.dy - lift));

      final arcPath = Path()
        ..moveTo(start.dx, start.dy)
        ..quadraticBezierTo(ctrl.dx, ctrl.dy, end.dx, end.dy);

      // Base route arc
      final baseArcPaint = Paint()
        ..color = destColor.withValues(alpha: connected ? 0.35 : 0.22)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round;
      canvas.drawPath(arcPath, baseArcPaint);

      // Animated traveling signal highlight along the curve
      if (connected) {
        final t = progress;
        final pulsePt = _quadBezier(start, ctrl, end, t);
        final tailT = math.max(0.0, t - 0.18);
        final tailPt = _quadBezier(start, ctrl, end, tailT);

        final trailPaint = Paint()
          ..shader = LinearGradient(
            colors: [
              destColor.withValues(alpha: 0.0),
              destColor,
            ],
          ).createShader(Rect.fromPoints(tailPt, pulsePt))
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(tailPt, pulsePt, trailPaint);

        canvas.drawCircle(
          pulsePt,
          5.5,
          Paint()..color = destColor.withValues(alpha: 0.24),
        );
        canvas.drawCircle(pulsePt, 2.8, Paint()..color = destColor);
      }

      // Destination marker
      _drawPin(canvas, end, destColor, pulse: connected ? progress : 0);
    }

    // Origin marker
    _drawPin(canvas, start, originColor, pulse: 0);
  }

  void _drawPin(
    Canvas canvas,
    Offset pt,
    Color color, {
    required double pulse,
  }) {
    if (pulse > 0) {
      final ringRadius = 5.0 + pulse * 11.0;
      canvas.drawCircle(
        pt,
        ringRadius,
        Paint()
          ..color = color.withValues(alpha: (1.0 - pulse) * 0.35)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4,
      );
    }
    canvas.drawCircle(pt, 5.2, Paint()..color = surfaceColor);
    canvas.drawCircle(pt, 3.6, Paint()..color = color);
  }

  Offset _quadBezier(Offset p0, Offset p1, Offset p2, double t) {
    final u = 1.0 - t;
    return Offset(
      u * u * p0.dx + 2 * u * t * p1.dx + t * t * p2.dx,
      u * u * p0.dy + 2 * u * t * p1.dy + t * t * p2.dy,
    );
  }

  @override
  bool shouldRepaint(covariant _WorldRoutePainter old) =>
      old.progress != progress ||
      old.originLat != originLat ||
      old.originLon != originLon ||
      old.destLat != destLat ||
      old.destLon != destLon ||
      old.connected != connected;

  // Compact simplified polygons (lat, lon) for major landmasses.
  static const _continents = <List<(double, double)>>[
    // North America
    [
      (68, -162), (70, -135), (60, -95), (52, -56), (43, -65),
      (30, -81), (25, -81), (22, -97), (15, -86), (10, -83),
      (16, -98), (32, -117), (48, -125), (60, -148),
    ],
    // South America
    [
      (11, -74), (6, -54), (-6, -35), (-23, -43), (-38, -58),
      (-54, -68), (-42, -74), (-18, -71), (-4, -81),
    ],
    // Europe
    [
      (36, -9), (44, -9), (49, -4), (58, 6), (70, 20), (68, 42),
      (56, 42), (46, 38), (41, 28), (37, 22), (44, 13), (38, 15), (36, -5),
    ],
    // Africa
    [
      (35, -6), (37, 10), (31, 32), (12, 44), (11, 51), (-4, 40),
      (-26, 33), (-34, 20), (-18, 12), (4, 9), (5, -8), (15, -17),
    ],
    // Asia
    [
      (42, 28), (42, 44), (30, 48), (22, 60), (24, 68), (8, 77),
      (22, 91), (10, 99), (1, 104), (12, 109), (22, 114), (32, 122),
      (41, 129), (54, 140), (66, 170), (72, 130), (70, 70), (60, 48),
    ],
    // Australia
    [
      (-12, 131), (-14, 143), (-28, 153), (-38, 147), (-35, 117), (-22, 114),
    ],
  ];
}
