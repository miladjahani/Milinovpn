import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'm3e_shapes.dart';
import 'theme.dart';

/// Item placed inside [MiliStaggeredBentoGrid].
class MiliStaggeredBentoItem {
  final String id;

  /// Number of columns occupied (`1` = half width, `2` = full width).
  final int spanCols;

  /// Exact pixel height of this tile in the 2D bin-packed grid.
  final double height;

  final Widget child;

  const MiliStaggeredBentoItem({
    required this.id,
    required this.spanCols,
    required this.height,
    required this.child,
  });
}

/// True 2-column RTL-aware staggered Bento grid with zero empty holes.
///
/// A tall `1×2` card sits cleanly beside two stacked `1×1` cards, and every
/// reorder or resize animates smoothly with [AnimatedPositioned].
class MiliStaggeredBentoGrid extends StatelessWidget {
  final List<MiliStaggeredBentoItem> items;
  final double gap;
  final bool animate;

  const MiliStaggeredBentoGrid({
    super.key,
    required this.items,
    this.gap = 12,
    this.animate = true,
  });

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final design = MiliDesignTheme.of(context);
    final duration = (animate && !reduceMotion)
        ? design.scaledDuration(260)
        : Duration.zero;

    return LayoutBuilder(
      builder: (context, constraints) {
        final fullWidth = constraints.maxWidth;
        final colWidth = (fullWidth - gap) / 2;
        final colY = <double>[0.0, 0.0];
        final positioned = <Widget>[];

        for (final item in items) {
          final isFull = item.spanCols >= 2;
          double left;
          double top;
          double width;

          if (isFull) {
            top = math.max(colY[0], colY[1]);
            left = 0;
            width = fullWidth;
            final nextY = top + item.height + gap;
            colY[0] = nextY;
            colY[1] = nextY;
          } else {
            // Pick the shorter column (in RTL, logical column 0 is on the right).
            final logicalCol = colY[0] <= colY[1] ? 0 : 1;
            top = colY[logicalCol];
            final visualCol = isRtl ? (1 - logicalCol) : logicalCol;
            left = visualCol * (colWidth + gap);
            width = colWidth;
            colY[logicalCol] = top + item.height + gap;
          }

          positioned.add(
            AnimatedPositioned(
              key: ValueKey('bento-pos-${item.id}'),
              duration: duration,
              curve: Curves.easeOutCubic,
              left: left,
              top: top,
              width: width,
              height: item.height,
              child: item.child,
            ),
          );
        }

        final totalHeight = math.max(0.0, math.max(colY[0], colY[1]) - gap);
        return AnimatedContainer(
          duration: duration,
          curve: Curves.easeOutCubic,
          width: fullWidth,
          height: totalHeight,
          child: Stack(
            clipBehavior: Clip.none,
            children: positioned,
          ),
        );
      },
    );
  }
}

/// Expressive Bento latching slide-to-connect toggle capsule.
///
/// - Zero text inside the track for a clean, tactile hardware-switch feel.
/// - Latches on the connected end (LEFT in RTL, RIGHT in LTR) while connected,
///   and returns to the resting end (RIGHT in RTL, LEFT in LTR) when disconnected.
/// - Distinct theme-coordinated ON / Connecting / OFF visual states.
class MiliSlideToConnectBar extends StatefulWidget {
  final bool connected;
  final bool busy;
  final bool canCancel;
  final int? pingMs;
  final VoidCallback onToggle;

  const MiliSlideToConnectBar({
    super.key,
    required this.connected,
    required this.busy,
    required this.onToggle,
    this.canCancel = false,
    this.pingMs,
  });

  @override
  State<MiliSlideToConnectBar> createState() => _MiliSlideToConnectBarState();
}

