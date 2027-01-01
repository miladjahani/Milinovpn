import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../models/settings.dart';
import '../services/proxy_uri.dart';
import 'mili_i18n.dart';
import 'theme.dart';

/// Result returned by [NodeEditorPage].
class NodeEditorResult {
  final ChainProxy? node;
  final bool deleted;

  const NodeEditorResult({this.node, this.deleted = false});
}

/// Full ArasClient / v2rayNG-grade node editor supporting VLESS, MiLi-Swarm
/// (`mili://`), Trojan, VMess, Shadowsocks, and Hysteria2 — including
/// `dialMode`, `finalMask`, `Browser Dialer`, `allowInsecure`, `ALPN`,
/// `Cipher Suites`, `echConfigList`, `echOutbound`, peer cert verification,
/// and live SHA-256 certificate fingerprint fetching.
class NodeEditorPage extends StatefulWidget {
  final ChainProxy? existing;
  final String initialProtocol;

  const NodeEditorPage({
    super.key,
    this.existing,
    this.initialProtocol = 'vless',
  });

  @override
  State<NodeEditorPage> createState() => _NodeEditorPageState();
}

class _NodeEditorPageState extends State<NodeEditorPage> {
  static const _protocols = [
    'vless',
    'mili',
    'trojan',
    'vmess',
    'shadowsocks',
    'hysteria2',
  ];

  static const _networks = [
    'ws',
    'xhttp',
    'tcp',
    'grpc',
    'httpupgrade',
    'splithttp',
    'kcp',
  ];

  static const _flows = [
    '',
    'xtls-rprx-vision',
    'xtls-rprx-vision-udp443',
  ];

  static const _tlsOptions = [
    'tls',
    'reality',
    'none',
  ];

  static const _fingerprints = [
    'chrome',
    'firefox',
    'safari',
    'ios',
    'android',
    'edge',
    'random',
    'randomized',
    '',
  ];

  static const _alpnOptions = [
    'http/1.1',
    'h2',
    'h2,http/1.1',
    'h3',
    'none',
    '',
  ];

  static const _dialModePresets = [
    '',
    'mili.auto.cf',
    'Decoy222.auto.chatgpt.com',
    'dual',
    'off',
  ];

  static const _swarmModes = ['fast', 'auto', 'mux', 'xhttp', 'h2'];

  late String _protocol;
  late String _network;
  late String _flow;
  late String _security;
  late String _fingerprint;
  late String _alpn;
  late String _swarmMode;

  bool _allowInsecure = false;
  bool _browserDialer = false;
  bool _swarmFrag = true;
  bool _swarmMorph = true;
  bool _fetchingCert = false;

  // Extra query parameters preserved across round-trips (e.g. pbk, sid, spx).
  final Map<String, String> _extraParams = {};

  final _remarksCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _portCtrl = TextEditingController(text: '443');
  final _idCtrl = TextEditingController();
  final _encryptionCtrl = TextEditingController(text: 'none');
  final _hostCtrl = TextEditingController();
  final _pathCtrl = TextEditingController();
  final _finalMaskCtrl = TextEditingController();
  final _dialModeCtrl = TextEditingController();
  final _sniCtrl = TextEditingController();
  final _cipherSuitesCtrl = TextEditingController();
  final _echConfigCtrl = TextEditingController();
  final _echOutboundCtrl = TextEditingController();
  final _peerCertNameCtrl = TextEditingController();
  final _certSha256Ctrl = TextEditingController();

  // MiLi-Swarm specific controllers
  final _swarmEdgeCtrl = TextEditingController();
  final _swarmRelayCtrl = TextEditingController();
  final _swarmXpadCtrl = TextEditingController(text: '100-1000');
  final _swarmFminCtrl = TextEditingController(text: '20');
  final _swarmFmaxCtrl = TextEditingController(text: '60');
  final _swarmFdelayCtrl = TextEditingController(text: '10');
  final _swarmRaceCtrl = TextEditingController(text: '900');

  @override
  void initState() {
    super.initState();
    _protocol = widget.initialProtocol;
    _network = 'ws';
    _flow = '';
    _security = 'tls';
    _fingerprint = 'chrome';
    _alpn = 'http/1.1';
    _swarmMode = 'fast';
    if (widget.existing != null) {
      _loadFromExisting(widget.existing!);
    }
  }

