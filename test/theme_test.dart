import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:dsh_control_flutter/main.dart';
import 'package:dsh_control_flutter/models/dsh_config.dart';
import 'package:dsh_control_flutter/models/ui_settings.dart';
import 'package:dsh_control_flutter/services/config_transfer.dart';
import 'package:dsh_control_flutter/services/dsh_controller.dart';
import 'package:dsh_control_flutter/ui/dialogs.dart';
import 'package:dsh_control_flutter/ui/log_panel.dart';
import 'package:dsh_control_flutter/ui/main_form.dart';
import 'package:dsh_control_flutter/ui/main_form_model.dart';
import 'package:dsh_control_flutter/ui/theme.dart';
import 'package:dsh_control_flutter/ui/widgets.dart';

/// The form never opens a dialog in these tests.
class _NoDialogs implements DialogHost {
  @override
  Future<ConfigExportOptions?> showExportOptions({
    required String profile,
    required String dshHome,
    required List<ConfigMigrationItem> items,
  }) async {
    return null;
  }

  @override
  Future<ConfigImportOptions?> showImportOptions({
    required ConfigImportPlan plan,
    required String targetHome,
  }) async {
    return null;
  }

  @override
  Future<bool?> showDeployOptions({
    required String profile,
    required String runtimeRoot,
  }) async {
    return null;
  }
}

MainFormModel _newModel(String uiSettingsPath) {
  final DshConfig config = DshConfig(workingDirectory: r'C:\work');
  return MainFormModel(
    config: config,
    configPath: r'C:\config\dsh-control.json',
    defaultConfigPath: r'C:\config\dsh-control.json',
    controller: DshController(config),
    dialogHost: _NoDialogs(),
    autoStartDsh: false,
    uiSettingsPath: uiSettingsPath,
  );
}

/// The ambient [ThemeData] the form is rendered with.
ThemeData _ambientTheme(WidgetTester tester) =>
    Theme.of(tester.element(find.byType(Scaffold)));

/// The [ThemeMode] the app asked MaterialApp for.
ThemeMode? _appThemeMode(WidgetTester tester) =>
    tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode;

/// Compares the palette the form is rendered with field by field, because a
/// theme change is animated and the extension instance is rebuilt on the way.
void _expectPalette(WidgetTester tester, DshPalette expected) {
  final DshPalette actual = DshTheme.paletteOf(
    tester.element(find.byType(Scaffold)),
  );
  expect(actual.page, expected.page);
  expect(actual.sidebar, expected.sidebar);
  expect(actual.card, expected.card);
  expect(actual.cardBorder, expected.cardBorder);
  expect(actual.pill, expected.pill);
  expect(actual.text, expected.text);
  expect(actual.strongText, expected.strongText);
  expect(actual.muted, expected.muted);
  expect(actual.logBackground, expected.logBackground);
  expect(actual.statusRunningText, expected.statusRunningText);
  expect(actual.dialogBackground, expected.dialogBackground);
}

