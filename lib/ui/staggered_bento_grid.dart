import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'm3e_shapes.dart';
import 'mili_i18n.dart';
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

/// Expressive Bento slide-to-connect capsule with animated wavy progress track.
class MiliSlideToConnectBar extends StatefulWidget {
  final bool connected;
  final bool busy;
  final int? pingMs;
  final VoidCallback onToggle;

  const MiliSlideToConnectBar({
    super.key,
    required this.connected,
    required this.busy,
    required this.onToggle,
    this.pingMs,
  });

  @override
  State<MiliSlideToConnectBar> createState() => _MiliSlideToConnectBarState();
}

class _MiliSlideToConnectBarState extends State<MiliSlideToConnectBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _waveCtrl;
  double _dragProgress = 0.0;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    _waveCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    );
    // Only animate continuously while connecting/busy — zero idle GPU load!
    if (widget.busy) {
      _waveCtrl.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant MiliSlideToConnectBar oldWidget) {
    super.didUpdateWidget(oldWidget);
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

  Color _waveColor(ColorScheme scheme, MiliDesignTheme design) {
    if (!widget.connected) return scheme.primary;
    if (!design.pingColoredWave || widget.pingMs == null || widget.pingMs! <= 0) {
      return design.toneSage;
    }
    final ms = widget.pingMs!;
    if (ms < 250) return const Color(0xFF34C77B);
    if (ms < 550) return const Color(0xFFE8A838);
    return const Color(0xFFE0645C);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final design = MiliDesignTheme.of(context);
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final waveColor = _waveColor(scheme, design);

    final label = widget.busy
        ? MiliLocale.t('در حال برقراری اتصال…', 'Connecting…')
        : widget.connected
        ? MiliLocale.t('متصل · بکشید برای قطع', 'Connected · Slide to disconnect')
        : MiliLocale.t('بکشید تا وصل شود', 'Slide to connect');

    return LayoutBuilder(
      builder: (context, constraints) {
        const height = 54.0;
        const thumbSize = 44.0;
        const pad = 5.0;
        final travel = math.max(1.0, constraints.maxWidth - thumbSize - pad * 2);

        void completeToggle() {
          if (design.haptics) HapticFeedback.mediumImpact();
          widget.onToggle();
        }

        return GestureDetector(
          onTap: widget.busy ? null : completeToggle,
          onHorizontalDragStart: widget.busy
              ? null
              : (_) => setState(() => _dragging = true),
          onHorizontalDragUpdate: widget.busy
              ? null
              : (details) {
                  final delta = isRtl ? -details.delta.dx : details.delta.dx;
                  setState(() {
                    _dragProgress = (_dragProgress + delta / travel).clamp(0.0, 1.0);
                  });
                },
          onHorizontalDragEnd: widget.busy
              ? null
              : (_) {
                  final triggered = _dragProgress >= 0.52;
                  setState(() {
                    _dragging = false;
                    _dragProgress = 0.0;
                  });
                  if (triggered) completeToggle();
                },
          onHorizontalDragCancel: () => setState(() {
            _dragging = false;
            _dragProgress = 0.0;
          }),
          child: Container(
            height: height,
            decoration: BoxDecoration(
              color: Color.alphaBlend(
                waveColor.withValues(alpha: widget.connected ? 0.16 : 0.09),
                design.insetBg,
              ),
              borderRadius: BorderRadius.circular(height / 2),
              border: Border.all(
                color: waveColor.withValues(alpha: widget.connected ? 0.36 : 0.24),
              ),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                // Subtle animated M3E wavy track across the capsule
                Positioned.fill(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 22),
                    child: AnimatedBuilder(
                      animation: _waveCtrl,
                      builder: (context, _) => M3eWavyLine(
                        color: waveColor.withValues(
                          alpha: widget.connected ? 0.34 : 0.18,
                        ),
                        phase: _waveCtrl.value * math.pi * 2,
                        amplitude: widget.connected ? 3.2 : 2.0,
                        wavelength: 26,
                        strokeWidth: 2.0,
                        height: height,
                      ),
                    ),
                  ),
                ),
                // Label
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 56),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: widget.connected ? waveColor : scheme.onSurface,
                    ),
                  ),
                ),
                // Draggable thumb
                AnimatedPositionedDirectional(
                  duration: _dragging
                      ? Duration.zero
                      : const Duration(milliseconds: 260),
                  curve: Curves.easeOutCubic,
                  start: pad + travel * _dragProgress,
                  top: pad,
                  width: thumbSize,
                  height: thumbSize,
                  child: M3eShapeBadge(
                    shape: design.iconShape,
                    size: thumbSize,
                    backgroundColor: waveColor,
                    child: widget.busy
                        ? SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: scheme.onPrimary,
                            ),
                          )
                        : Icon(
                            widget.connected
                                ? Icons.power_settings_new_rounded
                                : (isRtl
                                      ? Icons.keyboard_double_arrow_left_rounded
                                      : Icons.keyboard_double_arrow_right_rounded),
                            size: 22,
                            color: scheme.onPrimary,
                          ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
