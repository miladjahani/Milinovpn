import 'package:flutter/material.dart';

import '../state/app_state.dart';
import 'mili_i18n.dart';

/// Mihomo's own settings, written into the generated config at every connect.
/// The model follows standard multi-rule: a routing mode, a log level, IPv6 and LAN access,
/// plus the health-check cadence that decides when a node is called dead.
class MihomoSettingsPage extends StatefulWidget {
  const MihomoSettingsPage({super.key});

  @override
  State<MihomoSettingsPage> createState() => _MihomoSettingsPageState();
}

class _MihomoSettingsPageState extends State<MihomoSettingsPage> {
  final _testUrl = TextEditingController();
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    _testUrl.text = AppScope.read(context).device.mihomoTestUrl;
  }

  @override
  void dispose() {
    _testUrl.dispose();
    super.dispose();
  }

  String _t(String fa, String en) => MiliLocale.t(fa, en);

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final d = state.device;
    void set(String path, Object? value) => state.write(path, value);

    return Scaffold(
      appBar: AppBar(title: Text(_t('تنظیمات Mihomo', 'Mihomo settings'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _Section(
            title: _t('حالت مسیریابی', 'Routing mode'),
            children: [
              DropdownButtonFormField<String>(
                initialValue: d.mihomoMode,
                decoration: InputDecoration(
                  labelText: _t('حالت', 'Mode'),
                  helperText: _t(
                    'قانون: طبق مسیرها. سراسری: همه از یک نود. مستقیم: بدون پروکسی.',
                    'Rule: follow the routes. Global: one node for all. Direct: no proxy.',
                  ),
                ),
                items: [
                  DropdownMenuItem(value: 'rule', child: Text(_t('قانون', 'Rule'))),
                  DropdownMenuItem(
                    value: 'global',
                    child: Text(_t('سراسری', 'Global')),
                  ),
                  DropdownMenuItem(
                    value: 'direct',
                    child: Text(_t('مستقیم', 'Direct')),
                  ),
                ],
                onChanged: (v) => set('mihomo.mode', v),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: d.mihomoLogLevel,
                decoration: InputDecoration(labelText: _t('سطح لاگ', 'Log level')),
                items: [
                  for (final level in const [
                    'silent',
                    'error',
                    'warning',
                    'info',
                    'debug',
                  ])
                    DropdownMenuItem(value: level, child: Text(level)),
                ],
                onChanged: (v) => set('mihomo.logLevel', v),
              ),
            ],
          ),
          _Section(
            title: _t('شبکه و LAN', 'Network and LAN'),
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(_t('IPv6', 'IPv6')),
                value: d.mihomoIpv6,
                onChanged: (v) => set('mihomo.ipv6', v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(_t('تأخیر یکسان', 'Unified delay')),
                subtitle: Text(
                  _t('همهٔ تست‌ها یک روش اندازه‌گیری دارند.', 'One measuring method for every test.'),
                ),
                value: d.mihomoUnifiedDelay,
                onChanged: (v) => set('mihomo.unifiedDelay', v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(_t('اتصال هم‌زمان TCP', 'TCP concurrent')),
                value: d.mihomoTcpConcurrent,
                onChanged: (v) => set('mihomo.tcpConcurrent', v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(_t('اجازهٔ اتصال از LAN', 'Allow LAN connections')),
                subtitle: Text(
                  _t('دستگاه‌های شبکه از این گوشی به‌عنوان پروکسی استفاده می‌کنند.', 'Devices on the network use this phone as a proxy.'),
                ),
                value: d.mihomoAllowLan,
                onChanged: (v) => set('mihomo.allowLan', v),
              ),
              DropdownButtonFormField<int>(
                initialValue: d.mihomoMixedPort,
                decoration: InputDecoration(labelText: _t('پورت محلی', 'Local port')),
                items: [
                  for (final port in const [7890, 7891, 7892, 7893])
                    DropdownMenuItem(value: port, child: Text('$port')),
                ],
                onChanged: (v) => set('mihomo.mixedPort', v),
              ),
            ],
          ),
          _Section(
            title: _t('تست سلامت نودها', 'Node health checks'),
            children: [
              TextField(
                controller: _testUrl,
                keyboardType: TextInputType.url,
                decoration: InputDecoration(
                  labelText: _t('آدرس تست', 'Test URL'),
                  helperText: _t('برای پینگ و انتخاب سریع‌ترین نود.', 'Used for pings and fastest-node choice.'),
                ),
                onSubmitted: (v) {
                  if (v.trim().startsWith('http')) set('mihomo.testUrl', v.trim());
                },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                initialValue: d.mihomoHealthInterval,
                decoration: InputDecoration(
                  labelText: _t('هر چند ثانیه تست شود', 'Check every (seconds)'),
                ),
                items: [
                  for (final seconds in const [60, 300, 600, 1800])
                    DropdownMenuItem(value: seconds, child: Text('$seconds')),
                ],
                onChanged: (v) => set('mihomo.healthInterval', v),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                initialValue: d.mihomoHealthTimeout,
                decoration: InputDecoration(
                  labelText: _t('مهلت هر تست (میلی‌ثانیه)', 'Timeout (ms)'),
                ),
                items: [
                  for (final ms in const [2000, 5000, 10000])
                    DropdownMenuItem(value: ms, child: Text('$ms')),
                ],
                onChanged: (v) => set('mihomo.healthTimeout', v),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                initialValue: d.mihomoProviderInterval,
                decoration: InputDecoration(
                  labelText: _t('به‌روزرسانی اشتراک', 'Subscription refresh'),
                  helperText: _t('هر چند ثانیه اشتراک دوباره دانلود شود.', 'How often the subscription is downloaded again.'),
                ),
                items: const [
                  DropdownMenuItem(value: 3600, child: Text('1 h')),
                  DropdownMenuItem(value: 21600, child: Text('6 h')),
                  DropdownMenuItem(value: 86400, child: Text('24 h')),
                ],
                onChanged: (v) => set('mihomo.providerInterval', v),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _t(
                'تغییرها در اتصال بعدی اعمال می‌شوند.',
                'Changes apply on the next connection.',
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final List<Widget> children;

  const _Section({required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      ),
    );
  }
}