class _MiliSlideToConnectBarState extends State<MiliSlideToConnectBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _waveCtrl;
  late double _position;
  bool _dragging = false;

  double get _restPosition => widget.connected ? 1.0 : 0.0;

  @override
  void initState() {
    super.initState();
    _position = _restPosition;
    _waveCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    );
    if (widget.busy) {
      _waveCtrl.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant MiliSlideToConnectBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_dragging && oldWidget.connected != widget.connected) {
      _position = _restPosition;
    }
    if (widget.busy) {
      if (!_waveCtrl.isAnimating) _waveCtrl.repeat();
    } else {
      if (_waveCtrl.isAnimating) _waveCtrl.stop();
    }
  }

  @override
  void dispose() {
    _waveCtrl.dispose();
    super.dispose();
  }

  Color _accentColor(ColorScheme scheme, MiliDesignTheme design) {
    if (widget.busy) return scheme.primary;
    if (!widget.connected) return scheme.primary;
    if (!design.pingColoredWave || widget.pingMs == null || widget.pingMs! <= 0) {
      return scheme.primary;
    }
    final ms = widget.pingMs!;
    if (ms < 500) return const Color(0xFF2EC27E);
    if (ms < 1000) return const Color(0xFFE5A50A);
    return const Color(0xFFE05A4F);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final design = MiliDesignTheme.of(context);
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final accent = _accentColor(scheme, design);
    final isOn = widget.connected;
    final currentPos = _dragging ? _position : _restPosition;

    return Semantics(
      toggled: isOn,
      button: true,
      enabled: !widget.busy || widget.canCancel,
      label: widget.canCancel ? 'Cancel' : (isOn ? 'Disconnect' : 'Connect'),
      child: LayoutBuilder(
        builder: (context, constraints) {
          const height = 56.0;
          const thumbSize = 46.0;
          const pad = 5.0;
          final travel = math.max(1.0, constraints.maxWidth - thumbSize - pad * 2);

          void triggerToggle() {
            if (design.haptics) HapticFeedback.mediumImpact();
            widget.onToggle();
          }

          final trackBg = isOn
              ? Color.alphaBlend(
                  accent.withValues(alpha: 0.28),
                  design.cardBg,
                )
              : design.insetBg;
          final borderColor = isOn
              ? accent.withValues(alpha: 0.65)
              : scheme.outlineVariant.withValues(alpha: 0.55);
          final thumbBg = isOn
              ? accent
              : Color.alphaBlend(
                  scheme.primary.withValues(alpha: 0.16),
                  design.cardBg,
                );
          final thumbFg = isOn ? scheme.onPrimary : scheme.primary;

          return GestureDetector(
            onTap: (widget.busy && !widget.canCancel) ? null : triggerToggle,
            onHorizontalDragStart: widget.busy
                ? null
                : (_) => setState(() {
                    _dragging = true;
                    _position = _restPosition;
                  }),
            onHorizontalDragUpdate: widget.busy
                ? null
                : (details) {
                    // In RTL: start=0 is RIGHT (OFF), start=1 is LEFT (ON), so dragging left (-dx) increases position.
                    // In LTR: start=0 is LEFT (OFF), start=1 is RIGHT (ON), so dragging right (+dx) increases position.
                    final delta = isRtl ? -details.delta.dx : details.delta.dx;
                    setState(() {
                      _position = (_position + delta / travel).clamp(0.0, 1.0);
                    });
                  },
            onHorizontalDragEnd: widget.busy
                ? null
                : (_) {
                    final crossed = isOn ? _position <= 0.48 : _position >= 0.52;
                    setState(() {
                      _dragging = false;
                      _position = crossed ? (isOn ? 0.0 : 1.0) : _restPosition;
                    });
                    if (crossed) triggerToggle();
                  },
            onHorizontalDragCancel: () => setState(() {
              _dragging = false;
              _position = _restPosition;
            }),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              height: height,
              decoration: BoxDecoration(
                color: trackBg,
                borderRadius: BorderRadius.circular(height / 2),
                border: Border.all(
                  color: borderColor,
                  width: isOn ? 1.5 : 1.1,
                ),
                boxShadow: isOn
                    ? [
                        BoxShadow(
                          color: accent.withValues(alpha: 0.22),
                          blurRadius: 14,
                          spreadRadius: 0,
                          offset: const Offset(0, 3),
                        ),
                      ]
                    : null,
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  // Progress fill behind the thumb (grows from resting side to thumb)
                  PositionedDirectional(
                    start: 0,
                    top: 0,
                    bottom: 0,
                    width: (pad * 2 + thumbSize) + travel * currentPos,
                    child: AnimatedContainer(
                      duration: _dragging
                          ? Duration.zero
                          : const Duration(milliseconds: 240),
                      curve: Curves.easeOutCubic,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(height / 2),
                        gradient: LinearGradient(
                          begin: isRtl ? Alignment.centerRight : Alignment.centerLeft,
                          end: isRtl ? Alignment.centerLeft : Alignment.centerRight,
                          colors: [
                            accent.withValues(alpha: isOn ? 0.34 : 0.14),
                            accent.withValues(alpha: isOn ? 0.14 : 0.04),
                          ],
                        ),
                      ),
                    ),
                  ),

                  // Subtle animated wavy line (connecting or connected) / quiet chevrons (off)
                  Positioned.fill(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: widget.busy || isOn
                          ? AnimatedBuilder(
                              animation: _waveCtrl,
                              builder: (context, _) => M3eWavyLine(
                                color: accent.withValues(
                                  alpha: widget.busy ? 0.52 : 0.32,
                                ),
                                phase: _waveCtrl.value * math.pi * 2,
                                amplitude: widget.busy ? 3.8 : 2.6,
                                wavelength: 26,
                                strokeWidth: 2.2,
                                height: height,
                              ),
                            )
                          : Directionality(
                              textDirection: TextDirection.ltr,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  for (var i = 0; i < 3; i++)
                                    Icon(
                                      isRtl
                                          ? Icons.chevron_left_rounded
                                          : Icons.chevron_right_rounded,
                                      size: 18,
                                      color: scheme.onSurfaceVariant.withValues(
                                        alpha: 0.24 + (isRtl ? (2 - i) : i) * 0.14,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                    ),
                  ),

                  // Latching draggable thumb (no text anywhere inside the track)
                  AnimatedPositionedDirectional(
                    duration: _dragging
                        ? Duration.zero
                        : const Duration(milliseconds: 260),
                    curve: Curves.easeOutBack,
                    start: pad + travel * currentPos,
                    top: pad,
                    width: thumbSize,
                    height: thumbSize,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: (isOn ? accent : Colors.black)
                                .withValues(alpha: isOn ? 0.36 : 0.18),
                            blurRadius: isOn ? 10 : 6,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: M3eShapeBadge(
                        shape: design.iconShape,
                        size: thumbSize,
                        backgroundColor: thumbBg,
                        child: widget.busy
                            ? Stack(
                                alignment: Alignment.center,
                                children: [
                                  SizedBox(
                                    width: widget.canCancel ? 24 : 19,
                                    height: widget.canCancel ? 24 : 19,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.4,
                                      color: thumbFg,
                                    ),
                                  ),
                                  if (widget.canCancel)
                                    Icon(
                                      Icons.close_rounded,
                                      size: 13,
                                      color: thumbFg,
                                    ),
                                ],
                              )
                            : Icon(
                                isOn
                                    ? Icons.power_settings_new_rounded
                                    : (isRtl
                                          ? Icons.keyboard_double_arrow_left_rounded
                                          : Icons.keyboard_double_arrow_right_rounded),
                                size: 23,
                                color: thumbFg,
                              ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
