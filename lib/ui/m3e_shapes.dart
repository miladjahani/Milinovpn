import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Material 3 Expressive organic icon & container shapes.
enum M3eIconShape {
  squircle('مربع نرم', 'Squircle'),
  circle('دایره', 'Circle'),
  gem('نگین', 'Gem'),
  arch('قوس', 'Arch'),
  flower('گل', 'Flower'),
  clover('شبدر', 'Clover'),
  cookie('کوکی', 'Cookie'),
  pebble('سنگریزه', 'Pebble');

  final String labelFa;
  final String labelEn;
  const M3eIconShape(this.labelFa, this.labelEn);
}

/// Builds a smooth, high-resolution vector [Path] for [shape] fitting [size].
Path m3eShapePath(M3eIconShape shape, Size size) {
  final w = size.width;
  final h = size.height;
  final cx = w / 2;
  final cy = h / 2;
  final r = math.min(w, h) / 2;

  switch (shape) {
    case M3eIconShape.circle:
      return Path()..addOval(Rect.fromCircle(center: Offset(cx, cy), radius: r));

    case M3eIconShape.squircle:
      return _superellipse(cx, cy, r, r, 4.2);

    case M3eIconShape.gem:
      // Soft rounded diamond / gem (45° rotated superellipse).
      return _rotatedSuperellipse(cx, cy, r * 0.96, 3.2, math.pi / 4);

    case M3eIconShape.arch:
      // Domed arch: semicircular top, gently rounded rectangular base.
      final path = Path();
      final br = r * 0.34;
      path.moveTo(cx - r, cy);
      path.arcToPoint(
        Offset(cx + r, cy),
        radius: Radius.circular(r),
        clockwise: true,
      );
      path.lineTo(cx + r, cy + r - br);
      path.quadraticBezierTo(cx + r, cy + r, cx + r - br, cy + r);
      path.lineTo(cx - r + br, cy + r);
      path.quadraticBezierTo(cx - r, cy + r, cx - r, cy + r - br);
      path.close();
      return path;

    case M3eIconShape.flower:
      // 8-petal soft M3E flower.
      return _scallop(cx, cy, r, lobes: 8, depth: 0.14);

    case M3eIconShape.clover:
      // 4-leaf rounded clover.
      return _scallop(cx, cy, r, lobes: 4, depth: 0.19, phase: math.pi / 4);

    case M3eIconShape.cookie:
      // 9-sided playful M3E cookie.
      return _scallop(cx, cy, r, lobes: 9, depth: 0.085);

    case M3eIconShape.pebble:
      // Organic slightly asymmetrical river pebble.
      final path = Path();
      const steps = 64;
      for (var i = 0; i <= steps; i++) {
        final t = (i / steps) * math.pi * 2;
        final mod = 1.0 + 0.075 * math.cos(2 * t - 0.5) + 0.045 * math.sin(3 * t + 0.4);
        final x = cx + r * 0.90 * mod * math.cos(t);
        final y = cy + r * 0.90 * mod * math.sin(t);
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      path.close();
      return path;
  }
}

Path _superellipse(double cx, double cy, double rx, double ry, double n) {
  final path = Path();
  const steps = 64;
  final exp = 2.0 / n;
  for (var i = 0; i <= steps; i++) {
    final t = (i / steps) * math.pi * 2;
    final ct = math.cos(t);
    final st = math.sin(t);
    final x = cx + rx * (ct >= 0 ? 1 : -1) * math.pow(ct.abs(), exp);
    final y = cy + ry * (st >= 0 ? 1 : -1) * math.pow(st.abs(), exp);
    if (i == 0) {
      path.moveTo(x, y);
    } else {
      path.lineTo(x, y);
    }
  }
  path.close();
  return path;
}

Path _rotatedSuperellipse(
  double cx,
  double cy,
  double r,
  double n,
  double angle,
) {
  final path = Path();
  const steps = 64;
  final exp = 2.0 / n;
  final ca = math.cos(angle);
  final sa = math.sin(angle);
  for (var i = 0; i <= steps; i++) {
    final t = (i / steps) * math.pi * 2;
    final ct = math.cos(t);
    final st = math.sin(t);
    final lx = r * (ct >= 0 ? 1 : -1) * math.pow(ct.abs(), exp);
    final ly = r * (st >= 0 ? 1 : -1) * math.pow(st.abs(), exp);
    final x = cx + lx * ca - ly * sa;
    final y = cy + lx * sa + ly * ca;
    if (i == 0) {
      path.moveTo(x, y);
    } else {
      path.lineTo(x, y);
    }
  }
  path.close();
  return path;
}

Path _scallop(
  double cx,
  double cy,
  double r, {
  required int lobes,
  required double depth,
  double phase = 0,
}) {
  final path = Path();
  final steps = lobes * 14;
  final baseR = r * (1.0 - depth * 0.5);
  for (var i = 0; i <= steps; i++) {
    final t = (i / steps) * math.pi * 2;
    final rr = baseR + r * depth * 0.5 * math.cos(lobes * t + phase);
    final x = cx + rr * math.cos(t);
    final y = cy + rr * math.sin(t);
    if (i == 0) {
      path.moveTo(x, y);
    } else {
      path.lineTo(x, y);
    }
  }
  path.close();
  return path;
}

class M3eShapeClipper extends CustomClipper<Path> {
  final M3eIconShape shape;
  const M3eShapeClipper(this.shape);

  @override
  Path getClip(Size size) => m3eShapePath(shape, size);

  @override
  bool shouldReclip(M3eShapeClipper oldClipper) => oldClipper.shape != shape;
}

class _M3eShapePainter extends CustomPainter {
  final M3eIconShape shape;
  final Color fill;
  final Color? borderColor;
  final double borderWidth;

  const _M3eShapePainter({
    required this.shape,
    required this.fill,
    this.borderColor,
    this.borderWidth = 0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final path = m3eShapePath(shape, size);
    canvas.drawPath(
      path,
      Paint()
        ..color = fill
        ..style = PaintingStyle.fill
        ..isAntiAlias = true,
    );
    if (borderColor != null && borderWidth > 0) {
      canvas.drawPath(
        path,
        Paint()
          ..color = borderColor!
          ..style = PaintingStyle.stroke
          ..strokeWidth = borderWidth
          ..isAntiAlias = true,
      );
    }
  }

  @override
  bool shouldRepaint(_M3eShapePainter old) =>
      old.shape != shape ||
      old.fill != fill ||
      old.borderColor != borderColor ||
      old.borderWidth != borderWidth;
}

/// Renders an icon seated cleanly inside the user's chosen Material 3 Expressive shape.
class M3eShapeBadge extends StatelessWidget {
  final M3eIconShape shape;
  final IconData? icon;
  final Widget? child;
  final double size;
  final double iconSize;
  final Color? fill;
  final Color? backgroundColor;
  final Color? iconColor;
  final Color? borderColor;
  final double borderWidth;

  const M3eShapeBadge({
    super.key,
    required this.shape,
    this.icon,
    this.child,
    this.size = 42,
    this.iconSize = 20,
    this.fill,
    this.backgroundColor,
    this.iconColor,
    this.borderColor,
    this.borderWidth = 1.0,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final resolvedFill = fill ?? backgroundColor ?? scheme.primaryContainer;
    final resolvedIconColor = iconColor ?? scheme.primary;
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _M3eShapePainter(
          shape: shape,
          fill: resolvedFill,
          borderColor: borderColor,
          borderWidth: borderColor != null ? borderWidth : 0,
        ),
        child: Center(
          child: child ??
              (icon != null
                  ? Icon(icon, size: iconSize, color: resolvedIconColor, fill: 1)
                  : null),
        ),
      ),
    );
  }
}

/// Subtle oversized organic shape watermark anchored inside Expressive Bento tiles.
class M3eWatermarkShape extends StatelessWidget {
  final M3eIconShape shape;
  final Color color;
  final double size;

  const M3eWatermarkShape({
    super.key,
    required this.shape,
    required this.color,
    this.size = 110,
  });

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _M3eShapePainter(shape: shape, fill: color),
        ),
      ),
    );
  }
}

