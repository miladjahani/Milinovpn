import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../models/mihomo_profile.dart';
import '../models/mihomo_routes.dart';
import '../services/mihomo_controller.dart';
import '../services/mihomo_node_scorer.dart';
import '../services/my_ip.dart';
import '../state/app_state.dart';
import 'country_flag.dart';
import 'expressive.dart';
import 'mili_i18n.dart';
import 'nodes_hub_tab.dart';

/// Native concurrent multi-node category routing for BOTH
/// Mihomo and Concord cores.
///
/// Every enabled category owns its own proxy group, auto-failover companion,
/// and dedicated local probe listener so multiple distinct nodes run
/// simultaneously for AI, Streaming, Dev, Social, Gaming, Finance, or custom
/// user categories.
class MihomoRoutesPage extends StatefulWidget {
  const MihomoRoutesPage({super.key});

  @override
  State<MihomoRoutesPage> createState() => _MihomoRoutesPageState();
}

class _MihomoRoutesPageState extends State<MihomoRoutesPage> {
  List<MihomoGroupInfo> _groups = const [];
  bool _loading = false;
  bool _assigning = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    final state = AppScope.read(context);
    setState(() => _loading = true);
    List<MihomoGroupInfo> groups = const [];
    if (MihomoController.isSupported && state.isConnected && state.isClashLike) {
      groups = await MihomoController.groups();
    }
    if (groups.isEmpty || groups.every((g) => g.nodes.isEmpty)) {
      groups = state.fallbackClashGroups();
    }
    if (!mounted) return;
    setState(() {
      _groups = groups;
      _loading = false;
    });
    if (state.isConnected && state.isClashLike) {
      state.refreshMihomoRouteIps();
    }
  }

  MihomoGroupInfo? _groupOf(MihomoRouteGroup route) {
    for (final group in _groups) {
      if (group.name == route.groupName) return group;
    }
    return null;
  }

  /// Auto-assigns distinct lowest-latency live nodes across enabled categories
  /// so multiple categories run concurrently over separate tunnels (concurrent multi-tunnel).
  Future<void> _autoAssignDistinct(AppState state) async {
    if (_assigning) return;
    setState(() => _assigning = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      var groups = _groups;
      if (groups.isEmpty && state.isConnected && state.isClashLike) {
        groups = await MihomoController.testGroup(MihomoConfigBuilder.groupName);
      }
      if (groups.isEmpty) {
        groups = state.fallbackClashGroups();
      }
      final globalInfo = groups
          .where((g) => g.name == MihomoConfigBuilder.groupName)
          .firstOrNull;
      bool isMetaGroup(String name) =>
          name == 'DIRECT' ||
          name == 'REJECT' ||
          name == MihomoRoutes.globalGroup ||
          name.startsWith('${MihomoRoutes.globalGroup}-') ||
          name == 'MILI-ENTRY' ||
          name == 'MILI-CONCORD-ENTRY' ||
          name.contains('-AUTO-') ||
          name.contains('-FAILOVER-');
      final candidates = <MihomoNodeInfo>[
        ...?globalInfo?.nodes.where((n) => !isMetaGroup(n.name)),
      ];
      candidates.sort((a, b) {
        final da = (a.delay != null && a.delay! > 0) ? a.delay! : 999999;
        final db = (b.delay != null && b.delay! > 0) ? b.delay! : 999999;
        return da.compareTo(db);
      });
      if (candidates.isEmpty) {
        if (mounted) {
          messenger.showSnackBar(
            SnackBar(
              content: Text(
                MiliLocale.t(
                  'ابتدا با Concord یا Mihomo متصل شوید تا نودها بارگذاری شوند.',
                  'Connect with Concord or Mihomo first to load live nodes.',
                ),
              ),
            ),
          );
        }
        return;
      }

      var updated = state.activeClashRoutes;
      var cursor = 0;
      var assigned = 0;
      for (final route in updated.groups) {
        if (route.isGlobal || !route.enabled) continue;
        if (route.mode == MihomoRouteMode.direct ||
            route.mode == MihomoRouteMode.reject) {
          continue;
        }
        final picked = candidates[cursor % candidates.length].name;
        cursor++;
        await MihomoController.select(route.groupName, picked);
        updated = updated.update(
          route.id,
          (item) => item.copyWith(
            mode: MihomoRouteMode.manual,
            selected: picked,
          ),
        );
        assigned++;
      }
      await state.saveActiveClashRoutes(updated);
      await _load();
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              MiliLocale.t(
                '$assigned دسته به صورت همزمان به نودهای مجزا متصل شدند.',
                'Assigned $assigned categories to concurrent distinct nodes.',
              ),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _assigning = false);
    }
  }

  Future<void> _addCategoryDialog(AppState state) async {
    final routes = state.activeClashRoutes;
    final availablePacks = [
      for (final pack in MihomoRoutes.extraPacks)
        if (!routes.hasGroup(pack.id)) pack,
    ];
    final nameCtrl = TextEditingController();
    final domainsCtrl = TextEditingController();
    final cidrsCtrl = TextEditingController();
    var mode = MihomoRouteMode.manual;

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(
            18,
            4,
            18,
            MediaQuery.viewInsetsOf(context).bottom + 20,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  MiliLocale.t('افزودن دسته مسیریابی جدید', 'Add routing category'),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  MiliLocale.t(
                    'هر دسته می‌تواند به صورت همزمان از یک نود مجزا، مستقیم یا مسدود عبور کند (سازگار با Concord و Mihomo).',
                    'Each category can concurrently use its own dedicated node, bypass direct, or block (Concord & Mihomo).',
                  ),
                  style: TextStyle(
                    fontSize: 11.5,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                if (availablePacks.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text(
                    MiliLocale.t('پک‌های آماده (یک‌لمسی)', 'One-tap category packs'),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final pack in availablePacks)
                        ActionChip(
                          avatar: const Icon(Symbols.add_circle_rounded, size: 17),
                          label: Text(MiliLocale.t(pack.titleFa, pack.titleEn)),
                          onPressed: () async {
                            final next = state.activeClashRoutes.addCustom(
                              MihomoRouteGroup(
                                id: pack.id,
                                label: MiliLocale.t(pack.titleFa, pack.titleEn),
                                isCustom: true,
                                enabled: true,
                                preset: false,
                                mode: pack.defaultMode,
                                domains: pack.domains,
                              ),
                            );
                            await state.saveActiveClashRoutes(next);
                            if (context.mounted) Navigator.of(context).pop();
                          },
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 16),
                Text(
                  MiliLocale.t('یا ساخت دسته سفارشی', 'Or create custom category'),
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: nameCtrl,
                  decoration: InputDecoration(
                    labelText: MiliLocale.t('نام دسته (مثلاً صرافی یا بازی)', 'Category name'),
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: domainsCtrl,
                  minLines: 3,
                  maxLines: 5,
                  decoration: InputDecoration(
                    labelText: MiliLocale.t('دامنه‌ها (هر خط یک دامنه)', 'Domains (one per line)'),
                    hintText: 'example.com\napi.service.org',
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: cidrsCtrl,
                  minLines: 2,
                  maxLines: 3,
                  decoration: InputDecoration(
                    labelText: MiliLocale.t('آی‌پی / CIDR اختیاری', 'Optional IP / CIDR'),
                    hintText: '1.1.1.0/24',
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final entry in [
                      (MihomoRouteMode.manual, MiliLocale.t('نود مجزا', 'Dedicated node')),
                      (MihomoRouteMode.auto, MiliLocale.t('سریع‌ترین', 'Fastest')),
                      (MihomoRouteMode.direct, MiliLocale.t('مستقیم', 'Direct')),
                      (MihomoRouteMode.reject, MiliLocale.t('مسدود', 'Block')),
                    ])
                      ChoiceChip(
                        label: Text(entry.$2),
                        selected: mode == entry.$1,
                        onSelected: (_) => setSheet(() => mode = entry.$1),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () async {
                      final label = nameCtrl.text.trim();
                      if (label.isEmpty) return;
                      final slug = 'custom_${DateTime.now().millisecondsSinceEpoch % 100000}';
                      final domains = domainsCtrl.text
                          .split(RegExp(r'[\n,]'))
                          .map((e) => e.trim().toLowerCase())
                          .where((e) => e.isNotEmpty)
                          .toSet()
                          .toList();
                      final cidrs = cidrsCtrl.text
                          .split(RegExp(r'[\n,]'))
                          .map((e) => e.trim())
                          .where((e) => e.isNotEmpty)
                          .toSet()
                          .toList();
                      final next = state.activeClashRoutes.addCustom(
                        MihomoRouteGroup(
                          id: slug,
                          label: label,
                          isCustom: true,
                          enabled: true,
                          preset: false,
                          mode: mode,
                          domains: domains,
                          ipCidrs: cidrs,
                        ),
                      );
                      await state.saveActiveClashRoutes(next);
                      if (context.mounted) Navigator.of(context).pop();
                    },
                    icon: const Icon(Symbols.add_rounded),
                    label: Text(MiliLocale.t('افزودن دسته', 'Add category')),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    nameCtrl.dispose();
    domainsCtrl.dispose();
    cidrsCtrl.dispose();
  }

  Future<void> _editDomains(AppState state, MihomoRouteGroup route) async {
    final domainsCtrl = TextEditingController(text: route.domains.join('\n'));
    final cidrsCtrl = TextEditingController(text: route.ipCidrs.join('\n'));
    final saved = await showDialog<({List<String> domains, List<String> cidrs})>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          MiliLocale.t(
            'قوانین ${route.label ?? route.groupName}',
            '${route.label ?? route.groupName} rules',
          ),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                MiliLocale.t(
                  'هر دامنه در یک خط. زیردامنه‌ها هم پوشش داده می‌شوند.',
                  'One domain per line. Subdomains are covered too.',
                ),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              TextField(
                controller: domainsCtrl,
                minLines: 4,
                maxLines: 8,
                keyboardType: TextInputType.multiline,
                decoration: const InputDecoration(
                  hintText: 'example.com\napi.example.com',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                MiliLocale.t(
                  'آی‌پی یا CIDR (اختیاری، هر خط یک مورد):',
                  'IP / CIDR rules (optional, one per line):',
                ),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 6),
              TextField(
                controller: cidrsCtrl,
                minLines: 2,
                maxLines: 4,
                keyboardType: TextInputType.multiline,
                decoration: const InputDecoration(
                  hintText: '8.8.8.0/24\n1.1.1.1/32',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(MiliLocale.t('انصراف', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop((
              domains: domainsCtrl.text
                  .split(RegExp(r'[\n,]'))
                  .map((line) => line.trim().toLowerCase())
                  .where((line) => line.isNotEmpty)
                  .toSet()
                  .toList(),
              cidrs: cidrsCtrl.text
                  .split(RegExp(r'[\n,]'))
                  .map((line) => line.trim())
                  .where((line) => line.isNotEmpty)
                  .toSet()
                  .toList(),
            )),
            child: Text(MiliLocale.t('ذخیره', 'Save')),
          ),
        ],
      ),
    );
    domainsCtrl.dispose();
    cidrsCtrl.dispose();
    if (saved == null) return;
    await state.saveActiveClashRoutes(
      state.activeClashRoutes.update(
        route.id,
        (item) => item.copyWith(
          domains: saved.domains,
          ipCidrs: saved.cidrs,
        ),
      ),
    );
  }

  Future<void> _pickNode(AppState state, MihomoRouteGroup route) async {
    var groups = _groups;
    if (groups.isEmpty) {
      await _load();
      groups = _groups;
    }
    if (!mounted) return;
    var info = _groupOf(route);
    final messenger = ScaffoldMessenger.of(context);
    final engineName = state.isConcord ? 'Concord' : 'Mihomo';
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheet) {
          Future<void> testAll() async {
            setSheet(() {});
            final fresh = await MihomoController.testGroup(route.groupName);
            if (!context.mounted) return;
            setSheet(() {
              groups = fresh;
              for (final group in fresh) {
                if (group.name == route.groupName) info = group;
              }
            });
            if (mounted) setState(() => _groups = fresh);
          }

          Future<void> choose(String node) async {
            final ok = await MihomoController.select(route.groupName, node);
            if (!context.mounted) return;
            if (ok) {
              await state.saveActiveClashRoutes(
                state.activeClashRoutes.update(
                  route.id,
                  (item) => item.copyWith(
                    mode: MihomoRouteMode.manual,
                    selected: node,
                  ),
                ),
              );
              state.refreshMihomoRouteIps();
            }
            Navigator.of(context).pop();
            messenger.showSnackBar(
              SnackBar(
                content: Text(
                  ok
                      ? MiliLocale.t('نود انتخاب شد: $node', 'Node set: $node')
                      : MiliLocale.t(
                          'هسته پاسخ نداد؛ اتصال $engineName را بررسی کنید.',
                          'The core did not answer. Check your $engineName connection.',
                        ),
                ),
              ),
            );
          }

          final nodes = info?.nodes ?? const <MihomoNodeInfo>[];

          Future<void> pickSmart() async {
            final portMap = MihomoConfigBuilder.listenerPortsFor(state.activeClashRoutes);
            final port = portMap[route.id] ??
                state.activeProxyPort ??
                (state.isConcord
                    ? state.device.concordMixedPort
                    : state.device.mihomoMixedPort);
            final winner = await MihomoNodeScorer.rankAndSelectBest(
              route.groupName,
              proxyPort: port,
            );
            if (!context.mounted) return;
            if (winner != null) {
              await state.saveActiveClashRoutes(
                state.activeClashRoutes.update(
                  route.id,
                  (item) => item.copyWith(
                    mode: MihomoRouteMode.manual,
                    selected: winner,
                  ),
                ),
              );
              await state.refreshMihomoRouteIps();
            }
            if (!context.mounted) return;
            Navigator.of(context).pop();
            messenger.showSnackBar(
              SnackBar(
                content: Text(
                  winner == null
                      ? MiliLocale.t(
                          'هیچ نود زنده‌ای پیدا نشد.',
                          'No live node was found.',
                        )
                      : MiliLocale.t(
                          'نود هوشمند انتخاب شد: $winner',
                          'Smart node selected: $winner',
                        ),
                ),
              ),
            );
          }

          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          MiliLocale.t(
                            'نود ${route.label ?? route.groupName}',
                            '${route.label ?? route.groupName} node',
                          ),
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: testAll,
                        icon: const Icon(Symbols.speed_rounded, size: 18),
                        label: Text(MiliLocale.t('تست همه', 'Test all')),
                      ),
                      TextButton.icon(
                        onPressed: nodes.isEmpty ? null : pickSmart,
                        icon: const Icon(
                          Symbols.auto_awesome_rounded,
                          size: 18,
                        ),
                        label: Text(MiliLocale.t('هوشمند', 'Smart')),
                      ),
                    ],
                  ),
                  if (nodes.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 26),
                      child: Text(
                        MiliLocale.t(
                          'برای دیدن و انتخاب نودهای زنده، اول با $engineName وصل شوید.',
                          'Connect with $engineName first to inspect and select live nodes.',
                        ),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                    )
                  else
                    Flexible(
                      child: GridView.builder(
                        shrinkWrap: true,
                        padding: const EdgeInsets.only(top: 6, bottom: 8),
                        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          mainAxisSpacing: 8,
                          crossAxisSpacing: 8,
                          mainAxisExtent: 74,
                        ),
                        itemCount: nodes.length,
                        itemBuilder: (context, index) {
                          final node = nodes[index];
                          final current = info?.now == node.name;
                          return CompactNodeCard(
                            title: node.name,
                            protocol: node.name == 'DIRECT'
                                ? 'DIRECT'
                                : node.name == 'REJECT'
                                ? 'BLOCK'
                                : engineName,
                            pingMs: node.delay,
                            selected: current,
                            onTap: () => choose(node.name),
                            onPingTap: testAll,
                          );
                        },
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

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final routes = state.activeClashRoutes;
    final engineLabel = state.isConcord ? 'Concord' : 'Mihomo';
    final activeCategories = routes.groups
        .where((g) => !g.isGlobal && g.enabled)
        .length;
    final distinctNodes = <String>{
      for (final g in routes.groups)
        if (g.enabled &&
            g.mode != MihomoRouteMode.direct &&
            g.mode != MihomoRouteMode.reject)
          if ((_groupOf(g)?.now ?? g.selected) != null)
            (_groupOf(g)?.now ?? g.selected)!,
    };

    return Scaffold(
      appBar: ExpressiveSubpageHeader(
        title: MiliLocale.t(
          'مسیریابی همزمان چندنوده ($engineLabel)',
          'Multi-Node Routes ($engineLabel)',
        ),
        subtitle: MiliLocale.t(
          'اتصال همزمان هر دسته به نود مجزا (بومی برای Concord و Mihomo)',
          'Concurrent per-category node routing (native for Concord & Mihomo)',
        ),
        actions: [
          IconButton(
            tooltip: MiliLocale.t('افزودن دسته', 'Add category'),
            onPressed: () => _addCategoryDialog(state),
            icon: const Icon(Symbols.add_circle_rounded),
          ),
          IconButton(
            tooltip: MiliLocale.t('بارگذاری نودها', 'Reload nodes'),
            onPressed: _loading ? null : _load,
            icon: _loading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Symbols.refresh_rounded),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _addCategoryDialog(state),
        icon: const Icon(Symbols.add_rounded),
        label: Text(MiliLocale.t('دسته جدید', 'New category')),
      ),
      body: ExpressivePageBackdrop(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 92),
          children: [
            BentoSurface(
              highlight: state.isConnected && state.isClashLike,
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      BentoIcon(
                        Symbols.hub_rounded,
                        box: 40,
                        size: 20,
                        filled: true,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              MiliLocale.t(
                                '$activeCategories دسته فعال · ${distinctNodes.length} نود همزمان',
                                '$activeCategories active categories · ${distinctNodes.length} concurrent nodes',
                              ),
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              MiliLocale.t(
                                'هسته فعال: $engineLabel · هر دسته پورت و گروه مستقل خود را دارد',
                                'Engine: $engineLabel · Each category runs its own tunnel group',
                              ),
                              style: TextStyle(
                                fontSize: 10.5,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.tonalIcon(
                      onPressed: _assigning
                          ? null
                          : () => _autoAssignDistinct(state),
                      icon: _assigning
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Symbols.auto_awesome_rounded, size: 18),
                      label: Text(
                        MiliLocale.t(
                          'تخصیص خودکار نودهای مجزا به دسته‌ها',
                          'Auto-assign distinct nodes per category',
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            for (final route in routes.groups)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _RouteCard(
                  route: route,
                  info: _groupOf(route),
                  liveExit: state.mihomoRouteIps[route.id],
                  onChanged: (next) => state.saveActiveClashRoutes(
                    routes.update(route.id, (_) => next),
                  ),
                  onDelete: route.isCustom
                      ? () => state.saveActiveClashRoutes(routes.removeCustom(route.id))
                      : null,
                  onPickNode: () => _pickNode(state, route),
                  onEditDomains: () => _editDomains(state, route),
                  domains: routes.domainsOf(route).length,
                  cidrs: routes.ipCidrsOf(route).length,
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
              child: Text(
                MiliLocale.t(
                  'قانون‌ها به ترتیب نوشته می‌شوند: دسته‌های فعال (دستی، سریع‌ترین، مستقیم یا مسدود)، سپس گروه جهانی. '
                  'هر دسته تونل و گروه Failover مستقل دارد تا در صورت قطع نود، بقیه دسته‌ها بدون اختلال ادامه دهند.',
                  'Rules run in order: enabled categories (manual, fastest, direct or block), then the global group. '
                  'Each category owns an independent tunnel & failover group so multiple nodes run simultaneously.',
                ),
                style: TextStyle(
                  fontSize: 9.5,
                  height: 1.55,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RouteCard extends StatelessWidget {
  final MihomoRouteGroup route;
  final MihomoGroupInfo? info;
  final ({String? node, IpInfo? ip})? liveExit;
  final int domains;
  final int cidrs;
  final ValueChanged<MihomoRouteGroup> onChanged;
  final VoidCallback? onDelete;
  final VoidCallback onPickNode;
  final VoidCallback onEditDomains;

  const _RouteCard({
    required this.route,
    required this.info,
    required this.liveExit,
    required this.domains,
    required this.cidrs,
    required this.onChanged,
    required this.onDelete,
    required this.onPickNode,
    required this.onEditDomains,
  });

  static const _icons = <String, IconData>{
    'ai': Symbols.smart_toy_rounded,
    'streaming': Symbols.play_circle_rounded,
    'dev': Symbols.terminal_rounded,
    'social': Symbols.forum_rounded,
    'gaming': Symbols.sports_esports_rounded,
    'finance': Symbols.account_balance_wallet_rounded,
    'apple_google': Symbols.cloud_done_rounded,
    'iran_direct': Symbols.account_balance_rounded,
    'global': Symbols.public_rounded,
  };

  static const _labels = <String, (String, String)>{
    'ai': ('هوش مصنوعی', 'AI'),
    'streaming': ('پخش ویدیو', 'Streaming'),
    'dev': ('توسعه و کدنویسی', 'Development'),
    'social': ('شبکه‌های اجتماعی', 'Social'),
    'gaming': ('گیمینگ و بازی', 'Gaming'),
    'finance': ('مالی و کریپتو', 'Finance & Crypto'),
    'apple_google': ('گوگل و اپل', 'Google & Apple'),
    'iran_direct': ('ایران و بانک (مستقیم)', 'Iran & Banking'),
    'global': ('جهانی (سایر ترافیک)', 'Global (Default)'),
  };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (fa, en) = _labels[route.id] ?? (route.label ?? route.id, route.label ?? route.id);
    final node = info?.now ?? liveExit?.node ?? route.selected;
    final delay = info?.nodes
        .where((item) => item.name == node)
        .map((item) => item.delayLabel)
        .firstOrNull;
    final exitIp = liveExit?.ip;
    final active = route.isGlobal || route.enabled;
    final usesProxy = route.mode == MihomoRouteMode.manual ||
        route.mode == MihomoRouteMode.auto;

    return Opacity(
      opacity: active ? 1 : 0.55,
      child: BentoSurface(
        highlight: active && (route.locked || route.mode == MihomoRouteMode.auto),
        padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 10, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                BentoIcon(
                  _icons[route.id] ?? Symbols.alt_route_rounded,
                  size: 19,
                  box: 38,
                  filled: active,
                  color: active ? scheme.primary : scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        route.label ?? MiliLocale.t(fa, en),
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        route.isGlobal
                            ? MiliLocale.t(
                                'هر چیزی که قانونی ندارد',
                                'Everything no rule matched',
                              )
                            : MiliLocale.t(
                                '$domains دامنه${cidrs > 0 ? ' · $cidrs IP' : ''} · ${route.groupName}',
                                '$domains domains${cidrs > 0 ? ' · $cidrs IP' : ''} · ${route.groupName}',
                              ),
                        style: TextStyle(
                          fontSize: 9.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (onDelete != null)
                  IconButton(
                    tooltip: MiliLocale.t('حذف دسته', 'Delete category'),
                    visualDensity: VisualDensity.compact,
                    onPressed: onDelete,
                    icon: Icon(
                      Symbols.delete_outline_rounded,
                      size: 18,
                      color: scheme.error,
                    ),
                  ),
                if (!route.isGlobal)
                  Switch(
                    value: route.enabled,
                    onChanged: (value) =>
                        onChanged(route.copyWith(enabled: value)),
                  ),
              ],
            ),
            if (active && !route.isGlobal) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _ModeChip(
                    label: MiliLocale.t('دستی', 'Manual'),
                    icon: Symbols.touch_app_rounded,
                    selected: route.mode == MihomoRouteMode.manual,
                    onTap: () => onChanged(
                      route.copyWith(mode: MihomoRouteMode.manual),
                    ),
                  ),
                  _ModeChip(
                    label: MiliLocale.t('سریع‌ترین', 'Fastest'),
                    icon: Symbols.bolt_rounded,
                    selected: route.mode == MihomoRouteMode.auto,
                    onTap: () => onChanged(
                      route.copyWith(mode: MihomoRouteMode.auto),
                    ),
                  ),
                  _ModeChip(
                    label: MiliLocale.t('مستقیم', 'Direct'),
                    icon: Symbols.call_split_rounded,
                    selected: route.mode == MihomoRouteMode.direct,
                    onTap: () => onChanged(
                      route.copyWith(mode: MihomoRouteMode.direct),
                    ),
                  ),
                  _ModeChip(
                    label: MiliLocale.t('مسدود', 'Block'),
                    icon: Symbols.block_rounded,
                    selected: route.mode == MihomoRouteMode.reject,
                    onTap: () => onChanged(
                      route.copyWith(mode: MihomoRouteMode.reject),
                    ),
                  ),
                  if (!route.isCustom)
                    _ModeChip(
                      label: MiliLocale.t('پیش‌فرض‌ها', 'Presets'),
                      icon: Symbols.list_alt_rounded,
                      selected: route.preset,
                      onTap: () =>
                          onChanged(route.copyWith(preset: !route.preset)),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: route.mode == MihomoRouteMode.manual
                          ? onPickNode
                          : null,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: [
                            if (exitIp != null && (exitIp.country?.isNotEmpty ?? false)) ...[
                              CountryFlagBadge.small(countryCode: exitIp.country),
                              const SizedBox(width: 6),
                            ] else ...[
                              Icon(
                                usesProxy
                                    ? Symbols.dns_rounded
                                    : (route.mode == MihomoRouteMode.direct
                                          ? Symbols.call_split_rounded
                                          : Symbols.block_rounded),
                                size: 15,
                                color: scheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 6),
                            ],
                            Expanded(
                              child: Text(
                                !usesProxy
                                    ? (route.mode == MihomoRouteMode.direct
                                          ? MiliLocale.t('عبور مستقیم بدون VPN', 'Bypass tunnel (Direct)')
                                          : MiliLocale.t('مسدودسازی ترافیک', 'Traffic blocked (Reject)'))
                                    : (node == null
                                          ? MiliLocale.t('نودی انتخاب نشده', 'No node chosen')
                                          : '$node${delay == null ? '' : ' · $delay'}${exitIp != null ? ' · ${exitIp.ip}' : ''}'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                            if (route.mode == MihomoRouteMode.manual)
                              Icon(
                                Symbols.expand_more_rounded,
                                size: 17,
                                color: scheme.onSurfaceVariant,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: MiliLocale.t('ویرایش دامنه‌ها و IP', 'Edit domains & IPs'),
                    visualDensity: VisualDensity.compact,
                    onPressed: onEditDomains,
                    icon: const Icon(Symbols.edit_note_rounded, size: 19),
                  ),
                ],
              ),
            ],
            if (active && route.isGlobal) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _ModeChip(
                    label: MiliLocale.t('قفل خروج', 'Exit lock'),
                    icon: Symbols.lock_rounded,
                    selected: route.locked,
                    onTap: () =>
                        onChanged(route.copyWith(locked: !route.locked)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: onPickNode,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Icon(
                        Symbols.dns_rounded,
                        size: 15,
                        color: scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          node == null
                              ? MiliLocale.t('نودی انتخاب نشده', 'No node chosen')
                              : '$node${delay == null ? '' : ' · $delay'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      Icon(
                        Symbols.expand_more_rounded,
                        size: 17,
                        color: scheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ModeChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _ModeChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: selected
          ? scheme.primary.withValues(alpha: 0.16)
          : scheme.surfaceContainerHigh.withValues(alpha: 0.6),
      borderRadius: BorderRadius.circular(11),
      child: InkWell(
        borderRadius: BorderRadius.circular(11),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 14,
                color: selected ? scheme.primary : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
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
