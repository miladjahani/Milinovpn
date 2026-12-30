import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/ui_studio_prefs.dart';
import 'theme.dart';

/// Bettbox-style opaque, calm, high-contrast dashboard card with `InfoHeader`,
/// subtle tilted background watermark icon, and tactile press feedback.
class BettboxTileCard extends StatefulWidget {
  final String title;
  final IconData? icon;
  final List<Widget> actions;
  final IconData? watermarkIcon;
  final String? watermarkEmoji;
  final double watermarkAngle;
  final VoidCallback? onTap;
  final Color? borderColor;
  final Widget child;
  final EdgeInsetsGeometry contentPadding;

  const BettboxTileCard({
    super.key,
    required this.title,
    this.icon,
    this.actions = const [],
    this.watermarkIcon,
    this.watermarkEmoji,
    this.watermarkAngle = -0.2,
    this.onTap,
    this.borderColor,
    this.contentPadding = const EdgeInsets.fromLTRB(16, 4, 16, 16),
    required this.child,
  });

  @override
  State<BettboxTileCard> createState() => _BettboxTileCardState();
}

class _BettboxTileCardState extends State<BettboxTileCard> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final design = MiliDesignTheme.of(context);
    final isLight = theme.brightness == Brightness.light;
    final reduceMotion = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final radiusValue = design.cardRadius;
    final radius = BorderRadius.circular(radiusValue);
    final borderCol = widget.borderColor != null
        ? widget.borderColor!.withValues(alpha: 0.45)
        : design.cardBorder;
    final base = design.isExpressive && widget.borderColor != null
        ? design.tonalSurface(widget.borderColor!, theme.brightness)
        : design.cardBg;

    return AnimatedScale(
      scale: _pressed ? 0.985 : 1,
      duration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 120),
      curve: Curves.easeOutCubic,
      child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(color: borderCol, width: 0.9),
            boxShadow: isLight && !design.isAir
                ? const [
                    BoxShadow(
                      color: Color(0x0B000000),
                      offset: Offset(0, 3),
                      blurRadius: 12,
                    ),
                  ]
                : null,
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: Material(
              color: base,
              child: InkWell(
                onTap: widget.onTap == null
                    ? null
                    : () {
                        if (design.haptics) HapticFeedback.selectionClick();
                        widget.onTap!();
                      },
                  onHighlightChanged: widget.onTap == null
                      ? null
                      : (highlighted) =>
                            setState(() => _pressed = highlighted),
                  overlayColor: WidgetStatePropertyAll(
                    scheme.primary.withValues(alpha: 0.06),
                  ),
                  child: Stack(
                    children: [
                      // A faint top sheen, like a piece of glass catching the light.
                      Positioned.fill(
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Colors.white.withValues(alpha: isLight ? 0.12 : 0.035),
                                  Colors.transparent,
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (widget.watermarkIcon != null ||
                          widget.watermarkEmoji != null)
                        PositionedDirectional(
                          end: -10,
                          bottom: -14,
                          child: IgnorePointer(
                            child: Transform.rotate(
                              angle: widget.watermarkAngle,
                              child: widget.watermarkEmoji != null
                                  ? Opacity(
                                      opacity: 0.11,
                                      child: Text(
                                        widget.watermarkEmoji!,
                                        style: const TextStyle(fontSize: 62),
                                      ),
                                    )
                                  : Icon(
                                      widget.watermarkIcon,
                                      size: 74,
                                      color: scheme.onSurface.withValues(alpha: 0.045),
                                    ),
                            ),
                          ),
                        ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Padding(
                            padding: const EdgeInsetsDirectional.fromSTEB(16, 13, 12, 6),
                            child: Row(
                              children: [
                                if (widget.icon != null) ...[
                                  Icon(
                                    widget.icon,
                                    size: 16,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                  const SizedBox(width: 7),
                                ],
                                Expanded(
                                  child: Text(
                                    widget.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                ),
                                ...widget.actions,
                              ],
                            ),
                          ),
                          Padding(
                            padding: widget.contentPadding,
                            child: widget.child,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
          ),
        ),
    );
  }
}

/// Bettbox-style opaque interactive pill chip.
class BettboxChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback? onTap;

  const BettboxChip({
    super.key,
    required this.icon,
    required this.label,
    this.active = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = active
        ? scheme.primary.withValues(alpha: 0.16)
        : scheme.surfaceContainerHigh.withValues(alpha: 0.62);
    final fg = active ? scheme.primary : scheme.onSurface;

    return Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: active
              ? scheme.primary.withValues(alpha: 0.38)
              : scheme.outlineVariant.withValues(alpha: 0.45),
          width: 0.8,
        ),
      ),
      child: InkWell(
        onTap: onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onTap!();
              },
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: fg),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Smooth cubic-Bezier LineChart with vertical gradient fill & revision-driven repaint
/// (never freezes even when underlying speed lists update every second).
class BettboxLineChart extends StatelessWidget {
  final List<double> values;
  final int revision;
  final Color color;
  final double height;

  const BettboxLineChart({
    super.key,
    required this.values,
    required this.revision,
    required this.color,
    this.height = 56,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _BettboxLineChartPainter(
            values: values,
            revision: revision,
            color: color,
            baselineColor: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
      ),
    );
  }
}

class _BettboxLineChartPainter extends CustomPainter {
  final List<double> values;
  final int revision;
  final Color color;
  final Color baselineColor;

  const _BettboxLineChartPainter({
    required this.values,
    required this.revision,
    required this.color,
    required this.baselineColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // Subtle baseline
    canvas.drawLine(
      Offset(0, size.height - 1.5),
      Offset(size.width, size.height - 1.5),
      Paint()
        ..color = baselineColor.withValues(alpha: 0.5)
        ..strokeWidth = 1,
    );

    final pts = values.length < 2 ? const [0.0, 0.0] : values;
    final maxVal = math.max(1024.0, pts.reduce(math.max));
    final stepX = size.width / (pts.length - 1);
    const topPad = 5.0;
    final usableH = size.height - topPad - 2.5;

    final coords = <Offset>[
      for (int i = 0; i < pts.length; i++)
        Offset(
          i * stepX,
          size.height - 2.5 - ((pts[i] / maxVal).clamp(0.0, 1.0)) * usableH,
        ),
    ];

    final path = Path()..moveTo(coords.first.dx, coords.first.dy);
    for (int i = 0; i < coords.length - 1; i++) {
      final p0 = coords[i];
      final p1 = coords[i + 1];
      final midX = (p0.dx + p1.dx) / 2;
      path.cubicTo(midX, p0.dy, midX, p1.dy, p1.dx, p1.dy);
    }

    final fillPath = Path.from(path)
      ..lineTo(coords.last.dx, size.height - 1.5)
      ..lineTo(coords.first.dx, size.height - 1.5)
      ..close();

    final fillPaint = Paint()
      ..shader = ui.Gradient.linear(
        const Offset(0, 0),
        Offset(0, size.height),
        [color.withValues(alpha: 0.24), color.withValues(alpha: 0.0)],
      );
    canvas.drawPath(fillPath, fillPaint);

    final strokePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, strokePaint);
  }

  @override
  bool shouldRepaint(_BettboxLineChartPainter oldDelegate) =>
      oldDelegate.revision != revision ||
      oldDelegate.color != color ||
      oldDelegate.baselineColor != baselineColor;
}

/// Dual-series smooth cubic-Bezier area chart (Download + Upload) for Speed Test
/// and live traffic monitoring.
class BettboxDualLineChart extends StatelessWidget {
  final List<double> downloadValues;
  final List<double> uploadValues;
  final int revision;
  final Color downloadColor;
  final Color uploadColor;
  final double height;

  const BettboxDualLineChart({
    super.key,
    required this.downloadValues,
    required this.uploadValues,
    required this.revision,
    required this.downloadColor,
    required this.uploadColor,
    this.height = 110,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _BettboxDualLineChartPainter(
            downloadValues: downloadValues,
            uploadValues: uploadValues,
            revision: revision,
            downloadColor: downloadColor,
            uploadColor: uploadColor,
            baselineColor: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
      ),
    );
  }
}

class _BettboxDualLineChartPainter extends CustomPainter {
  final List<double> downloadValues;
  final List<double> uploadValues;
  final int revision;
  final Color downloadColor;
  final Color uploadColor;
  final Color baselineColor;

  const _BettboxDualLineChartPainter({
    required this.downloadValues,
    required this.uploadValues,
    required this.revision,
    required this.downloadColor,
    required this.uploadColor,
    required this.baselineColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // Subtle horizontal grid lines
    final gridPaint = Paint()
      ..color = baselineColor.withValues(alpha: 0.25)
      ..strokeWidth = 0.8;
    for (final frac in const [0.25, 0.5, 0.75, 1.0]) {
      final y = size.height * frac - (frac == 1.0 ? 1.5 : 0);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    double maxVal = 1.0;
    for (final v in downloadValues) {
      if (v > maxVal) maxVal = v;
    }
    for (final v in uploadValues) {
      if (v > maxVal) maxVal = v;
    }

    void drawSeries(List<double> values, Color color, double strokeWidth) {
      if (values.isEmpty) return;
      final pts = values.length == 1 ? [values.first, values.first] : values;
      final stepX = size.width / (pts.length - 1);
      const topPad = 8.0;
      final usableH = size.height - topPad - 3.0;
      final coords = <Offset>[
        for (int i = 0; i < pts.length; i++)
          Offset(
            i * stepX,
            size.height - 3.0 - ((pts[i] / maxVal).clamp(0.0, 1.0)) * usableH,
          ),
      ];
      final path = Path()..moveTo(coords.first.dx, coords.first.dy);
      for (int i = 0; i < coords.length - 1; i++) {
        final p0 = coords[i];
        final p1 = coords[i + 1];
        final midX = (p0.dx + p1.dx) / 2;
        path.cubicTo(midX, p0.dy, midX, p1.dy, p1.dx, p1.dy);
      }
      final fillPath = Path.from(path)
        ..lineTo(coords.last.dx, size.height - 1.5)
        ..lineTo(coords.first.dx, size.height - 1.5)
        ..close();
      canvas.drawPath(
        fillPath,
        Paint()
          ..shader = ui.Gradient.linear(
            const Offset(0, 0),
            Offset(0, size.height),
            [color.withValues(alpha: 0.22), color.withValues(alpha: 0.0)],
          ),
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }

    drawSeries(uploadValues, uploadColor, 2.0);
    drawSeries(downloadValues, downloadColor, 2.4);
  }

  @override
  bool shouldRepaint(_BettboxDualLineChartPainter oldDelegate) =>
      oldDelegate.revision != revision ||
      oldDelegate.downloadColor != downloadColor ||
      oldDelegate.uploadColor != uploadColor ||
      oldDelegate.baselineColor != baselineColor;
}


/// FlClash-inspired snappy bottom navigation dock with customizable style,
/// indicator shape, animation speed, and optional blur (off by default for
/// butter-smooth 60fps performance and zero overheating).
class BettboxFloatingNavBar extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onChanged;
  final List<({IconData icon, String label})> items;
  final bool showLabels;
  final bool blurEnabled;
  final double blurSigma;
  final bool haptics;
  final Color? accentOverride;
  final Color? surfaceOverride;
  final double cornerRadius;
  final MiliDockStyle dockStyle;
  final MiliDockIndicator indicatorStyle;
  final double animationSpeed;

  const BettboxFloatingNavBar({
    super.key,
    required this.selectedIndex,
    required this.onChanged,
    required this.items,
    this.showLabels = true,
    this.blurEnabled = false,
    this.blurSigma = 18.0,
    this.haptics = true,
    this.accentOverride,
    this.surfaceOverride,
    this.cornerRadius = 26.0,
    this.dockStyle = MiliDockStyle.flclash,
    this.indicatorStyle = MiliDockIndicator.pill,
    this.animationSpeed = 1.0,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final design = MiliDesignTheme.of(context);
    final isLight =
        surfaceOverride == null && theme.brightness == Brightness.light;
    final accent = accentOverride ?? scheme.primary;
    final baseSurface = surfaceOverride ?? design.cardBg;
    final isMinimal = dockStyle == MiliDockStyle.minimal;
    final isCapsule = dockStyle == MiliDockStyle.capsule;

    final barBg = isLight
        ? Colors.white.withValues(alpha: blurEnabled ? 0.86 : 0.98)
        : Color.alphaBlend(
            accent.withValues(alpha: 0.04),
            baseSurface,
          ).withValues(alpha: blurEnabled ? 0.86 : 0.98);

    final radius = isMinimal
        ? 0.0
        : (isCapsule ? 34.0 : cornerRadius.clamp(16.0, 28.0));
    final barHeight = isMinimal ? 62.0 : (isCapsule ? 66.0 : 64.0);
    final outerPadding = isMinimal
        ? EdgeInsets.zero
        : EdgeInsets.fromLTRB(isCapsule ? 20 : 14, 4, isCapsule ? 20 : 14, 12);

    final animMs = (230 / animationSpeed.clamp(0.5, 1.6)).round().clamp(110, 460);
    final indicatorDuration = Duration(milliseconds: animMs);

    final barBody = Container(
      height: barHeight,
      decoration: BoxDecoration(
        color: barBg,
        borderRadius: isMinimal
            ? const BorderRadius.vertical(top: Radius.circular(18))
            : BorderRadius.circular(radius),
        border: isMinimal
            ? Border(
                top: BorderSide(
                  color: design.cardBorder,
                  width: 1,
                ),
              )
            : Border.all(
                color: design.highContrastCards
                    ? design.cardBorder
                    : scheme.onSurface.withValues(alpha: isLight ? 0.10 : 0.14),
                width: 1,
              ),
        boxShadow: isMinimal
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isLight ? 0.08 : 0.28),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          const inset = 6.0;
          final width = (constraints.maxWidth - inset * 2) / items.length;

          // Compute active indicator geometry based on indicatorStyle.
          double indTop = 6.0;
          double indHeight = barHeight - 12.0;
          double indWidth = width;
          double indStartOffset = 0.0;
          BorderRadius indRadius = BorderRadius.circular(
            isCapsule ? 26 : (radius - 6).clamp(12.0, 24.0),
          );
          BoxDecoration indDeco;

          switch (indicatorStyle) {
            case MiliDockIndicator.pill:
              indDeco = BoxDecoration(
                color: accent.withValues(alpha: isLight ? 0.15 : 0.18),
                borderRadius: BorderRadius.circular(26),
                border: Border.all(
                  color: accent.withValues(alpha: isLight ? 0.26 : 0.30),
                  width: 1,
                ),
              );
            case MiliDockIndicator.squircle:
              indRadius = BorderRadius.circular(14);
              indDeco = BoxDecoration(
                color: accent.withValues(alpha: isLight ? 0.15 : 0.18),
                borderRadius: indRadius,
                border: Border.all(
                  color: accent.withValues(alpha: isLight ? 0.26 : 0.30),
                  width: 1,
                ),
              );
            case MiliDockIndicator.dot:
              indWidth = 6.0;
              indHeight = 6.0;
              indTop = barHeight - 10.0;
              indStartOffset = (width - indWidth) / 2;
              indDeco = BoxDecoration(
                color: accent,
                shape: BoxShape.circle,
              );
            case MiliDockIndicator.underline:
              indWidth = math.min(34.0, width * 0.45);
              indHeight = 3.2;
              indTop = barHeight - 7.0;
              indStartOffset = (width - indWidth) / 2;
              indDeco = BoxDecoration(
                color: accent,
                borderRadius: BorderRadius.circular(4),
              );
          }

          return Stack(
            children: [
              AnimatedPositionedDirectional(
                duration: indicatorDuration,
                curve: Curves.easeOutQuart,
                start: inset + width * selectedIndex + indStartOffset,
                top: indTop,
                width: indWidth,
                height: indHeight,
                child: DecoratedBox(decoration: indDeco),
              ),
              Row(
                children: [
                  for (int i = 0; i < items.length; i++)
                    Expanded(
                      child: _NavPillItem(
                        icon: items[i].icon,
                        label: items[i].label,
                        compact: items.length > 4 || !showLabels,
                        showLabel: showLabels,
                        flclashLayout: dockStyle == MiliDockStyle.minimal ||
                            indicatorStyle == MiliDockIndicator.dot ||
                            indicatorStyle == MiliDockIndicator.underline,
                        accentOverride: accentOverride,
                        duration: indicatorDuration,
                        selected: i == selectedIndex,
                        onTap: () {
                          if (i != selectedIndex) {
                            if (haptics) HapticFeedback.selectionClick();
                            onChanged(i);
                          }
                        },
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );

    final clipped = isMinimal
        ? barBody
        : ClipRRect(
            borderRadius: BorderRadius.circular(radius),
            child: blurEnabled
                ? BackdropFilter(
                    filter: ui.ImageFilter.blur(
                      sigmaX: blurSigma,
                      sigmaY: blurSigma,
                    ),
                    child: barBody,
                  )
                : barBody,
          );

    return SafeArea(
      top: false,
      child: Padding(
        padding: outerPadding,
        child: RepaintBoundary(child: clipped),
      ),
    );
  }
}

/// A static, state-aware mesh gradient behind the Bento content. It replaces flat black with
/// three soft fields (idle, connecting, connected, or error) without a permanent animation
/// ticker, so an idle screen costs no GPU frames. RepaintBoundary keeps scrolling and the
/// dashboard's periodic ticker from repainting it.
class BentoBackground extends StatelessWidget {
  final Color accent;
  final Color? secondary;
  final Color? tertiary;
  final bool connected;
  final bool busy;
  final bool failed;
  final bool isLight;

  const BentoBackground({
    super.key,
    required this.accent,
    this.secondary,
    this.tertiary,
    this.connected = false,
    this.busy = false,
    this.failed = false,
    this.isLight = false,
  });

  @override
  Widget build(BuildContext context) {
    final design = MiliDesignTheme.of(context);
    if (design.pureBlack || design.isAir) {
      return IgnorePointer(child: ColoredBox(color: design.pageBg));
    }
    final accentColor = failed
        ? Theme.of(context).colorScheme.error
        : connected
        ? Theme.of(context).colorScheme.primary
        : accent;
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _BentoMeshPainter(
            accent: accentColor,
            secondary: secondary ?? accentColor,
            tertiary: tertiary ?? accentColor,
            intensity: busy ? 0.85 : 0.65,
            isLight: isLight,
          ),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _BentoMeshPainter extends CustomPainter {
  final Color accent;
  final Color secondary;
  final Color tertiary;
  final double intensity;
  final bool isLight;

  const _BentoMeshPainter({
    required this.accent,
    required this.secondary,
    required this.tertiary,
    required this.intensity,
    required this.isLight,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isLight
              ? const [Color(0xFFF7F8FC), Color(0xFFEEF1F7), Color(0xFFF8F5FC)]
              : const [Color(0xFF070A10), Color(0xFF040507), Color(0xFF080510)],
        ).createShader(rect),
    );

    void blob(Offset center, double radius, Color color, double alpha) {
      final area = Rect.fromCircle(center: center, radius: radius);
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [color.withValues(alpha: alpha), color.withValues(alpha: 0)],
          ).createShader(area),
      );
    }

    final w = size.width;
    final h = size.height;
    final scale = isLight ? 0.58 : 1.0;
    blob(
      Offset(w * 0.18, h * 0.16),
      w * 0.72,
      accent,
      0.11 * intensity * scale,
    );
    blob(
      Offset(w * 0.88, h * 0.48),
      w * 0.60,
      Color.lerp(accent, secondary, 0.58)!,
      0.065 * intensity * scale,
    );
    blob(
      Offset(w * 0.28, h * 0.92),
      w * 0.66,
      Color.lerp(accent, tertiary, 0.68)!,
      0.045 * intensity * scale,
    );
  }

  @override
  bool shouldRepaint(_BentoMeshPainter oldDelegate) =>
      oldDelegate.accent != accent ||
      oldDelegate.secondary != secondary ||
      oldDelegate.tertiary != tertiary ||
      oldDelegate.intensity != intensity ||
      oldDelegate.isLight != isLight;
}

class _NavPillItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final bool compact;
  final bool showLabel;
  final bool flclashLayout;
  final Color? accentOverride;
  final Duration duration;
  final VoidCallback onTap;

  const _NavPillItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.compact = false,
    this.showLabel = true,
    this.flclashLayout = true,
    this.accentOverride,
    this.duration = const Duration(milliseconds: 220),
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = selected
        ? (accentOverride ?? scheme.primary)
        : scheme.onSurfaceVariant;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Center(
          child: flclashLayout
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    AnimatedScale(
                      scale: selected ? 1.08 : 0.96,
                      duration: duration,
                      curve: Curves.easeOutCubic,
                      child: Icon(
                        icon,
                        size: 21,
                        fill: selected ? 1 : 0,
                        color: fg,
                      ),
                    ),
                    if (showLabel) ...[
                      const SizedBox(height: 2),
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight:
                              selected ? FontWeight.w800 : FontWeight.w600,
                          color: fg,
                        ),
                      ),
                    ],
                  ],
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    AnimatedScale(
                      scale: selected ? 1.08 : 1.0,
                      duration: duration,
                      curve: Curves.easeOutCubic,
                      child: Icon(
                        icon,
                        size: selected ? 21 : 19,
                        fill: selected ? 1 : 0,
                        color: fg,
                      ),
                    ),
                    if (selected && showLabel) ...[
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: compact ? 10.5 : 11.5,
                            fontWeight: FontWeight.w800,
                            color: fg,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
        ),
      ),
    );
  }
}
