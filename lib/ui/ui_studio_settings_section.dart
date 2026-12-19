import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../models/theme_color.dart';
import '../models/ui_studio_prefs.dart';
import '../state/app_state.dart';
import 'circular_theme_reveal.dart';
import 'expressive.dart';
import 'm3e_shapes.dart';
import 'mili_i18n.dart';
import 'theme.dart';

/// 2-tab Visual Appearance Studio embedded in InterfaceSettingsPage:
/// - **پوسته‌ها (Themes)**: Full-app visual style, Light/Dark circular reveal,
///   Pure Black AMOLED, and 2-column miniature phone-UI theme preview cards.
/// - **عمومی (General)**: 8 M3E icon shapes, card radius, UI scale, node grid
///   columns, under-connect wave/metrics toggles, floating dock & haptics.
class UiStudioSettingsSection extends StatefulWidget {
  final AppState state;

  const UiStudioSettingsSection({super.key, required this.state});

  @override
  State<UiStudioSettingsSection> createState() => _UiStudioSettingsSectionState();
}

class _UiStudioSettingsSectionState extends State<UiStudioSettingsSection> {
  int _tab = 0; // 0 = پوسته‌ها (Themes), 1 = عمومی (General)

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final scheme = Theme.of(context).colorScheme;
    final design = MiliDesignTheme.of(context);

