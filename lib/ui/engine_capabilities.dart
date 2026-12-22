import '../models/settings.dart';
import '../services/xray_config.dart';
import 'mili_i18n.dart';

/// Single source of truth for what each VPN core (`xray`, `mihomo`, `concord`)
/// supports across connection modes, dashboard cards, and settings pages.
///
/// Inspired by ZedSecure & FlClash: whenever an engine is active, features
/// exclusive to another core are clearly disabled and labeled so users never
/// hit dead ends or runtime mode-mismatch errors.
class EngineCapabilities {
  const EngineCapabilities._();

  /// Whether [engine] supports [mode] on the current platform ([isAndroid]).
  static bool supportsMode(
    String engine,
    ConnectionMode mode, {
    required bool isAndroid,
  }) {
    switch (engine) {
      case 'mihomo':
        return switch (mode) {
          ConnectionMode.worker ||
          ConnectionMode.warp ||
          ConnectionMode.node => true,
          _ => false,
        };
      case 'concord':
        return switch (mode) {
          ConnectionMode.worker ||
          ConnectionMode.warp ||
          ConnectionMode.node => true,
          // Native MASQUE in Concord is supported on Desktop builds; on Android
          // Concord runs through the Mihomo-compatible bridge without native MASQUE.
          ConnectionMode.masque => !isAndroid,
          _ => false,
        };
      case 'aether':
        // Aether carries MASQUE/WARP/Gool/MiM natively and can dial over Worker/Pages upstream.
        return switch (mode) {
          ConnectionMode.masque ||
          ConnectionMode.warp ||
          ConnectionMode.worker => true,
          _ => false,
        };
      case 'xray':
      default:
        return true;
    }
  }

  /// Human-readable reason badge when [mode] is unavailable on [engine].
  static String? modeDisabledBadge(
    String engine,
    ConnectionMode mode, {
    required bool isAndroid,
  }) {
    if (supportsMode(engine, mode, isAndroid: isAndroid)) return null;
    if (engine == 'concord' && mode == ConnectionMode.masque && isAndroid) {
      return MiliLocale.t('فقط Xray / دسکتاپ', 'Xray / Desktop');
    }
    return MiliLocale.t('فقط Xray', 'Xray only');
  }

  /// Whether [engine] supports [exit] (Direct / Chain / Psiphon / Tor).
  /// All three engines (Xray, Concord, Mihomo) support Direct, Chain (incl. Proton),
  /// Psiphon, and Tor exits with exit-region selection.
  static bool supportsExit(String engine, ExitNode exit) => true;

  /// Human-readable reason badge when [exit] is unavailable on [engine].
  static String? exitDisabledBadge(String engine, ExitNode exit) {
    if (supportsExit(engine, exit)) return null;
    return MiliLocale.t('فقط Xray', 'Xray only');
  }

  /// Whether a settings destination [settingId] applies to [engine].
  static bool supportsSetting(String engine, String settingId) {
    return switch (settingId) {
      // Xray-only DPI / Tor features
      'fragments' || 'noises' || 'tor' => engine == 'xray',
      // Concord-only management & core settings
      'concord_subs' || 'concord_settings' => engine == 'concord',
      // Mihomo-only subscription manager (if shown separately)
      'mihomo_subs' => engine == 'mihomo',
      // Aether-only settings
      'aether_settings' => engine == 'aether',
      // Everything else is shared across all cores
      _ => true,
    };
  }

  /// Concise pill label shown on disabled settings tiles.
  static String? settingDisabledBadge(String engine, String settingId) {
    if (supportsSetting(engine, settingId)) return null;
    return switch (settingId) {
      'fragments' || 'noises' || 'tor' => MiliLocale.t('فقط Xray', 'Xray only'),
      'concord_subs' || 'concord_settings' => MiliLocale.t('فقط Concord', 'Concord only'),
      'mihomo_subs' => MiliLocale.t('فقط Mihomo', 'Mihomo only'),
      'aether_settings' => MiliLocale.t('فقط Aether', 'Aether only'),
      _ => MiliLocale.t('غیرفعال برای این هسته', 'Inactive'),
    };
  }

  /// Whether a dashboard bento card [cardId] applies to [engine].
  static bool supportsDashboardCard(String engine, String cardId) {
    return switch (cardId) {
      'fragments' || 'noises' || 'tor' => engine == 'xray',
      _ => true,
    };
  }

  /// Concise pill label shown on disabled dashboard bento cards.
  static String? dashboardCardDisabledBadge(String engine, String cardId) {
    if (supportsDashboardCard(engine, cardId)) return null;
    return MiliLocale.t('فقط Xray', 'Xray only');
  }

  /// Human-readable display name for an engine ID.
  static String displayName(String engine) => switch (engine) {
    'aether' => 'Aether',
    'concord' => 'Concord',
    'mihomo' => 'Mihomo',
    _ => 'Xray',
  };
}
