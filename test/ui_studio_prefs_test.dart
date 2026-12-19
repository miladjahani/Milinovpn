import 'package:flutter_test/flutter_test.dart';
import 'package:miliconfig/models/ui_studio_prefs.dart';
import 'package:miliconfig/ui/m3e_shapes.dart';

void main() {
  test('UiStudioPrefs defaults and JSON round-trip', () {
    const prefs = UiStudioPrefs(
      style: MiliUiStyle.expressive,
      iconShape: M3eIconShape.clover,
      pureBlack: true,
      cornerRadius: 26,
      uiScale: 1.05,
      multiColumnNodes: true,
      nodeColumns: 3,
      showSpeedUnderConnect: true,
      showTimerUnderConnect: false,
      pingColoredWave: true,
      dockBlur: true,
      dockBlurStrength: 0.75,
      dockLabels: false,
      haptics: false,
    );

    final decoded = UiStudioPrefs.decode(prefs.encode());
    expect(decoded.style, MiliUiStyle.expressive);
    expect(decoded.iconShape, M3eIconShape.clover);
    expect(decoded.pureBlack, isTrue);
    expect(decoded.cornerRadius, 26);
    expect(decoded.uiScale, 1.05);
    expect(decoded.multiColumnNodes, isTrue);
    expect(decoded.nodeColumns, 3);
    expect(decoded.effectiveNodeColumns, 3);
    expect(decoded.showSpeedUnderConnect, isTrue);
    expect(decoded.showTimerUnderConnect, isFalse);
    expect(decoded.pingColoredWave, isTrue);
    expect(decoded.dockBlur, isTrue);
    expect(decoded.dockBlurStrength, 0.75);
    expect(decoded.dockLabels, isFalse);
    expect(decoded.haptics, isFalse);
  });

  test('UiStudioPrefs migrates legacy v3.3.0 style names gracefully', () {
    expect(
      UiStudioPrefs.decode('{"style":"miligrid"}').style,
      MiliUiStyle.expressive,
    );
    expect(
      UiStudioPrefs.decode('{"style":"obsidian"}').style,
      MiliUiStyle.air,
    );
    expect(
      UiStudioPrefs.decode('{"style":"classic"}').style,
      MiliUiStyle.studio,
    );
  });

  test('UiStudioPrefs clamps numeric ranges and handles invalid JSON', () {
    final clamped = UiStudioPrefs.decode(
      '{"cornerRadius":99,"uiScale":2.5,"nodeColumns":9,"dockBlurStrength":-2}',
    );
    expect(clamped.cornerRadius, 30.0);
    expect(clamped.uiScale, 1.15);
    expect(clamped.nodeColumns, 3);
    expect(clamped.dockBlurStrength, 0.1);

    final singleCol = clamped.copyWith(multiColumnNodes: false);
    expect(singleCol.effectiveNodeColumns, 1);

    final fallback = UiStudioPrefs.decode('not-json');
    expect(fallback.style, MiliUiStyle.studio);
    expect(fallback.iconShape, M3eIconShape.squircle);
  });
}