  void _loadFromExisting(ChainProxy node) {
    _remarksCtrl.text = node.name;
    try {
      final parsed = ProxyUri.parse(node.link);
      _protocol = _protocols.contains(parsed.protocol) ? parsed.protocol : 'vless';
      _addressCtrl.text = parsed.server;
      _portCtrl.text = '${parsed.port > 0 ? parsed.port : 443}';
      if (parsed.remark.trim().isNotEmpty) {
        _remarksCtrl.text = parsed.remark.trim();
      }
      final p = Map<String, String>.of(parsed.params);
      _idCtrl.text = p['uuid'] ?? p['password'] ?? p['auth'] ?? '';
      _encryptionCtrl.text = p['encryption'] ?? p['method'] ?? 'none';
      _flow = _flows.contains(p['flow'] ?? '') ? (p['flow'] ?? '') : '';
      final net = (p['type'] ?? 'ws').toLowerCase();
      _network = _networks.contains(net) ? net : 'ws';
      _hostCtrl.text = p['host'] ?? '';
      _pathCtrl.text = p['path'] ?? p['serviceName'] ?? '';
      _finalMaskCtrl.text = p['finalMask'] ?? p['finalmask'] ?? '';
      _dialModeCtrl.text = p['dialMode'] ?? p['dialmode'] ?? p['dm'] ?? '';
      final bd = (p['browserDialer'] ?? p['browserdialer'] ?? '').toLowerCase();
      _browserDialer = bd == '1' || bd == 'true' || bd == 'on';
      final sec = (p['security'] ?? 'tls').toLowerCase();
      _security = _tlsOptions.contains(sec) ? sec : (sec.isEmpty ? 'none' : 'tls');
      _sniCtrl.text = p['sni'] ?? '';
      final fp = p['fp'] ?? 'chrome';
      _fingerprint = _fingerprints.contains(fp) ? fp : 'chrome';
      final ins = (p['allowInsecure'] ?? p['insecure'] ?? '').toLowerCase();
      _allowInsecure = ins == '1' || ins == 'true';
      final alpn = p['alpn'] ?? '';
      _alpn = _alpnOptions.contains(alpn) ? alpn : '';
      _cipherSuitesCtrl.text = p['cipherSuites'] ?? p['ciphers'] ?? '';
      _echConfigCtrl.text = p['echConfigList'] ?? p['ech'] ?? '';
      _echOutboundCtrl.text = p['echOutbound'] ?? '';
      _peerCertNameCtrl.text = p['vcn'] ?? p['peerCertName'] ?? '';
      _certSha256Ctrl.text = p['pcs'] ?? p['pinSHA256'] ?? '';

      if (_protocol == 'mili') {
        final m = (p['mode'] ?? 'fast').toLowerCase();
        _swarmMode = _swarmModes.contains(m) ? m : 'fast';
        _alpn = (p['alpn'] ?? '').toLowerCase() == 'none' ? 'none' : 'http/1.1';
        final frag = (p['frag'] ?? '1').toLowerCase();
        _swarmFrag = frag != '0' && frag != 'false' && frag != 'off';
        final morph = (p['morph'] ?? '1').toLowerCase();
        _swarmMorph = morph == '1' || morph == 'true' || morph == 'on';
        _swarmEdgeCtrl.text = p['edge'] ?? '';
        _swarmRelayCtrl.text = p['relay'] ?? p['proxy'] ?? p['fb'] ?? '';
        _swarmXpadCtrl.text = p['xpad'] ?? '100-1000';
        if (_pathCtrl.text.trim().isEmpty) {
          _pathCtrl.text = '/xhttp/sync';
        }
        _swarmFminCtrl.text = p['fmin'] ?? '20';
        _swarmFmaxCtrl.text = p['fmax'] ?? '60';
        _swarmFdelayCtrl.text = p['fdelay'] ?? '10';
        _swarmRaceCtrl.text = p['race'] ?? '900';
      }

      const handledKeys = {
        'uuid', 'password', 'auth', 'method', 'encryption', 'flow', 'type',
        'host', 'path', 'serviceName', 'finalMask', 'finalmask', 'dialMode',
        'dialmode', 'dm', 'browserDialer', 'browserdialer', 'security', 'sni',
        'fp', 'allowInsecure', 'insecure', 'alpn', 'cipherSuites', 'ciphers',
        'echConfigList', 'ech', 'echOutbound', 'vcn', 'peerCertName', 'pcs',
        'pinSHA256', 'mode', 'frag', 'morph', 'edge', 'relay', 'proxy', 'fb',
        'fmin', 'fmax', 'fdelay', 'race', 'xpad',
      };
      for (final entry in p.entries) {
        if (!handledKeys.contains(entry.key) && entry.value.isNotEmpty) {
          _extraParams[entry.key] = entry.value;
        }
      }
    } catch (_) {
      // Keep defaults for unparseable link
    }
  }