    return ValueListenableBuilder<UiStudioPrefs>(
      valueListenable: state.uiStudio,
      builder: (context, studio, _) {
        void update(UiStudioPrefs next) {
          if (studio.haptics) HapticFeedback.selectionClick();
          state.setUiStudio(next);
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 2-tab pill switcher (پوسته‌ها / عمومی)
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: design.cardBg,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: design.cardBorder),
              ),
              child: Row(
                children: [
                  _StudioTabPill(
                    icon: Symbols.palette_rounded,
                    label: MiliLocale.t('پوسته‌ها', 'Themes'),
                    selected: _tab == 0,
                    onTap: () {
                      if (studio.haptics) HapticFeedback.selectionClick();
                      setState(() => _tab = 0);
                    },
                  ),
                  _StudioTabPill(
                    icon: Symbols.tune_rounded,
                    label: MiliLocale.t('عمومی', 'General'),
                    selected: _tab == 1,
                    onTap: () {
                      if (studio.haptics) HapticFeedback.selectionClick();
                      setState(() => _tab = 1);
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: _tab == 0
                  ? _ThemesTab(
                      key: const ValueKey('studio-themes'),
                      state: state,
                      studio: studio,
                      scheme: scheme,
                      design: design,
                      onUpdate: update,
                    )
                  : _GeneralTab(
                      key: const ValueKey('studio-general'),
                      studio: studio,
                      scheme: scheme,
                      design: design,
                      onUpdate: update,
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _StudioTabPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _StudioTabPill({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: selected ? scheme.primaryContainer : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 16,
                color: selected ? scheme.primary : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  color: selected ? scheme.primary : scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ThemesTab extends StatelessWidget {
  final AppState state;
  final UiStudioPrefs studio;
  final ColorScheme scheme;
  final MiliDesignTheme design;
  final ValueChanged<UiStudioPrefs> onUpdate;

  const _ThemesTab({
    super.key,
    required this.state,
    required this.studio,
    required this.scheme,
    required this.design,
    required this.onUpdate,
  });

  @override
  Widget build(BuildContext context) {
    final mode = state.themeMode.value;
    final selectedColor = state.themeColor.value;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Full-App Architectural Style (Studio / Expressive Bento / Air)
        BentoSectionLabel(
          MiliLocale.t('سبک رابط کل برنامه', 'Full-app UI style'),
          icon: Symbols.dashboard_customize_rounded,
        ),
        Row(
          children: [
            for (final (idx, s) in MiliUiStyle.values.indexed) ...[
              if (idx > 0) const SizedBox(width: 8),
              Expanded(
                child: _StylePreviewCard(
                  style: s,
                  selected: studio.style == s,
                  onTap: () => onUpdate(studio.copyWith(style: s)),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 14),

        // 2. Light / Dark / System with Circular Theme Reveal + Pure Black AMOLED
        BentoSurface(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                MiliLocale.t('حالت روشنایی', 'Brightness mode'),
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  for (final entry in [
                    (ThemeMode.light, Symbols.light_mode_rounded, MiliLocale.t('روشن', 'Light')),
                    (ThemeMode.dark, Symbols.dark_mode_rounded, MiliLocale.t('تاریک', 'Dark')),
                    (ThemeMode.system, Symbols.brightness_auto_rounded, MiliLocale.t('سیستم', 'System')),
                  ]) ...[
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: Builder(
                          builder: (btnCtx) {
                            final active = mode == entry.$1;
                            return Material(
                              color: active
                                  ? scheme.primaryContainer
                                  : design.insetBg,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(13),
                                side: BorderSide(
                                  color: active
                                      ? scheme.primary.withValues(alpha: 0.5)
                                      : design.cardBorder,
                                ),
                              ),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(13),
                                onTap: () {
                                  if (active) return;
                                  if (studio.haptics) {
                                    HapticFeedback.selectionClick();
                                  }
                                  final reveal = CircularThemeReveal.of(btnCtx);
                                  if (reveal != null) {
                                    unawaited(
                                      reveal.toggleFromContext(
                                        btnCtx,
                                        onToggle: () =>
                                            state.setThemeMode(entry.$1),
                                      ),
                                    );
                                  } else {
                                    state.setThemeMode(entry.$1);
                                  }
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 9),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        entry.$2,
                                        size: 16,
                                        color: active
                                            ? scheme.primary
                                            : scheme.onSurfaceVariant,
                                      ),
                                      const SizedBox(width: 5),
                                      Text(
                                        entry.$3,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: active
                                              ? FontWeight.w800
                                              : FontWeight.w600,
                                          color: active
                                              ? scheme.primary
                                              : scheme.onSurface,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  MiliLocale.t('سیاه خالص AMOLED', 'Pure Black AMOLED'),
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  MiliLocale.t(
                    'پس‌زمینه مشکی واقعی در حالت تاریک برای نمایشگرهای OLED',
                    'True #000000 background in dark mode for OLED screens',
                  ),
                  style: TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant),
                ),
                value: studio.pureBlack,
                onChanged: (v) => onUpdate(studio.copyWith(pureBlack: v)),
              ),
              const Divider(height: 1),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  MiliLocale.t(
                    'کنتراست بالای کارت‌ها و نوشته‌ها',
                    'High-contrast cards & text',
                  ),
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                subtitle: Text(
                  MiliLocale.t(
                    'کادر شفاف‌تر و خوانایی بیشتر در داشبورد و تنظیمات',
                    'Crisper borders and higher readability across all cards',
                  ),
                  style: TextStyle(
                    fontSize: 10.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                value: studio.highContrastCards,
                onChanged: (v) =>
                    onUpdate(studio.copyWith(highContrastCards: v)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // 3. 2-Column Miniature Live Phone-UI Theme Preview Cards
        BentoSectionLabel(
          MiliLocale.t('پالت‌های رنگی و پیش‌نمایش زنده', 'Color themes & live preview'),
          icon: Symbols.color_lens_rounded,
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            const gap = 10.0;
            final cardW = (constraints.maxWidth - gap) / 2;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final tone in ThemeColor.values)
                  SizedBox(
                    width: cardW,
                    child: _MiniThemePhoneCard(
                      tone: tone,
                      selected: selectedColor == tone,
                      isDark: isDark,
                      pureBlack: studio.pureBlack,
                      iconShape: studio.iconShape,
                      onTap: () {
                        if (studio.haptics) HapticFeedback.selectionClick();
                        state.setThemeColor(tone);
                      },
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _StylePreviewCard extends StatelessWidget {
  final MiliUiStyle style;
  final bool selected;
  final VoidCallback onTap;

  const _StylePreviewCard({
    required this.style,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final design = MiliDesignTheme.of(context);

    return BentoSurface(
      highlight: selected,
      onTap: onTap,
      padding: const EdgeInsets.all(11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Mini architectural wireframe preview
          Container(
            height: 44,
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              color: design.insetBg,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: design.cardBorder, width: 0.7),
            ),
            child: switch (style) {
              MiliUiStyle.studio => Row(
                children: [
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: scheme.primary.withValues(alpha: 0.22),
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Column(
                      children: [
                        Expanded(
                          child: Container(
                            decoration: BoxDecoration(
                              color: scheme.onSurface.withValues(alpha: 0.10),
                              borderRadius: BorderRadius.circular(5),
                            ),
                          ),
                        ),
                        const SizedBox(height: 3),
                        Expanded(
                          child: Container(
                            decoration: BoxDecoration(
                              color: scheme.onSurface.withValues(alpha: 0.10),
                              borderRadius: BorderRadius.circular(5),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              MiliUiStyle.expressive => Row(
                children: [
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: design.toneIndigo.withValues(alpha: 0.34),
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Column(
                      children: [
                        Expanded(
                          child: Container(
                            decoration: BoxDecoration(
                              color: design.toneTeal.withValues(alpha: 0.34),
                              borderRadius: BorderRadius.circular(7),
                            ),
                          ),
                        ),
                        const SizedBox(height: 3),
                        Expanded(
                          child: Container(
                            decoration: BoxDecoration(
                              color: design.tonePlum.withValues(alpha: 0.34),
                              borderRadius: BorderRadius.circular(7),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              MiliUiStyle.air => Column(
                children: [
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: scheme.onSurface.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(7),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: scheme.onSurface.withValues(alpha: 0.05),
                        borderRadius: BorderRadius.circular(7),
                      ),
                    ),
                  ),
                ],
              ),
            },
          ),
          const SizedBox(height: 8),
          Text(
            MiliLocale.t(style.labelFa, style.labelEn),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              color: selected ? scheme.primary : scheme.onSurface,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            style.descFa,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 9.5,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniThemePhoneCard extends StatelessWidget {
  final ThemeColor tone;
  final bool selected;
  final bool isDark;
  final bool pureBlack;
  final M3eIconShape iconShape;
  final VoidCallback onTap;

  const _MiniThemePhoneCard({
    required this.tone,
    required this.selected,
    required this.isDark,
    required this.pureBlack,
    required this.iconShape,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final bg = isDark
        ? (pureBlack ? Colors.black : tone.darkSurface)
        : const Color(0xFFF4F6FA);
    final card = isDark
        ? (pureBlack ? const Color(0xFF101319) : tone.darkCard)
        : Colors.white;
    final fg = isDark ? const Color(0xFFF2F5FA) : const Color(0xFF151922);

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected
                ? tone.seed
                : (isDark
                      ? Colors.white.withValues(alpha: 0.10)
                      : Colors.black.withValues(alpha: 0.08)),
            width: selected ? 2.0 : 0.9,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Mini hero + wavy line
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: card,
                borderRadius: BorderRadius.circular(13),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      M3eShapeBadge(
                        shape: iconShape,
                        size: 22,
                        backgroundColor: tone.seed.withValues(alpha: 0.20),
                        child: Icon(
                          Symbols.bolt_rounded,
                          size: 13,
                          color: tone.seed,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Container(
                          height: 7,
                          decoration: BoxDecoration(
                            color: fg.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: tone.seed,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  M3eWavyLine(
                    color: tone.seed,
                    amplitude: 2.2,
                    wavelength: 16,
                    strokeWidth: 2.0,
                    height: 10,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            // Two mini compact node rows
            Row(
              children: [
                Expanded(
                  child: Container(
                    height: 16,
                    decoration: BoxDecoration(
                      color: tone.seed.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: tone.seed.withValues(alpha: 0.4),
                        width: 0.8,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Container(
                    height: 16,
                    decoration: BoxDecoration(
                      color: card,
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: tone.seed,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    tone.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: fg,
                    ),
                  ),
                ),
                if (selected)
                  Icon(
                    Symbols.check_circle_rounded,
                    size: 16,
                    color: tone.seed,
                    fill: 1,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _GeneralTab extends StatelessWidget {
  final UiStudioPrefs studio;
  final ColorScheme scheme;
  final MiliDesignTheme design;
  final ValueChanged<UiStudioPrefs> onUpdate;

  const _GeneralTab({
    super.key,
    required this.studio,
    required this.scheme,
    required this.design,
    required this.onUpdate,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. 8-Shape M3E Icon Shape Picker
        BentoSurface(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                MiliLocale.t('شکل آیکون‌های برنامه (M3E)', 'App icon shape (M3E)'),
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final shape in M3eIconShape.values)
                    GestureDetector(
                      onTap: () => onUpdate(studio.copyWith(iconShape: shape)),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: studio.iconShape == shape
                              ? scheme.primaryContainer
                              : design.insetBg,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: studio.iconShape == shape
                                ? scheme.primary
                                : design.cardBorder,
                            width: studio.iconShape == shape ? 1.4 : 0.8,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            M3eShapeBadge(
                              shape: shape,
                              size: 26,
                              backgroundColor: scheme.primary.withValues(
                                alpha: studio.iconShape == shape ? 0.25 : 0.14,
                              ),
                              child: Icon(
                                Symbols.shield_rounded,
                                size: 14,
                                color: scheme.primary,
                              ),
                            ),
                            const SizedBox(width: 7),
                            Text(
                              MiliLocale.t(shape.labelFa, shape.labelEn),
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: studio.iconShape == shape
                                    ? FontWeight.w800
                                    : FontWeight.w600,
                                color: studio.iconShape == shape
                                    ? scheme.primary
                                    : scheme.onSurface,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 2. Geometry & UI Scale
        BentoSurface(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      MiliLocale.t('انحنای گوشه کارت‌ها', 'Card corner radius'),
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                  Text(
                    '${studio.cornerRadius.round()} px',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: scheme.primary,
                    ),
                  ),
                ],
              ),
              Slider(
                min: 14,
                max: 30,
                divisions: 8,
                value: studio.cornerRadius,
                onChanged: (v) => onUpdate(studio.copyWith(cornerRadius: v)),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      MiliLocale.t('مقیاس رابط کاربری', 'Interface scale'),
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                  Text(
                    '${(studio.uiScale * 100).round()}%',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: scheme.primary,
                    ),
                  ),
                ],
              ),
              Slider(
                min: 0.85,
                max: 1.15,
                divisions: 6,
                value: studio.uiScale,
                onChanged: (v) => onUpdate(studio.copyWith(uiScale: v)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 3. Compact Node Grid + Under-Connect Controls
        BentoSurface(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Column(
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  MiliLocale.t('نمایش چندستونه نودها', 'Multi-column node grid'),
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  MiliLocale.t('چیدمان فشرده کارت نودها در ۲ یا ۳ ستون', 'Compact 2 or 3 column node layout'),
                  style: TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant),
                ),
                value: studio.multiColumnNodes,
                onChanged: (v) => onUpdate(studio.copyWith(multiColumnNodes: v)),
              ),
              if (studio.multiColumnNodes)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: SegmentedButton<int>(
                    segments: [
                      ButtonSegment(
                        value: 2,
                        label: Text(MiliLocale.t('۲ ستون', '2 Columns')),
                      ),
                      ButtonSegment(
                        value: 3,
                        label: Text(MiliLocale.t('۳ ستون (فشرده)', '3 Columns')),
                      ),
                    ],
                    selected: {studio.nodeColumns},
                    onSelectionChanged: (s) =>
                        onUpdate(studio.copyWith(nodeColumns: s.first)),
                  ),
                ),
              const Divider(height: 1),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  MiliLocale.t('نمایش سرعت زیر دکمه اتصال', 'Show speed under connect'),
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
                value: studio.showSpeedUnderConnect,
                onChanged: (v) =>
                    onUpdate(studio.copyWith(showSpeedUnderConnect: v)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  MiliLocale.t('نمایش زمان اتصال', 'Show session timer'),
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
                value: studio.showTimerUnderConnect,
                onChanged: (v) =>
                    onUpdate(studio.copyWith(showTimerUnderConnect: v)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  MiliLocale.t('رنگ موج بر پایه پینگ', 'Ping-colored status wave'),
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
                value: studio.pingColoredWave,
                onChanged: (v) => onUpdate(studio.copyWith(pingColoredWave: v)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 4. Floating Dock, Indicator Shape, Animation Speed & Haptics
        BentoSurface(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                MiliLocale.t('سبک نوار پایین', 'Bottom dock style'),
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<MiliDockStyle>(
                  segments: [
                    for (final style in MiliDockStyle.values)
                      ButtonSegment(
                        value: style,
                        label: Text(
                          MiliLocale.t(style.labelFa, style.labelEn),
                          style: const TextStyle(fontSize: 11),
                        ),
                      ),
                  ],
                  selected: {studio.dockStyle},
                  onSelectionChanged: (s) =>
                      onUpdate(studio.copyWith(dockStyle: s.first)),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                MiliLocale.t('شکل حباب تب فعال', 'Active tab indicator shape'),
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final ind in MiliDockIndicator.values)
                    ChoiceChip(
                      label: Text(
                        MiliLocale.t(ind.labelFa, ind.labelEn),
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                      ),
                      selected: studio.dockIndicator == ind,
                      onSelected: (_) =>
                          onUpdate(studio.copyWith(dockIndicator: ind)),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      MiliLocale.t('سرعت انیمیشن‌ها', 'Animation speed'),
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                  Text(
                    '${studio.animationSpeed.toStringAsFixed(1)}×',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: scheme.primary,
                    ),
                  ),
                ],
              ),
              Slider(
                min: 0.5,
                max: 1.6,
                divisions: 11,
                value: studio.animationSpeed,
                onChanged: (v) =>
                    onUpdate(studio.copyWith(animationSpeed: v)),
              ),
              const Divider(height: 1),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  MiliLocale.t('محوشدگی نوار پایین', 'Floating dock glass blur'),
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
                value: studio.dockBlur,
                onChanged: (v) => onUpdate(studio.copyWith(dockBlur: v)),
              ),
              if (studio.dockBlur)
                Slider(
                  min: 0.1,
                  max: 1.0,
                  divisions: 9,
                  value: studio.dockBlurStrength,
                  onChanged: (v) =>
                      onUpdate(studio.copyWith(dockBlurStrength: v)),
                ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  MiliLocale.t('نمایش برچسب تب‌ها', 'Show dock tab labels'),
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
                value: studio.dockLabels,
                onChanged: (v) => onUpdate(studio.copyWith(dockLabels: v)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  MiliLocale.t('بازخورد لمسی (Haptics)', 'Haptic feedback'),
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
                value: studio.haptics,
                onChanged: (v) => onUpdate(studio.copyWith(haptics: v)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
