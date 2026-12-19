import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../models/ui_studio_prefs.dart';
import '../state/app_state.dart';
import 'expressive.dart';
import 'mili_i18n.dart';

/// Complete localized UI Studio controls for MiliConfig's three native styles:
/// Classic (کلاسیک میلی), Obsidian (اوبسیدین), and MiliGrid (میلی‌گرید).
class UiStudioSettingsSection extends StatelessWidget {
  final AppState state;

  const UiStudioSettingsSection({super.key, required this.state});

  void _update(UiStudioPrefs next) {
    if (next.haptics) HapticFeedback.selectionClick();
    state.setUiStudio(next);
  }

  @override
  Widget build(BuildContext context) {
    final prefs = state.uiStudio.value;
    final scheme = Theme.of(context).colorScheme;
    final accent = prefs.style == MiliUiStyle.classic
        ? scheme.primary
        : prefs.accent.color;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          MiliLocale.t('۰۱ · سبک رابط کاربری', '01 · App Style'),
          icon: Symbols.dashboard_customize_rounded,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              Expanded(
                child: _StyleTile(
                  title: MiliLocale.t('کلاسیک میلی', 'Mili Classic'),
                  subtitle: MiliLocale.t('بنتو و مش پویا', 'Bento & mesh'),
                  icon: Symbols.space_dashboard_rounded,
                  selected: prefs.style == MiliUiStyle.classic,
                  accent: scheme.primary,
                  previewBg: scheme.surfaceContainerHigh,
                  onTap: () => _update(prefs.copyWith(style: MiliUiStyle.classic)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _StyleTile(
                  title: MiliLocale.t('اوبسیدین', 'Obsidian'),
                  subtitle: MiliLocale.t('پرچم نقطه‌ای و ورق‌خور', 'Dot-flag & flap'),
                  icon: Symbols.dark_mode_rounded,
                  selected: prefs.style == MiliUiStyle.obsidian,
                  accent: prefs.accent.color,
                  previewBg: prefs.ground.bg,
                  onTap: () => _update(prefs.copyWith(style: MiliUiStyle.obsidian)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _StyleTile(
                  title: MiliLocale.t('میلی‌گرید', 'MiliGrid'),
                  subtitle: MiliLocale.t('گرید شماره‌دار و موج', 'Indexed grid'),
                  icon: Symbols.grid_view_rounded,
                  selected: prefs.style == MiliUiStyle.miligrid,
                  accent: prefs.accent.color,
                  previewBg: prefs.ground.card,
                  onTap: () => _update(prefs.copyWith(style: MiliUiStyle.miligrid)),
                ),
              ),
            ],
          ),
        ),
        if (prefs.style != MiliUiStyle.classic) ...[
          const SizedBox(height: 6),
          SectionHeader(
            MiliLocale.t('۰۲ · رنگ، زمینه و نورپردازی', '02 · Accent, Ground & Glow'),
            icon: Symbols.colors_rounded,
          ),
          SettingsCard(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      MiliLocale.t('رنگ تاکیدی استودیو', 'Studio accent'),
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final a in ObsidianAccent.values)
                          _AccentChip(
                            color: a.color,
                            label: MiliLocale.t(a.labelFa, a.labelEn),
                            selected: prefs.accent == a,
                            onTap: () => _update(prefs.copyWith(accent: a)),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      MiliLocale.t('پس‌زمینه تاریک', 'Dark ground'),
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final g in ObsidianGround.values)
                          ChoiceChip(
                            label: Text(MiliLocale.t(g.labelFa, g.labelEn)),
                            selected: prefs.ground == g,
                            selectedColor: accent.withValues(alpha: 0.22),
                            onSelected: (_) => _update(prefs.copyWith(ground: g)),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              _StudioSliderTile(
                icon: Symbols.rounded_corner_rounded,
                title: MiliLocale.t('انحنای گوشه‌ها', 'Corner radius'),
                valueText: '${prefs.cornerRadius.round()} px',
                value: prefs.cornerRadius,
                min: 10,
                max: 32,
                divisions: 22,
                onChanged: (v) => _update(prefs.copyWith(cornerRadius: v)),
              ),
              SwitchListTile(
                secondary: const Icon(Symbols.flare_rounded),
                title: Text(MiliLocale.t('هاله نور محیطی', 'Ambient glow')),
                subtitle: Text(
                  MiliLocale.t(
                    'درخشش نرم رنگ تاکیدی پشت کارت اتصال',
                    'Soft accent halo behind the active connection card',
                  ),
                ),
                value: prefs.glow,
                onChanged: (v) => _update(prefs.copyWith(glow: v)),
              ),
              if (prefs.glow)
                _StudioSliderTile(
                  icon: Symbols.brightness_6_rounded,
                  title: MiliLocale.t('شدت هاله نور', 'Glow intensity'),
                  valueText: '${(prefs.glowStrength * 100).round()}%',
                  value: prefs.glowStrength,
                  min: 0.1,
                  max: 1.0,
                  divisions: 9,
                  onChanged: (v) => _update(prefs.copyWith(glowStrength: v)),
                ),
              SwitchListTile(
                secondary: const Icon(Symbols.flag_rounded),
                title: Text(MiliLocale.t('نورپردازی پرچم خروج', 'Exit flag glow')),
                value: prefs.flagGlow,
                onChanged: (v) => _update(prefs.copyWith(flagGlow: v)),
              ),
            ],
          ),
          SectionHeader(
            MiliLocale.t('۰۳ · صحنه هیرو و کنترل اتصال', '03 · Hero Scene & Connect'),
            icon: Symbols.auto_awesome_rounded,
          ),
          SettingsCard(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      MiliLocale.t('صحنه پس‌زمینه هیرو', 'Hero canvas scene'),
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final h in ObsidianHero.values)
                          ChoiceChip(
                            label: Text(MiliLocale.t(h.labelFa, h.labelEn)),
                            selected: prefs.hero == h,
                            selectedColor: accent.withValues(alpha: 0.22),
                            onSelected: (_) => _update(prefs.copyWith(hero: h)),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              SwitchListTile(
                secondary: const Icon(Symbols.star_rounded),
                title: Text(MiliLocale.t('ستاره‌های پس‌زمینه', 'Starfield backdrop')),
                value: prefs.stars,
                onChanged: (v) => _update(prefs.copyWith(stars: v)),
              ),
              SwitchListTile(
                secondary: const Icon(Symbols.flash_on_rounded),
                title: Text(MiliLocale.t('فلش لحظه اتصال', 'Arrival flash')),
                subtitle: Text(
                  MiliLocale.t(
                    'درخشش کوتاه هنگام برقراری موفق اتصال',
                    'Brief celebratory pulse the instant VPN connects',
                  ),
                ),
                value: prefs.arrivalFlash,
                onChanged: (v) => _update(prefs.copyWith(arrivalFlash: v)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      MiliLocale.t('سبک تابلوی خروج', 'Exit board style'),
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final b in ObsidianBoard.values)
                          ChoiceChip(
                            label: Text(MiliLocale.t(b.labelFa, b.labelEn)),
                            selected: prefs.board == b,
                            selectedColor: accent.withValues(alpha: 0.22),
                            onSelected: (_) => _update(prefs.copyWith(board: b)),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      MiliLocale.t('سبک دکمه اتصال', 'Connect control style'),
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final c in ObsidianConnectStyle.values)
                          ChoiceChip(
                            label: Text(MiliLocale.t(c.labelFa, c.labelEn)),
                            selected: prefs.connectStyle == c,
                            selectedColor: accent.withValues(alpha: 0.22),
                            onSelected: (_) =>
                                _update(prefs.copyWith(connectStyle: c)),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (prefs.style == MiliUiStyle.obsidian) ...[
            SectionHeader(
              MiliLocale.t('۰۴ · بلوک‌های داشبورد و ترتیب', '04 · Home Blocks & Order'),
              icon: Symbols.reorder_rounded,
            ),
            SettingsCard(
              children: [
                for (var i = 0; i < prefs.orderedBlocks.length; i++)
                  _BlockOrderTile(
                    block: prefs.orderedBlocks[i],
                    visible: !prefs.hiddenBlocks.contains(prefs.orderedBlocks[i]),
                    canMoveUp: i > 0,
                    canMoveDown: i < prefs.orderedBlocks.length - 1,
                    onToggle: (show) {
                      final hidden = Set<ObsidianBlock>.from(prefs.hiddenBlocks);
                      if (show) {
                        hidden.remove(prefs.orderedBlocks[i]);
                      } else {
                        hidden.add(prefs.orderedBlocks[i]);
                      }
                      _update(prefs.copyWith(hiddenBlocks: hidden));
                    },
                    onMove: (delta) {
                      final list = List<ObsidianBlock>.from(prefs.orderedBlocks);
                      final target = i + delta;
                      if (target < 0 || target >= list.length) return;
                      final item = list.removeAt(i);
                      list.insert(target, item);
                      _update(prefs.copyWith(blocks: list));
                    },
                  ),
              ],
            ),
          ],
          if (prefs.style == MiliUiStyle.miligrid) ...[
            SectionHeader(
              MiliLocale.t('۰۴ · تنظیمات اختصاصی میلی‌گرید', '04 · MiliGrid Options'),
              icon: Symbols.grid_view_rounded,
            ),
            SettingsCard(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        MiliLocale.t('شکل گوشه کاشی‌ها', 'Tile corner shape'),
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final c in MiliGridCorners.values)
                            ChoiceChip(
                              label: Text(MiliLocale.t(c.labelFa, c.labelEn)),
                              selected: prefs.gridCorners == c,
                              selectedColor: accent.withValues(alpha: 0.22),
                              onSelected: (_) =>
                                  _update(prefs.copyWith(gridCorners: c)),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        MiliLocale.t('کنترل اتصال میلی‌گرید', 'MiliGrid connect style'),
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final c in MiliGridConnectStyle.values)
                            ChoiceChip(
                              label: Text(MiliLocale.t(c.labelFa, c.labelEn)),
                              selected: prefs.gridConnectStyle == c,
                              selectedColor: accent.withValues(alpha: 0.22),
                              onSelected: (_) =>
                                  _update(prefs.copyWith(gridConnectStyle: c)),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  secondary: const Icon(Symbols.waves_rounded),
                  title: Text(MiliLocale.t('موج زنده ترافیک', 'Live traffic wave')),
                  value: prefs.gridWave,
                  onChanged: (v) => _update(prefs.copyWith(gridWave: v)),
                ),
                SwitchListTile(
                  secondary: const Icon(Symbols.tag_rounded),
                  title: Text(MiliLocale.t('شماره‌گذاری کاشی‌ها (01..06)', 'Tile index numbers')),
                  value: prefs.gridIndexes,
                  onChanged: (v) => _update(prefs.copyWith(gridIndexes: v)),
                ),
                SwitchListTile(
                  secondary: const Icon(Symbols.touch_app_rounded),
                  title: Text(MiliLocale.t('واکنش لمسی فنری کاشی‌ها', 'Playful spring touch')),
                  value: prefs.gridPlayfulTouch,
                  onChanged: (v) => _update(prefs.copyWith(gridPlayfulTouch: v)),
                ),
              ],
            ),
          ],
          SectionHeader(
            MiliLocale.t('۰۵ · حرکت، فیزیک و داک پایین', '05 · Motion, Physics & Dock'),
            icon: Symbols.animation_rounded,
          ),
          SettingsCard(
            children: [
              _StudioSliderTile(
                icon: Symbols.speed_rounded,
                title: MiliLocale.t('سرعت انیمیشن‌ها', 'Animation speed'),
                valueText: '${prefs.motionSpeed.toStringAsFixed(2)}×',
                value: prefs.motionSpeed,
                min: 0.5,
                max: 2.0,
                divisions: 6,
                onChanged: (v) => _update(prefs.copyWith(motionSpeed: v)),
              ),
              SwitchListTile(
                secondary: const Icon(Symbols.compress_rounded),
                title: Text(MiliLocale.t('فشار فنری کارت‌ها', 'Spring press')),
                value: prefs.springPress,
                onChanged: (v) => _update(prefs.copyWith(springPress: v)),
              ),
              SwitchListTile(
                secondary: const Icon(Symbols.view_in_ar_rounded),
                title: Text(MiliLocale.t('عمق سه‌بعدی کارت‌ها', '3D card depth')),
                value: prefs.tilt3d,
                onChanged: (v) => _update(prefs.copyWith(tilt3d: v)),
              ),
              SwitchListTile(
                secondary: const Icon(Symbols.pin_rounded),
                title: Text(MiliLocale.t('چرخاننده اعداد زنده', 'Rolling numbers')),
                value: prefs.rollingNumbers,
                onChanged: (v) => _update(prefs.copyWith(rollingNumbers: v)),
              ),
              const Divider(height: 1),
              SwitchListTile(
                secondary: const Icon(Symbols.blur_on_rounded),
                title: Text(MiliLocale.t('تاری شیشه‌ای نوار پایین', 'Dock glass blur')),
                value: prefs.dockBlur,
                onChanged: (v) => _update(prefs.copyWith(dockBlur: v)),
              ),
              if (prefs.dockBlur)
                _StudioSliderTile(
                  icon: Symbols.blur_linear_rounded,
                  title: MiliLocale.t('شدت تاری داک', 'Dock blur strength'),
                  valueText: '${(prefs.dockBlurStrength * 100).round()}%',
                  value: prefs.dockBlurStrength,
                  min: 0.1,
                  max: 1.0,
                  divisions: 9,
                  onChanged: (v) => _update(prefs.copyWith(dockBlurStrength: v)),
                ),
              SwitchListTile(
                secondary: const Icon(Symbols.label_rounded),
                title: Text(MiliLocale.t('برچسب متنی تب‌های پایین', 'Dock text labels')),
                value: prefs.dockLabels,
                onChanged: (v) => _update(prefs.copyWith(dockLabels: v)),
              ),
              SwitchListTile(
                secondary: const Icon(Symbols.radio_button_checked_rounded),
                title: Text(MiliLocale.t('کپسول وضعیت اتصال در هدر', 'Header status pill')),
                value: prefs.statusPill,
                onChanged: (v) => _update(prefs.copyWith(statusPill: v)),
              ),
            ],
          ),
          SectionHeader(
            MiliLocale.t('۰۶ · ردیف نودها، تراکم و لمس', '06 · Node Rows, Density & Haptics'),
            icon: Symbols.tune_rounded,
          ),
          SettingsCard(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      MiliLocale.t('تراکم چیدمان', 'Layout density'),
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final d in ObsidianDensity.values)
                          ChoiceChip(
                            label: Text(MiliLocale.t(d.labelFa, d.labelEn)),
                            selected: prefs.density == d,
                            selectedColor: accent.withValues(alpha: 0.22),
                            onSelected: (_) => _update(prefs.copyWith(density: d)),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              SwitchListTile(
                secondary: const Icon(Symbols.flag_circle_rounded),
                title: Text(MiliLocale.t('نمایش پرچم کشور در کارت‌ها', 'Show country flags')),
                value: prefs.rowFlag,
                onChanged: (v) => _update(prefs.copyWith(rowFlag: v)),
              ),
              SwitchListTile(
                secondary: const Icon(Symbols.signal_cellular_alt_rounded),
                title: Text(MiliLocale.t('میله سیگنال کیفیت پینگ', 'Signal bars')),
                value: prefs.rowSignal,
                onChanged: (v) => _update(prefs.copyWith(rowSignal: v)),
              ),
              SwitchListTile(
                secondary: const Icon(Symbols.network_ping_rounded),
                title: Text(MiliLocale.t('عدد پینگ میلی‌ثانیه', 'Ping milliseconds')),
                value: prefs.rowPing,
                onChanged: (v) => _update(prefs.copyWith(rowPing: v)),
              ),
              SwitchListTile(
                secondary: const Icon(Symbols.dns_rounded),
                title: Text(MiliLocale.t('برچسب پروتکل و هسته', 'Protocol & core badge')),
                value: prefs.rowProtocol,
                onChanged: (v) => _update(prefs.copyWith(rowProtocol: v)),
              ),
              const Divider(height: 1),
              SwitchListTile(
                secondary: const Icon(Symbols.dialpad_rounded),
                title: Text(MiliLocale.t('اعداد هم‌عرض (Tabular)', 'Tabular figures')),
                value: prefs.tabularNumbers,
                onChanged: (v) => _update(prefs.copyWith(tabularNumbers: v)),
              ),
              SwitchListTile(
                secondary: const Icon(Symbols.vibration_rounded),
                title: Text(MiliLocale.t('بازخورد لرزشی (Haptics)', 'Haptic feedback')),
                value: prefs.haptics,
                onChanged: (v) => _update(prefs.copyWith(haptics: v)),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _StyleTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final bool selected;
  final Color accent;
  final Color previewBg;
  final VoidCallback onTap;

  const _StyleTile({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.selected,
    required this.accent,
    required this.previewBg,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: selected
          ? accent.withValues(alpha: 0.14)
          : scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected
                  ? accent
                  : scheme.outlineVariant.withValues(alpha: 0.5),
              width: selected ? 1.8 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: previewBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: accent.withValues(alpha: 0.45)),
                    ),
                    child: Icon(icon, size: 17, color: accent),
                  ),
                  const Spacer(),
                  if (selected)
                    Icon(Symbols.check_circle_rounded, size: 18, color: accent),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AccentChip extends StatelessWidget {
  final Color color;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _AccentChip({
    required this.color,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? color.withValues(alpha: 0.20)
              : scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected
                ? color
                : scheme.outlineVariant.withValues(alpha: 0.4),
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StudioSliderTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String valueText;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onChanged;

  const _StudioSliderTile({
    required this.icon,
    required this.title,
    required this.valueText,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
      child: Column(
        children: [
          Row(
            children: [
              Icon(icon, size: 20),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                valueText,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            ],
          ),
          Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

class _BlockOrderTile extends StatelessWidget {
  final ObsidianBlock block;
  final bool visible;
  final bool canMoveUp;
  final bool canMoveDown;
  final ValueChanged<bool> onToggle;
  final ValueChanged<int> onMove;

  const _BlockOrderTile({
    required this.block,
    required this.visible,
    required this.canMoveUp,
    required this.canMoveDown,
    required this.onToggle,
    required this.onMove,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Switch(value: visible, onChanged: onToggle),
      title: Text(MiliLocale.t(block.labelFa, block.labelEn)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: const Icon(Symbols.arrow_upward_rounded, size: 18),
            onPressed: canMoveUp ? () => onMove(-1) : null,
          ),
          IconButton(
            icon: const Icon(Symbols.arrow_downward_rounded, size: 18),
            onPressed: canMoveDown ? () => onMove(1) : null,
          ),
        ],
      ),
    );
  }
}