  @override
  void dispose() {
    _remarksCtrl.dispose();
    _addressCtrl.dispose();
    _portCtrl.dispose();
    _idCtrl.dispose();
    _encryptionCtrl.dispose();
    _hostCtrl.dispose();
    _pathCtrl.dispose();
    _finalMaskCtrl.dispose();
    _dialModeCtrl.dispose();
    _sniCtrl.dispose();
    _cipherSuitesCtrl.dispose();
    _echConfigCtrl.dispose();
    _echOutboundCtrl.dispose();
    _peerCertNameCtrl.dispose();
    _certSha256Ctrl.dispose();
    _swarmEdgeCtrl.dispose();
    _swarmRelayCtrl.dispose();
    _swarmFminCtrl.dispose();
    _swarmFmaxCtrl.dispose();
    _swarmFdelayCtrl.dispose();
    _swarmXpadCtrl.dispose();
    _swarmRaceCtrl.dispose();
    super.dispose();
  }

  String _formatHost(String host) {
    final clean = host.trim();
    if (clean.contains(':') && !clean.startsWith('[')) {
      return '[$clean]';
    }
    return clean;
  }

  String? _buildLink() {
    final address = _addressCtrl.text.trim();
    final port = int.tryParse(_portCtrl.text.trim()) ?? 443;
    final id = _idCtrl.text.trim();
    final remark = _remarksCtrl.text.trim().isEmpty
        ? '${_protocol.toUpperCase()}-$address'
        : _remarksCtrl.text.trim();

    if (address.isEmpty || port < 1 || port > 65535) return null;

    final hostPart = _formatHost(address);
    final encodedRemark = Uri.encodeComponent(remark);

    if (_protocol == 'mili') {
      if (id.isEmpty) return null;
      final isNonTls = _security == 'none' || const {80, 2052, 2082, 2086, 2095, 8080, 8880}.contains(port);
      final qp = <String, String>{
        ..._extraParams,
        'mode': isNonTls ? 'fast' : _swarmMode,
        if (_pathCtrl.text.trim().isNotEmpty) 'path': _pathCtrl.text.trim(),
        if (isNonTls) 'security': 'none',
        if (!isNonTls && _alpn == 'none') 'alpn': 'none',
        if (!isNonTls && _swarmXpadCtrl.text.trim().isNotEmpty)
          'xpad': _swarmXpadCtrl.text.trim(),
        'frag': (!isNonTls && _swarmFrag) ? '1' : '0',
        if (!isNonTls && _swarmFrag && _swarmFminCtrl.text.trim().isNotEmpty)
          'fmin': _swarmFminCtrl.text.trim(),
        if (!isNonTls && _swarmFrag && _swarmFmaxCtrl.text.trim().isNotEmpty)
          'fmax': _swarmFmaxCtrl.text.trim(),
        if (!isNonTls && _swarmFrag && _swarmFdelayCtrl.text.trim().isNotEmpty)
          'fdelay': _swarmFdelayCtrl.text.trim(),
        'morph': _swarmMorph ? '1' : '0',
        if (_swarmRaceCtrl.text.trim().isNotEmpty &&
            _swarmRaceCtrl.text.trim() != '900')
          'race': _swarmRaceCtrl.text.trim(),
        if (!isNonTls && _sniCtrl.text.trim().isNotEmpty)
          'sni': _sniCtrl.text.trim(),
        if (_swarmEdgeCtrl.text.trim().isNotEmpty)
          'edge': _swarmEdgeCtrl.text.trim(),
        if (_swarmRelayCtrl.text.trim().isNotEmpty)
          'relay': _swarmRelayCtrl.text.trim(),
        if (_dialModeCtrl.text.trim().isNotEmpty)
          'dialMode': _dialModeCtrl.text.trim(),
      };
      final q = Uri(queryParameters: qp).query;
      return 'mili://${Uri.encodeComponent(id)}@$hostPart:$port?$q#$encodedRemark';
    }

    if (_protocol == 'vmess') {
      if (id.isEmpty) return null;
      final payload = <String, dynamic>{
        ..._extraParams,
        'v': '2',
        'ps': remark,
        'add': address,
        'port': '$port',
        'id': id,
        'aid': _extraParams['aid'] ?? '0',
        'scy': _encryptionCtrl.text.trim().isEmpty
            ? 'auto'
            : _encryptionCtrl.text.trim(),
        'net': _network,
        'type': _extraParams['headerType'] ?? 'none',
        'host': _hostCtrl.text.trim(),
        'path': _pathCtrl.text.trim(),
        'tls': _security == 'none' ? '' : _security,
        'sni': _sniCtrl.text.trim(),
        'alpn': _alpn,
        'fp': _fingerprint,
        if (_allowInsecure) 'allowInsecure': '1',
        if (_finalMaskCtrl.text.trim().isNotEmpty)
          'finalMask': _finalMaskCtrl.text.trim(),
        if (_dialModeCtrl.text.trim().isNotEmpty)
          'dialMode': _dialModeCtrl.text.trim(),
        if (_browserDialer) 'browserDialer': '1',
        if (_cipherSuitesCtrl.text.trim().isNotEmpty)
          'cipherSuites': _cipherSuitesCtrl.text.trim(),
        if (_echConfigCtrl.text.trim().isNotEmpty)
          'echConfigList': _echConfigCtrl.text.trim(),
        if (_echOutboundCtrl.text.trim().isNotEmpty)
          'echOutbound': _echOutboundCtrl.text.trim(),
        if (_peerCertNameCtrl.text.trim().isNotEmpty)
          'vcn': _peerCertNameCtrl.text.trim(),
        if (_certSha256Ctrl.text.trim().isNotEmpty)
          'pcs': _certSha256Ctrl.text.trim(),
      };
      final encoded = base64Encode(utf8.encode(jsonEncode(payload)));
      return 'vmess://$encoded';
    }

    if (_protocol == 'shadowsocks') {
      if (id.isEmpty) return null;
      final method = _encryptionCtrl.text.trim().isEmpty
          ? 'aes-256-gcm'
          : _encryptionCtrl.text.trim();
      final userInfo = base64UrlEncode(utf8.encode('$method:$id')).replaceAll('=', '');
      final qp = <String, String>{..._extraParams};
      if (_network == 'ws' &&
          !qp.containsKey('plugin') &&
          (_hostCtrl.text.trim().isNotEmpty || _pathCtrl.text.trim().isNotEmpty)) {
        final parts = <String>['v2ray-plugin', 'mode=websocket'];
        if (_security == 'tls') parts.add('tls');
        if (_hostCtrl.text.trim().isNotEmpty) {
          parts.add('host=${_hostCtrl.text.trim()}');
        }
        if (_pathCtrl.text.trim().isNotEmpty) {
          parts.add('path=${_pathCtrl.text.trim()}');
        }
        qp['plugin'] = parts.join(';');
      }
      if (_sniCtrl.text.trim().isNotEmpty) qp['sni'] = _sniCtrl.text.trim();
      if (_allowInsecure) qp['allowInsecure'] = '1';
      if (_finalMaskCtrl.text.trim().isNotEmpty) {
        qp['finalMask'] = _finalMaskCtrl.text.trim();
      }
      if (_dialModeCtrl.text.trim().isNotEmpty) {
        qp['dialMode'] = _dialModeCtrl.text.trim();
      }
      if (_browserDialer) qp['browserDialer'] = '1';
      if (_echConfigCtrl.text.trim().isNotEmpty) {
        qp['echConfigList'] = _echConfigCtrl.text.trim();
      }
      if (_echOutboundCtrl.text.trim().isNotEmpty) {
        qp['echOutbound'] = _echOutboundCtrl.text.trim();
      }
      if (_peerCertNameCtrl.text.trim().isNotEmpty) {
        qp['vcn'] = _peerCertNameCtrl.text.trim();
      }
      if (_certSha256Ctrl.text.trim().isNotEmpty) {
        qp['pcs'] = _certSha256Ctrl.text.trim();
      }
      final qStr = qp.isEmpty ? '' : '?${Uri(queryParameters: qp).query}';
      return 'ss://$userInfo@$hostPart:$port$qStr#$encodedRemark';
    }

    // VLESS / Trojan / Hysteria2
    if (id.isEmpty) return null;
    final qp = <String, String>{..._extraParams};
    if (_protocol == 'vless') {
      qp['encryption'] = _encryptionCtrl.text.trim().isEmpty
          ? 'none'
          : _encryptionCtrl.text.trim();
      if (_flow.isNotEmpty) qp['flow'] = _flow;
    }
    if (_protocol != 'hysteria2') {
      qp['type'] = _network;
      if (_hostCtrl.text.trim().isNotEmpty) qp['host'] = _hostCtrl.text.trim();
      if (_pathCtrl.text.trim().isNotEmpty) {
        if (_network == 'grpc') {
          qp['serviceName'] = _pathCtrl.text.trim();
        } else {
          qp['path'] = _pathCtrl.text.trim();
        }
      }
      if (_finalMaskCtrl.text.trim().isNotEmpty) {
        qp['finalMask'] = _finalMaskCtrl.text.trim();
      }
      if (_dialModeCtrl.text.trim().isNotEmpty) {
        qp['dialMode'] = _dialModeCtrl.text.trim();
      }
      if (_browserDialer) qp['browserDialer'] = '1';
    }

    qp['security'] = _security;
    if (_sniCtrl.text.trim().isNotEmpty) qp['sni'] = _sniCtrl.text.trim();
    if (_fingerprint.isNotEmpty) qp['fp'] = _fingerprint;
    if (_allowInsecure) qp['allowInsecure'] = '1';
    if (_alpn.isNotEmpty) qp['alpn'] = _alpn;
    if (_cipherSuitesCtrl.text.trim().isNotEmpty) {
      qp['cipherSuites'] = _cipherSuitesCtrl.text.trim();
    }
    if (_echConfigCtrl.text.trim().isNotEmpty) {
      qp['echConfigList'] = _echConfigCtrl.text.trim();
    }
    if (_echOutboundCtrl.text.trim().isNotEmpty) {
      qp['echOutbound'] = _echOutboundCtrl.text.trim();
    }
    if (_peerCertNameCtrl.text.trim().isNotEmpty) {
      qp['vcn'] = _peerCertNameCtrl.text.trim();
    }
    if (_certSha256Ctrl.text.trim().isNotEmpty) {
      qp['pcs'] = _certSha256Ctrl.text.trim();
    }

    final scheme = _protocol == 'hysteria2' ? 'hysteria2' : _protocol;
    final query = Uri(queryParameters: qp).query;
    return '$scheme://${Uri.encodeComponent(id)}@$hostPart:$port?$query#$encodedRemark';
  }