/// Animated M3E wavy indicator line (used under the connect control and inside
/// theme preview cards, with optional live ping-based coloring).
class M3eWavyLine extends StatelessWidget {
  final Color color;
  final double phase;
  final double strokeWidth;
  final double amplitude;
  final double wavelength;
  final double height;

  const M3eWavyLine({
    super.key,
    required this.color,
    this.phase = 0,
    this.strokeWidth = 3.0,
    this.amplitude = 3.5,
    this.wavelength = 22.0,
    this.height = 14.0,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _M3eWavePainter(
          color: color,
          phase: phase,
          strokeWidth: strokeWidth,
          amplitude: amplitude,
          wavelength: wavelength,
        ),
      ),
    );
  }
}

class _M3eWavePainter extends CustomPainter {
  final Color color;
  final double phase;
  final double strokeWidth;
  final double amplitude;
  final double wavelength;

  const _M3eWavePainter({
    required this.color,
    required this.phase,
    required this.strokeWidth,
    required this.amplitude,
    required this.wavelength,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path();
    final midY = size.height / 2;
    const step = 2.0;
    for (double x = 0; x <= size.width; x += step) {
      final y = midY + math.sin((x / wavelength) * math.pi * 2 + phase) * amplitude;
      if (x == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        ..isAntiAlias = true,
    );
  }

  @override
  bool shouldRepaint(_M3eWavePainter old) =>
      old.color != color ||
      old.phase != phase ||
      old.strokeWidth != strokeWidth ||
      old.amplitude != amplitude;
}
