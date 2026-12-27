import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'desktop/portable_storage.dart';
import 'desktop/window_setup.dart';
import 'state/app_state.dart';
import 'ui/circular_theme_reveal.dart';
import 'ui/mili_home_shell.dart';
import 'ui/mili_i18n.dart';
import 'ui/setup_wizard.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  PortableMode.installIfPortable();
  // Start-up never blocks on a PowerShell probe or a UAC prompt. Whole-system mode
  // asks for elevation when the user connects (see desktop/elevation.dart).
  await MiliLocale.init();
  final state = AppState();
  await state.init();
  // Desktop builds get a normal window: remembered size and position, minimum size, and a
  // tunnel that never outlives the window.
  await initDesktopWindow(beforeClose: state.shutdownDesktop);
  runApp(MiliApp(state: state));
}

class MiliApp extends StatelessWidget {
  final AppState state;
  const MiliApp({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: state,
      child: ListenableBuilder(
        listenable: Listenable.merge([
          state.themeColor,
          state.themeMode,
          state.fontFamily,
          state.fontScale,
          state.motionEnabled,
          state.pageTransition,
          state.meshBackground,
          state.uiStudio,
          MiliLocale.code,
        ]),
        builder: (context, _) {
          final studio = state.uiStudio.value;
          return MaterialApp(
            title: 'MiliConfig',
            debugShowCheckedModeBanner: false,
            locale: Locale(MiliLocale.code.value),
            supportedLocales: [
              for (final language in MiliLocale.languages) Locale(language.code),
            ],
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            builder: (context, child) {
              final media = MediaQuery.of(context);
              // Keep the phone's accessibility scale, then apply fontScale * uiScale.
              final systemScale = media.textScaler.scale(14) / 14;
              final combinedScale =
                  (systemScale * state.fontScale.value * studio.uiScale)
                      .clamp(0.75, 1.5);
              return MediaQuery(
                data: media.copyWith(
                  textScaler: TextScaler.linear(combinedScale),
                  disableAnimations:
                      media.disableAnimations || !state.motionEnabled.value,
                ),
                child: Directionality(
                  textDirection: MiliLocale.direction,
                  child: CircularThemeReveal(
                    child: SafeArea(
                      top: false,
                      child: child ?? const SizedBox.shrink(),
                    ),
                  ),
                ),
              );
            },
            theme: buildTheme(
              Brightness.light,
              state.themeColor.value,
              fontFamily: state.fontFamily.value,
              pageTransition: state.pageTransition.value,
              motionEnabled: state.motionEnabled.value,
              studio: studio,
            ),
            darkTheme: buildTheme(
              Brightness.dark,
              state.themeColor.value,
              fontFamily: state.fontFamily.value,
              pageTransition: state.pageTransition.value,
              motionEnabled: state.motionEnabled.value,
              studio: studio,
            ),
            themeMode: state.themeMode.value,
            home: const _Root(),
          );
        },
      ),
    );
  }
}

/// Opens SetupWizard on first launch (with Skip option), then the MiliHomeShell.
class _Root extends StatelessWidget {
  const _Root();

  @override
  Widget build(BuildContext context) {
    final needsSetup = AppScope.of(context).needsSetup;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 260),
      child: needsSetup
          ? const SetupWizard(key: ValueKey('setup'))
          : const MiliHomeShell(key: ValueKey('home')),
    );
  }
}