  Future<void> _fetchCertificateSha256() async {
    final host = _addressCtrl.text.trim();
    final port = int.tryParse(_portCtrl.text.trim()) ?? 443;
    if (host.isEmpty) {
      _toast(MiliLocale.t('ابتدا نشانی سرور را وارد کنید.', 'Enter server address first.'));
      return;
    }
    setState(() => _fetchingCert = true);
    SecureSocket? sock;
    try {
      sock = await SecureSocket.connect(
        host,
        port,
        timeout: const Duration(seconds: 6),
        onBadCertificate: (_) => true,
      );
      final cert = sock.peerCertificate;
      if (cert != null && cert.der.isNotEmpty) {
        final digest = _sha256Hex(cert.der).toUpperCase();
        if (mounted) {
          setState(() => _certSha256Ctrl.text = digest);
          _toast(MiliLocale.t('اثر انگشت گواهی (SHA-256) دریافت شد.', 'Certificate SHA-256 fetched.'));
        }
      } else {
        _toast(MiliLocale.t('گواهی TLS از سرور دریافت نشد.', 'No TLS certificate returned.'));
      }
    } catch (e) {
      _toast(MiliLocale.t('خطا در دریافت گواهی: $e', 'Failed to fetch cert: $e'));
    } finally {
      try {
        await sock?.close();
      } catch (_) {}
      if (mounted) setState(() => _fetchingCert = false);
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(msg),
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  void _save() {
    final link = _buildLink();
    if (link == null) {
      _toast(
        MiliLocale.t(
          'لطفاً نشانی، پورت معتبر و شناسه/رمز را کامل وارد کنید.',
          'Please enter a valid address, port, and UUID/password.',
        ),
      );
      return;
    }
    final name = _remarksCtrl.text.trim().isEmpty
        ? '${_protocol.toUpperCase()} · ${_addressCtrl.text.trim()}'
        : _remarksCtrl.text.trim();
    final id = widget.existing?.id ?? 'single_${DateTime.now().microsecondsSinceEpoch}';
    Navigator.of(context).pop(
      NodeEditorResult(node: ChainProxy(id: id, name: name, link: link)),
    );
  }

  Widget _field({
    required TextEditingController controller,
    required String label,
    String? hint,
    TextInputType? keyboardType,
    int maxLines = 1,
    Widget? suffixIcon,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: controller,
        keyboardType: keyboardType,
        maxLines: maxLines,
        style: const TextStyle(fontSize: 13.5),
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          suffixIcon: suffixIcon,
        ),
      ),
    );
  }