void main() {
  late Directory temp;
  late String settingsPath;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('dsh-theme-test-');
    settingsPath = p.join(temp.path, 'settings', 'ui-settings.json');
  });

  tearDown(() {
    if (temp.existsSync()) {
      temp.deleteSync(recursive: true);
    }
  });

  testWidgets('the default theme is dark and the 外观 control switches it', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final MainFormModel model = _newModel(settingsPath);
    addTearDown(model.dispose);

    // Nothing stored yet: the model starts in dark.
    expect(model.themeMode, AppThemeMode.dark);

    await tester.pumpWidget(
      DshControlApp(model: model, navigatorKey: GlobalKey<NavigatorState>()),
    );
    await tester.pumpAndSettle();

    expect(_appThemeMode(tester), ThemeMode.dark);
    expect(_ambientTheme(tester).brightness, Brightness.dark);
    _expectPalette(tester, DshPalette.dark);

    // 设置 → 外观 → 浅色
    await tester.tap(find.widgetWithText(DshSidebarItem, '设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('浅色'));
    await tester.pumpAndSettle();

    expect(model.themeMode, AppThemeMode.light);
    expect(_appThemeMode(tester), ThemeMode.light);
    expect(_ambientTheme(tester).brightness, Brightness.light);
    _expectPalette(tester, DshPalette.light);
    // The choice is persisted under the PascalCase key.
    expect(UiSettings.load(settingsPath), AppThemeMode.light);

    // 跟随系统
    await tester.tap(find.text('跟随系统'));
    await tester.pumpAndSettle();

    expect(model.themeMode, AppThemeMode.system);
    expect(_appThemeMode(tester), ThemeMode.system);

    // 深色
    await tester.tap(find.text('深色'));
    await tester.pumpAndSettle();

    expect(model.themeMode, AppThemeMode.dark);
    expect(_appThemeMode(tester), ThemeMode.dark);
    expect(_ambientTheme(tester).brightness, Brightness.dark);
    _expectPalette(tester, DshPalette.dark);
  });

  testWidgets('setThemeMode persists and a fresh model starts in that mode', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final MainFormModel model = _newModel(settingsPath);
    addTearDown(model.dispose);

    await tester.pumpWidget(
      DshControlApp(model: model, navigatorKey: GlobalKey<NavigatorState>()),
    );
    await tester.pumpAndSettle();

    await model.setThemeMode(AppThemeMode.light);
    await tester.pumpAndSettle();

    expect(_ambientTheme(tester).brightness, Brightness.light);
    expect(UiSettings.load(settingsPath), AppThemeMode.light);

    // A fresh model reading the same file is light on its very first frame.
    final MainFormModel restored = _newModel(settingsPath);
    addTearDown(restored.dispose);
    expect(restored.themeMode, AppThemeMode.light);

    await tester.pumpWidget(
      DshControlApp(model: restored, navigatorKey: GlobalKey<NavigatorState>()),
    );
    // No pumpAndSettle here on purpose: the first frame must already be light.
    expect(_ambientTheme(tester).brightness, Brightness.light);
    _expectPalette(tester, DshPalette.light);
  });

  testWidgets('an open dialog and the log panel follow a theme change', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final MainFormModel model = _newModel(settingsPath);
    addTearDown(model.dispose);

    await tester.pumpWidget(
      DshControlApp(model: model, navigatorKey: GlobalKey<NavigatorState>()),
    );
    await tester.pumpAndSettle();
    // The log panel lives on the 运行日志 page now.
    await tester.tap(find.widgetWithText(DshSidebarItem, '运行日志'));
    await tester.pumpAndSettle();

    final BuildContext formContext = tester.element(find.byType(MainForm));
    unawaited(
      showDialog<void>(
        context: formContext,
        builder: (BuildContext context) => const DeployOptionsDialog(
          profile: 'default',
          runtimeRoot: r'C:\runtime',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('一键部署 DSH'), findsOneWidget);

    // Dark: dialog and log panel use the dark palette.
    expect(
      DshTheme.paletteOf(tester.element(find.byType(DeployOptionsDialog))),
      DshPalette.dark,
    );
    expect(
      DshTheme.paletteOf(tester.element(find.byType(LogPanel))).logBackground,
      DshPalette.dark.logBackground,
    );

    // The theme changes while the dialog stays open: no restart needed.
    await model.setThemeMode(AppThemeMode.light);
    await tester.pumpAndSettle();

    expect(find.text('一键部署 DSH'), findsOneWidget);
    expect(
      DshTheme.paletteOf(tester.element(find.byType(DeployOptionsDialog))).page,
      DshPalette.light.page,
    );
    expect(
      DshTheme.paletteOf(tester.element(find.byType(DeployOptionsDialog)))
          .dialogBackground,
      DshPalette.light.dialogBackground,
    );
    expect(
      DshTheme.paletteOf(tester.element(find.byType(LogPanel))).logBackground,
      DshPalette.light.logBackground,
    );
  });

  testWidgets('DshGhostButton fades border when disabled in both palettes', (
    WidgetTester tester,
  ) async {
    for (final (Brightness brightness, DshPalette palette)
        in <(Brightness, DshPalette)>[
          (Brightness.dark, DshPalette.dark),
          (Brightness.light, DshPalette.light),
        ]) {
      for (final (String label, bool accent, bool danger, Color baseBorder)
          in <(String, bool, bool, Color)>[
            ('普通', false, false, palette.neutralBorder),
            ('打开页面', true, false, palette.blueBorder),
            ('退出', false, true, palette.dangerBorder),
          ]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: DshTheme.themeData(brightness),
            home: Scaffold(
              body: DshGhostButton(
                text: label,
                accent: accent,
                danger: danger,
                enabled: false,
                onTap: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final AnimatedContainer box = tester.widget<AnimatedContainer>(
          find.descendant(
            of: find.byType(DshGhostButton),
            matching: find.byType(AnimatedContainer),
          ),
        );
        final BoxDecoration decoration = box.decoration! as BoxDecoration;
        final Border border = decoration.border! as Border;
        expect(
          border.top.color,
          Color.lerp(baseBorder, palette.card, 0.6),
          reason: '$label border in ${brightness.name}',
        );
      }
    }
  });
}
