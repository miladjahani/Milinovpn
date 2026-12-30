import 'package:flutter/material.dart';

import '../models/settings.dart';
import 'mili_i18n.dart';
import 'prefs.dart';
import 'theme.dart';

/// Dialog to add a custom DNS server with name, server address, and optional bootstrap IPs.
class AddDnsServerDialog extends StatefulWidget {
  const AddDnsServerDialog({super.key});

  @override
  State<AddDnsServerDialog> createState() => _AddDnsServerDialogState();
}

class _AddDnsServerDialogState extends State<AddDnsServerDialog> {
  final _nameController = TextEditingController();
  final _serverController = TextEditingController();
  final _bootstrapController = TextEditingController();
  String? _nameError;
  String? _serverError;
  String? _bootstrapError;

  @override
  void dispose() {
    _nameController.dispose();
    _serverController.dispose();
    _bootstrapController.dispose();
    super.dispose();
  }

  bool _validate() {
    final nameError = _nameController.text.trim().isEmpty
        ? MiliLocale.t('نام الزامی است', 'Name is required')
        : null;
    final server = _serverController.text.trim();
    final serverError = server.isEmpty
        ? MiliLocale.t('آدرس سرور الزامی است', 'Server address is required')
        : validateCustomDnsAddress(server);
    String? bootstrapError;

    if (_bootstrapController.text.trim().isNotEmpty) {
      final bootstraps = _bootstrapController.text
          .split('\n')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();

      for (final bootstrap in bootstraps) {
        if (!isIp(bootstrap)) {
          bootstrapError = MiliLocale.t('آدرس IP نامعتبر: $bootstrap', 'Invalid IP address: $bootstrap');
          break;
        }
      }
    }

    setState(() {
      _nameError = nameError;
      _serverError = serverError;
      _bootstrapError = bootstrapError;
    });
    return nameError == null && serverError == null && bootstrapError == null;
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(MiliLocale.t('افزودن سرور DNS سفارشی', 'Add Custom Server')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _nameController,
              decoration: InputDecoration(
                labelText: MiliLocale.t('نام', 'Name'),
                hintText: MiliLocale.t('مثلاً DNS من', 'e.g. My DNS'),
                errorText: _nameError,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(kInputRadius),
                ),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _serverController,
              decoration: InputDecoration(
                labelText: MiliLocale.t('آدرس سرور', 'Server'),
                hintText: MiliLocale.t('مثلاً 8.8.8.8 یا https://dns.google/dns-query', 'e.g., 8.8.8.8 or https://dns.google/dns-query'),
                errorText: _serverError,
                helperText: MiliLocale.t('IP (UDP)، tcp://IP، https://host/path یا quic://host', 'IP (UDP), tcp://IP, https://host/path, or quic://host'),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(kInputRadius),
                ),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _bootstrapController,
              maxLines: 3,
              decoration: InputDecoration(
                labelText: MiliLocale.t('آی‌پی‌های Bootstrap (اختیاری)', 'Bootstrap IPs (Optional)'),
                hintText: '8.8.8.8\n8.8.4.4',
                errorText: _bootstrapError,
                helperText: MiliLocale.t('در هر خط یک آی‌پی', 'One IP per line'),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(kInputRadius),
                ),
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
          onPressed: () {
            if (_validate()) {
              final bootstraps = _bootstrapController.text
                  .split('\n')
                  .map((e) => e.trim())
                  .where((e) => e.isNotEmpty)
                  .toList();
              
              final server = CustomDnsServer(
                _nameController.text.trim(),
                _serverController.text.trim(),
                bootstraps,
              );
              
              Navigator.of(context).pop(server);
            }
          },
          child: Text(MiliLocale.t('افزودن', 'Add')),
        ),
      ],
    );
  }
}
