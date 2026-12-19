import 'package:flutter_test/flutter_test.dart';
import 'package:mili_vpn/models/ui_studio_prefs.dart';

void main() {
  test('UiStudioPrefs defaults and JSON roundtrip preserve all fields', () {
    const original = UiStudioPrefs(
      style: MiliUiStyle.obsidian,
      accent: ObsidianAccent.ice,
      ground: ObsidianGround.ink,
      cornerRadius: 18,
      glow: false,
      glowStrength: 0.85,
      flagGlow: false,
      hero: ObsidianHero.globe,
      stars: false,
      arrivalFlash: false,
      board: ObsidianBoard.clean,
      connectStyle: ObsidianConnectStyle.ring,
      motionSpeed: 1.5,
      springPress: false,
      tilt3d: false,
      rollingNumbers: false,
      dockBlur: false,
      dockBlurStrength: 0.25,
      dockLabels: false,
      dockAutoHide: true,
      statusPill: false,
      blocks: [
        ObsidianBlock.speed,
        ObsidianBlock.board,
        ObsidianBlock.plan,
        ObsidianBlock.quick,
      ],
      hiddenBlocks: {ObsidianBlock.plan},
      rowFlag: false,
      rowSignal: false,
      rowPing: false,
      rowProtocol: false,
      density: ObsidianDensity.compact,
      tabularNumbers: false,
      haptics: false,
      gridCorners: MiliGridCorners.round,
      gridConnectStyle: MiliGridConnectStyle.rail,
      gridWave: false,
      gridIndexes: false,
      gridPlayfulTouch: false,
    );

    final encoded = original.encode();
    final decoded = UiStudioPrefs.decode(encoded);

    expect(decoded.style, MiliUiStyle.obsidian);
    expect(decoded.accent, ObsidianAccent.ice);
    expect(decoded.ground, ObsidianGround.ink);
    expect(decoded.cornerRadius, 18);
    expect(decoded.glow, isFalse);
    expect(decoded.glowStrength, 0.85);
    expect(decoded.hero, ObsidianHero.globe);
    expect(decoded.board, ObsidianBoard.clean);
    expect(decoded.connectStyle, ObsidianConnectStyle.ring);
    expect(decoded.motionSpeed, 1.5);
    expect(decoded.dockAutoHide, isTrue);
    expect(decoded.orderedBlocks.first, ObsidianBlock.speed);
    expect(decoded.visibleBlocks, isNot(contains(ObsidianBlock.plan)));
    expect(decoded.density, ObsidianDensity.compact);
    expect(decoded.gridCorners, MiliGridCorners.round);
    expect(decoded.gridConnectStyle, MiliGridConnectStyle.rail);
  });

  test('UiStudioPrefs.decode handles invalid or null JSON safely', () {
    expect(UiStudioPrefs.decode(null).style, MiliUiStyle.classic);
    expect(UiStudioPrefs.decode('not json').style, MiliUiStyle.classic);
    expect(UiStudioPrefs.decode('{}').visibleBlocks.length, 4);
  });
}