  Widget _dropdown<T>({
    required String label,
    required T value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DropdownButtonFormField<T>(
        initialValue: value,
        items: items,
        onChanged: onChanged,
        decoration: InputDecoration(
          labelText: label,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        ),
      ),
    );
  }

  Widget _switchTile({
    required String title,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    final design = MiliDesignTheme.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: design.cardBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: design.cardBorder),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
          Switch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isSwarm = _protocol == 'mili';

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _protocol == 'mili' ? 'MiLi-Swarm' : _protocol.toUpperCase(),
          style: const TextStyle(fontWeight: FontWeight.w900),
        ),
        actions: [
          if (widget.existing != null)
            IconButton(
              tooltip: MiliLocale.t('حذف نود', 'Delete node'),
              icon: Icon(Symbols.delete_outline_rounded, color: scheme.error),
              onPressed: () async {
                HapticFeedback.mediumImpact();
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: Text(MiliLocale.t('حذف نود؟', 'Delete node?')),
                    content: Text(
                      MiliLocale.t(
                        'این نود به‌صورت دائمی حذف شود؟',
                        'Permanently delete this node?',
                      ),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.of(ctx).pop(false),
                        child: Text(MiliLocale.t('انصراف', 'Cancel')),
                      ),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: Theme.of(ctx).colorScheme.error,
                          foregroundColor: Theme.of(ctx).colorScheme.onError,
                        ),
                        onPressed: () => Navigator.of(ctx).pop(true),
                        child: Text(MiliLocale.t('حذف', 'Delete')),
                      ),
                    ],
                  ),
                );
                if (ok == true && context.mounted) {
                  Navigator.of(context).pop(const NodeEditorResult(deleted: true));
                }
              },
            ),
          IconButton(
            tooltip: MiliLocale.t('ذخیره', 'Save'),
            icon: Icon(Symbols.check_rounded, color: scheme.primary),
            onPressed: () {
              HapticFeedback.selectionClick();
              _save();
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 36),
        children: [
          if (widget.existing == null)
            _dropdown<String>(
              label: MiliLocale.t('پروتکل', 'Protocol'),
              value: _protocol,
              items: [
                for (final proto in _protocols)
                  DropdownMenuItem(
                    value: proto,
                    child: Text(
                      proto == 'mili'
                          ? 'MiLi-Swarm (mili://)'
                          : proto.toUpperCase(),
                    ),
                  ),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _protocol = v);
              },
            ),

          _field(
            controller: _remarksCtrl,
            label: MiliLocale.t('ملاحظات (نام نود)', 'Remarks'),
            hint: 'MiliConfig-VLESS-1',
          ),
          _field(
            controller: _addressCtrl,
            label: MiliLocale.t('نشانی (Address)', 'Address'),
            hint: isSwarm ? 'example.workers.dev' : '104.18.0.6',
          ),
          _field(
            controller: _portCtrl,
            label: MiliLocale.t('پورت (Port)', 'Port'),
            keyboardType: TextInputType.number,
          ),
          _field(
            controller: _idCtrl,
            label: _protocol == 'trojan' || _protocol == 'shadowsocks'
                ? MiliLocale.t('رمز عبور (Password)', 'Password')
                : MiliLocale.t('شناسه (UUID)', 'UUID'),
          ),

          if (isSwarm) ...[
            _dropdown<String>(
              label: MiliLocale.t('حالت انتقال (Mode)', 'Transport mode'),
              value: _swarmMode,
              items: [
                for (final m in _swarmModes)
                  DropdownMenuItem(value: m, child: Text(m)),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _swarmMode = v);
              },
            ),
            _dropdown<String>(
              label: MiliLocale.t('امنیت (Security)', 'Security'),
              value: _security == 'none' ? 'none' : 'tls',
              items: const [
                DropdownMenuItem(value: 'tls', child: Text('tls')),
                DropdownMenuItem(value: 'none', child: Text('none (Zero-SNI)')),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _security = v);
              },
            ),
            if (_security != 'none')
              _dropdown<String>(
                label: MiliLocale.t('پروتکل ALPN (سوارم)', 'Swarm ALPN'),
                value: _alpn == 'none' ? 'none' : 'http/1.1',
                items: const [
                  DropdownMenuItem(value: 'http/1.1', child: Text('http/1.1 (Default)')),
                  DropdownMenuItem(value: 'none', child: Text('none (Omit ALPN)')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _alpn = v);
                },
              ),
            _field(
              controller: _pathCtrl,
              label: MiliLocale.t('مسیر XHTTP (Path)', 'XHTTP Path'),
              hint: '/xhttp/sync',
            ),
            if (_security != 'none')
              _field(
                controller: _swarmXpadCtrl,
                label: 'X-Padding (xpad)',
                hint: '100-1000',
              ),
            if (_security != 'none')
              _field(
                controller: _sniCtrl,
                label: 'SNI',
                hint: 'example.workers.dev',
              ),
            _field(
              controller: _swarmEdgeCtrl,
              label: MiliLocale.t('آی‌پی‌های تمیز (Edge IPs)', 'Clean Edge IPs (comma-separated)'),
              hint: '104.18.0.6,104.24.4.6',
            ),
            _field(
              controller: _swarmRelayCtrl,
              label: MiliLocale.t('رله‌های ProxyIP (اختیاری)', 'Relay ProxyIPs (optional)'),
              hint: 'proxyip.example.com:443',
            ),
            _field(
              controller: _dialModeCtrl,
              label: 'dialMode',
              hint: 'mili.auto.cf / Decoy222.auto.chatgpt.com',
              suffixIcon: PopupMenuButton<String>(
                tooltip: MiliLocale.t('پریست‌های dialMode', 'dialMode presets'),
                icon: const Icon(Symbols.arrow_drop_down_rounded),
                onSelected: (v) => setState(() => _dialModeCtrl.text = v),
                itemBuilder: (_) => [
                  for (final preset in _dialModePresets)
                    PopupMenuItem(
                      value: preset,
                      child: Text(preset.isEmpty ? MiliLocale.t('خالی (پیش‌فرض)', 'Empty (default)') : preset),
                    ),
                ],
              ),
            ),
            _switchTile(
              title: MiliLocale.t('فرگمنت TLS (Fragment)', 'TLS Fragmentation'),
              value: _swarmFrag,
              onChanged: (v) => setState(() => _swarmFrag = v),
            ),
            if (_swarmFrag)
              Row(
                children: [
                  Expanded(
                    child: _field(
                      controller: _swarmFminCtrl,
                      label: 'fmin',
                      keyboardType: TextInputType.number,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _field(
                      controller: _swarmFmaxCtrl,
                      label: 'fmax',
                      keyboardType: TextInputType.number,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _field(
                      controller: _swarmFdelayCtrl,
                      label: 'fdelay (ms)',
                      keyboardType: TextInputType.number,
                    ),
                  ),
                ],
              ),
            _switchTile(
              title: MiliLocale.t('تغییر شکل ترافیک (Head Morphing)', 'Head-of-Flow Morphing'),
              value: _swarmMorph,
              onChanged: (v) => setState(() => _swarmMorph = v),
            ),
            _field(
              controller: _swarmRaceCtrl,
              label: MiliLocale.t('مسابقه رله (Race ms)', 'Speculative Race (ms)'),
              keyboardType: TextInputType.number,
            ),
          ] else ...[
            if (_protocol == 'vless' || _protocol == 'vmess' || _protocol == 'shadowsocks')
              _field(
                controller: _encryptionCtrl,
                label: MiliLocale.t('رمزنگاری (Encryption)', 'Encryption'),
                hint: _protocol == 'shadowsocks' ? 'aes-256-gcm' : 'none',
              ),
            if (_protocol == 'vless')
              _dropdown<String>(
                label: MiliLocale.t('حالت جریان (flow)', 'Flow'),
                value: _flow,
                items: [
                  for (final f in _flows)
                    DropdownMenuItem(
                      value: f,
                      child: Text(f.isEmpty ? MiliLocale.t('بدون flow', 'None') : f),
                    ),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _flow = v);
                },
              ),
            if (_protocol != 'hysteria2' && _protocol != 'shadowsocks') ...[
              _dropdown<String>(
                label: MiliLocale.t('شبکه (Network)', 'Network'),
                value: _network,
                items: [
                  for (final n in _networks)
                    DropdownMenuItem(value: n, child: Text(n)),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _network = v);
                },
              ),
              _field(
                controller: _hostCtrl,
                label: MiliLocale.t('هاست ${_network.toUpperCase()}', '${_network.toUpperCase()} Host'),
              ),
              _field(
                controller: _pathCtrl,
                label: _network == 'grpc'
                    ? 'ServiceName'
                    : MiliLocale.t('مسیر ${_network.toUpperCase()}', '${_network.toUpperCase()} Path'),
                hint: '/?ed=2560',
              ),
              _field(
                controller: _finalMaskCtrl,
                label: MiliLocale.t('JSON خام finalMask، قالب: { FinalMaskObject }', 'Raw finalMask JSON'),
                maxLines: 2,
              ),
            ],
            _field(
              controller: _dialModeCtrl,
              label: 'dialMode',
              hint: 'mili.auto.cf / Decoy222.auto.chatgpt.com',
              suffixIcon: PopupMenuButton<String>(
                tooltip: MiliLocale.t('پریست‌های dialMode', 'dialMode presets'),
                icon: const Icon(Symbols.arrow_drop_down_rounded),
                onSelected: (v) => setState(() => _dialModeCtrl.text = v),
                itemBuilder: (_) => [
                  for (final preset in _dialModePresets)
                    PopupMenuItem(
                      value: preset,
                      child: Text(preset.isEmpty ? MiliLocale.t('خالی (پیش‌فرض)', 'Empty (default)') : preset),
                    ),
                ],
              ),
            ),
            if (_protocol != 'hysteria2' && _protocol != 'shadowsocks')
              _switchTile(
                title: MiliLocale.t('فعال‌سازی Browser Dialer', 'Enable Browser Dialer'),
                value: _browserDialer,
                onChanged: (v) => setState(() => _browserDialer = v),
              ),
            _dropdown<String>(
              label: 'TLS',
              value: _security,
              items: [
                for (final t in _tlsOptions)
                  DropdownMenuItem(value: t, child: Text(t)),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _security = v);
              },
            ),
            _field(
              controller: _sniCtrl,
              label: 'SNI',
            ),
            _dropdown<String>(
              label: MiliLocale.t('اثرانگشت (Fingerprint)', 'Fingerprint'),
              value: _fingerprint,
              items: [
                for (final f in _fingerprints)
                  DropdownMenuItem(
                    value: f,
                    child: Text(f.isEmpty ? MiliLocale.t('پیش‌فرض', 'Default') : f),
                  ),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _fingerprint = v);
              },
            ),
            _switchTile(
              title: MiliLocale.t(
                'نادیده گرفتن تأیید گواهی (allowInsecure)',
                'Allow insecure certificate (allowInsecure)',
              ),
              value: _allowInsecure,
              onChanged: (v) => setState(() => _allowInsecure = v),
            ),
            _dropdown<String>(
              label: 'ALPN',
              value: _alpn,
              items: [
                for (final a in _alpnOptions)
                  DropdownMenuItem(
                    value: a,
                    child: Text(a.isEmpty ? MiliLocale.t('پیش‌فرض', 'Default') : a),
                  ),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _alpn = v);
              },
            ),
            _field(
              controller: _cipherSuitesCtrl,
              label: MiliLocale.t('مجموعه رمزنگاری (Cipher Suites)', 'Cipher Suites'),
            ),
            _field(
              controller: _echConfigCtrl,
              label: 'echConfigList',
            ),
            _field(
              controller: _echOutboundCtrl,
              label: MiliLocale.t('JSON خام echOutbound، قالب: { OutboundObject }', 'Raw echOutbound JSON'),
              maxLines: 2,
            ),
            _field(
              controller: _peerCertNameCtrl,
              label: MiliLocale.t('تأیید گواهی همتا بر اساس نام', 'Verify peer cert by name'),
            ),
            _field(
              controller: _certSha256Ctrl,
              label: MiliLocale.t('اثر انگشت گواهی (SHA-256)', 'Certificate SHA-256'),
            ),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: FilledButton.tonalIcon(
                onPressed: _fetchingCert ? null : _fetchCertificateSha256,
                icon: _fetchingCert
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Symbols.verified_user_rounded, size: 18),
                label: Text(
                  MiliLocale.t('دریافت اثر انگشت گواهی', 'Fetch certificate fingerprint'),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Pure-Dart FIPS 180-4 SHA-256 hex digest (zero external package dependency).
String _sha256Hex(List<int> data) {
  const k = <int>[
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
  ];
  int rotr(int x, int n) => ((x & 0xffffffff) >>> n) | ((x << (32 - n)) & 0xffffffff);
  final bitLen = data.length * 8;
  final msg = List<int>.from(data)..add(0x80);
  while ((msg.length % 64) != 56) {
    msg.add(0);
  }
  for (var shift = 56; shift >= 0; shift -= 8) {
    msg.add((bitLen >>> shift) & 0xff);
  }
  var h0 = 0x6a09e667, h1 = 0xbb67ae85, h2 = 0x3c6ef372, h3 = 0xa54ff53a;
  var h4 = 0x510e527f, h5 = 0x9b05688c, h6 = 0x1f83d9ab, h7 = 0x5be0cd19;
  final w = List<int>.filled(64, 0);
  for (var i = 0; i < msg.length; i += 64) {
    for (var j = 0; j < 16; j++) {
      w[j] = ((msg[i + j * 4] << 24) |
              (msg[i + j * 4 + 1] << 16) |
              (msg[i + j * 4 + 2] << 8) |
              msg[i + j * 4 + 3]) &
          0xffffffff;
    }
    for (var j = 16; j < 64; j++) {
      final s0 = rotr(w[j - 15], 7) ^ rotr(w[j - 15], 18) ^ (w[j - 15] >>> 3);
      final s1 = rotr(w[j - 2], 17) ^ rotr(w[j - 2], 19) ^ (w[j - 2] >>> 10);
      w[j] = (w[j - 16] + s0 + w[j - 7] + s1) & 0xffffffff;
    }
    var a = h0, b = h1, c = h2, d = h3, e = h4, f = h5, g = h6, h = h7;
    for (var j = 0; j < 64; j++) {
      final s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
      final ch = (e & f) ^ ((~e & 0xffffffff) & g);
      final t1 = (h + s1 + ch + k[j] + w[j]) & 0xffffffff;
      final s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
      final maj = (a & b) ^ (a & c) ^ (b & c);
      final t2 = (s0 + maj) & 0xffffffff;
      h = g;
      g = f;
      f = e;
      e = (d + t1) & 0xffffffff;
      d = c;
      c = b;
      b = a;
      a = (t1 + t2) & 0xffffffff;
    }
    h0 = (h0 + a) & 0xffffffff;
    h1 = (h1 + b) & 0xffffffff;
    h2 = (h2 + c) & 0xffffffff;
    h3 = (h3 + d) & 0xffffffff;
    h4 = (h4 + e) & 0xffffffff;
    h5 = (h5 + f) & 0xffffffff;
    h6 = (h6 + g) & 0xffffffff;
    h7 = (h7 + h) & 0xffffffff;
  }
  final buf = StringBuffer();
  for (final v in [h0, h1, h2, h3, h4, h5, h6, h7]) {
    buf.write(v.toRadixString(16).padLeft(8, '0'));
  }
  return buf.toString();
}
