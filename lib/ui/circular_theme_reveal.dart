import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Zero-dependency Telegram / Ducker-style circular reveal transition when
/// switching between Light and Dark themes.
///
/// Captures the current screen frame via [RepaintBoundary], invokes [onToggle]
/// to switch the theme underneath, and expands a circular clip mask outward
/// from the exact tap point to reveal the new theme smoothly.
class CircularThemeReveal extends StatefulWidget {
  final Widget child;

  const CircularThemeReveal({super.key, required this.child});

  static CircularThemeRevealState? of(BuildContext context) =>
      context.findAncestorStateOfType<CircularThemeRevealState>();

  @override
  State<CircularThemeReveal> createState() => CircularThemeRevealState();
}

class CircularThemeRevealState extends State<CircularThemeReveal>
    with SingleTickerProviderStateMixin {
  final GlobalKey _boundaryKey = GlobalKey();
  late final AnimationController _controller;
  ui.Image? _snapshot;
  Offset _origin = Offset.zero;
  bool _animating = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          _clearSnapshot();
        }
      });
  }

  void _clearSnapshot() {
    final old = _snapshot;
    _snapshot = null;
    _animating = false;
    if (mounted) setState(() {});
    old?.dispose();
  }

  @override
  void dispose() {
    _controller.dispose();
    _snapshot?.dispose();
    super.dispose();
  }

  /// Triggers a circular reveal expanding from the center of [originContext].
  Future<void> toggleFromContext(
    BuildContext originContext, {
    required VoidCallback onToggle,
  }) async {
    Offset origin = Offset.zero;
    final box = originContext.findRenderObject() as RenderBox?;
    if (box != null && box.hasSize) {
      origin = box.localToGlobal(box.size.center(Offset.zero));
    }
    await toggle(origin: origin, onToggle: onToggle);
  }

  /// Triggers a circular reveal expanding from [origin].
  Future<void> toggle({
    required Offset origin,
    required VoidCallback onToggle,
  }) async {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduceMotion || _animating) {
      onToggle();
      return;
    }
    try {
      final boundary =
          _boundaryKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) {
        onToggle();
        return;
      }
      final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2.0;
      final captured = await boundary.toImage(pixelRatio: dpr.clamp(1.0, 2.5));
      if (!mounted) {
        captured.dispose();
        return;
      }
      setState(() {
        _snapshot?.dispose();
        _snapshot = captured;
        _origin = origin;
        _animating = true;
      });
      onToggle();
      _controller.forward(from: 0);
    } catch (_) {
      onToggle();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          key: _boundaryKey,
          child: widget.child,
        ),
        if (_snapshot != null)
          IgnorePointer(
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                final t = Curves.easeInOutCubic.transform(_controller.value);
                return ClipPath(
                  clipper: _InvertedCircleClipper(
                    center: _origin,
                    progress: t,
                  ),
                  child: RawImage(
                    image: _snapshot,
                    fit: BoxFit.fill,
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}

/// Clips away an expanding circle from [center] so the old-theme snapshot
/// peels away smoothly to reveal the new theme underneath.
class _InvertedCircleClipper extends CustomClipper<Path> {
  final Offset center;
  final double progress;

  const _InvertedCircleClipper({
    required this.center,
    required this.progress,
  });

  @override
  Path getClip(Size size) {
    final dx = math.max(center.dx, size.width - center.dx);
    final dy = math.max(center.dy, size.height - center.dy);
    final maxRadius = math.sqrt(dx * dx + dy * dy) + 16;
    final radius = maxRadius * progress;

    final path = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addOval(Rect.fromCircle(center: center, radius: radius));
    return path;
  }

  @override
  bool shouldReclip(_InvertedCircleClipper old) =>
      old.progress != progress || old.center != center;
}
