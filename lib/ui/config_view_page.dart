import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../state/app_state.dart';
import 'expressive.dart';
import 'mili_i18n.dart';

/// Multi-engine config exporter: view and copy the generated configuration for
/// Xray (JSON), Mihomo (YAML), or Concord (YAML).
class ConfigViewPage extends StatefulWidget {
  final String? initialEngine;

  const ConfigViewPage({super.key, this.initialEngine});

  @override
  State<ConfigViewPage> createState() => _ConfigViewPageState();
}

class _ConfigViewPageState extends State<ConfigViewPage> {
  String? _selectedEngine;
  Future<String>? _config;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_selectedEngine == null) {
      final state = AppScope.of(context);
      _selectedEngine = widget.initialEngine ?? state.engine;
      _load(_selectedEngine!);
    }
  }

  void _load(String engine) {
    final state = AppScope.read(context);
    setState(() {
      _selectedEngine = engine;
      if (engine == 'mihomo') {
        final own = state.mihomoConnection();
        _config = Future<String>.value(
          state.buildMihomoConfig(connection: own),
        );
      } else if (engine == 'concord') {
        final own = state.concordConnection();
        _config = Future<String>.value(
          state.buildConcordConfig(connection: own),
        );
      } else {
        _config = state.buildConfig().then(
          (build) => const JsonEncoder.withIndent('  ').convert(build.config),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final engine = _selectedEngine ?? 'xray';
    final formatLabel = engine == 'xray' ? 'JSON' : 'YAML';
    return Scaffold(
      appBar: ExpressiveSubpageHeader(
        title: MiliLocale.t('خروجی کانفیگ هسته‌ها', 'Engine configs'),
        subtitle: MiliLocale.t(
          'مشاهده و کپی خروجی $formatLabel برای Xray، Mihomo و Concord',
          'Preview & copy $formatLabel output for Xray, Mihomo and Concord',
        ),
        actions: [
          IconButton(
            tooltip: MiliLocale.t('کپی', 'Copy'),
            icon: const Icon(Symbols.content_copy_rounded),
            onPressed: () async {
              final text = await _config;
              if (text == null || !context.mounted) return;
              await Clipboard.setData(ClipboardData(text: text));
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    MiliLocale.t(
                      'کانفیگ $engine کپی شد',
                      '$engine config copied',
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'xray', label: Text('Xray JSON')),
                  ButtonSegment(value: 'mihomo', label: Text('Mihomo YAML')),
                  ButtonSegment(value: 'concord', label: Text('Concord YAML')),
                ],
                selected: {engine},
                onSelectionChanged: (set) {
                  if (set.isNotEmpty) _load(set.first);
                },
              ),
            ),
          ),
          Expanded(
            child: FutureBuilder<String>(
              future: _config,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text('${snapshot.error}'),
                    ),
                  );
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                return SingleChildScrollView(
                  padding: const EdgeInsets.all(14),
                  child: SelectableText(
                    snapshot.data!,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
