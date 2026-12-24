import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:dsh_control_flutter/models/dsh_config.dart';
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

/// A temporary UI-settings file, so no test ever touches `%LOCALAPPDATA%`.
String _tempSettingsPath(Directory temp) =>
    p.join(temp.path, 'ui-settings.json');

Directory _newTempDir(String prefix) {
  final Directory temp = Directory.systemTemp.createTempSync(prefix);
  return temp;
}

MainFormModel _newModel({String? uiSettingsPath}) {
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

void _useSurface(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// The sidebar labels, top to bottom.
List<String> _sidebarLabels(WidgetTester tester) => tester
    .widgetList<DshSidebarItem>(find.byType(DshSidebarItem))
    .map((DshSidebarItem item) => item.label)
    .toList();

void main() {
  testWidgets(
    'dashboard pins controls to the top and removes bottom action cards',
    (WidgetTester tester) async {
    // MainForm's initial client size; the default test surface is smaller.
    _useSurface(tester, const Size(1080, 720));

    final Directory temp = _newTempDir('dsh-form-test-');
    addTearDown(() {
      if (temp.existsSync()) {
        temp.deleteSync(recursive: true);
      }
    });
    final MainFormModel model =
        _newModel(uiSettingsPath: _tempSettingsPath(temp));
    addTearDown(model.dispose);

    await tester.pumpWidget(
      MaterialApp(theme: DshTheme.themeData(), home: MainForm(model: model)),
    );

    // Sidebar, header card and status badges.
    expect(find.text('DSH 控制器'), findsNWidgets(2));
    expect(find.text('v1.0.0'), findsOneWidget);
    expect(find.text('已停止'), findsNWidgets(3));

    // The sidebar has four items in the required order.
    expect(_sidebarLabels(tester), <String>['控制台', 'DSH管理', '运行日志', '设置']);

    // Header card.
    expect(find.text('服务地址：'), findsOneWidget);
    expect(find.text(model.config.dshUrl), findsOneWidget);
    expect(find.text('工作目录：C:\\work'), findsOneWidget);
    expect(find.text('进程 PID：未运行'), findsOneWidget);
    expect(find.text(r'C:\work'), findsOneWidget);

    // Stat tiles.
    expect(find.text('运行状态'), findsOneWidget);
    expect(find.text('服务端口'), findsOneWidget);
    expect(find.text('3080'), findsOneWidget);
    expect(find.text('HTTP'), findsOneWidget);
    expect(find.text('日志行数'), findsOneWidget);
    expect(find.text('今日日志'), findsOneWidget);
    expect(find.text('开机自启'), findsOneWidget);
    expect(find.text('未开启'), findsOneWidget);
    expect(find.text('同时自启本程序'), findsOneWidget);

    // Bottom action cards were removed from the dashboard.
    expect(find.text('工作目录'), findsNothing);
    expect(find.text('服务'), findsNothing);
    expect(find.text('在资源管理器中打开'), findsNothing);
    expect(find.text('隐藏到托盘'), findsNothing);
    expect(find.text('退出并关闭 DSH'), findsNothing);

    // Service controls stay unified on the top-right of the header card.
    final Finder startButton = find.widgetWithText(DshPrimaryButton, '开启 DSH');
    final Finder restartButton = find.widgetWithText(DshGhostButton, '重启 DSH');
    final Finder openPageButton = find.widgetWithText(DshGhostButton, '打开页面');
    expect(startButton, findsOneWidget);
    expect(find.text('关闭 DSH'), findsNothing);
    expect(restartButton, findsOneWidget);
    expect(openPageButton, findsOneWidget);

    // Dashboard does not scroll and keeps the controls aligned in the top-right.
    expect(find.byType(SingleChildScrollView), findsNothing);
    final Offset startTopLeft = tester.getTopLeft(startButton);
    final Offset startCenter = tester.getCenter(startButton);
    final Offset restartCenter = tester.getCenter(restartButton);
    final Offset openPageCenter = tester.getCenter(openPageButton);
    final double addressLeft = tester.getTopLeft(find.text('服务地址：')).dx;
    expect(startTopLeft.dy, lessThan(100));
    expect(restartCenter.dy, closeTo(startCenter.dy, 2.0));
    expect(openPageCenter.dy, closeTo(startCenter.dy, 2.0));
    expect(startCenter.dx, greaterThan(addressLeft));
    expect(restartCenter.dx, greaterThan(startCenter.dx));
    expect(openPageCenter.dx, greaterThan(restartCenter.dx));

    // Moved controls are gone from the dashboard.
    expect(find.text('开机时自动启动 DSH（同时自启本程序）'), findsNothing);
    expect(find.text('导出配置…'), findsNothing);
    expect(find.text('导入配置…'), findsNothing);
    expect(find.text('一键部署 DSH…'), findsNothing);
    expect(find.text('安装插件市场…'), findsNothing);
    expect(find.text('更改工作目录…'), findsNothing);

    // Logs are not shown on the dashboard: only the sidebar entry remains.
    expect(find.text('运行日志'), findsOneWidget);
    expect(find.text('清空日志'), findsNothing);
    expect(find.byType(LogPanel), findsNothing);
  });

  testWidgets('the sidebar switches between the four pages', (
    WidgetTester tester,
  ) async {
    _useSurface(tester, const Size(1080, 720));

    final Directory temp = _newTempDir('dsh-form-test-');
    addTearDown(() {
      if (temp.existsSync()) {
        temp.deleteSync(recursive: true);
      }
    });
    final MainFormModel model =
        _newModel(uiSettingsPath: _tempSettingsPath(temp));
    addTearDown(model.dispose);

    await tester.pumpWidget(
      MaterialApp(theme: DshTheme.themeData(), home: MainForm(model: model)),
    );

    // 控制台 is the default page.
    expect(find.text('服务地址：'), findsOneWidget);
    expect(find.text('DeepSeek Harness 本地服务管理'), findsNothing);

    // DSH管理
    await tester.tap(find.widgetWithText(DshSidebarItem, 'DSH管理'));
    await tester.pumpAndSettle();

    expect(find.text('服务地址：'), findsNothing);
    expect(find.text('DSH管理'), findsNWidgets(2)); // sidebar + page title
    expect(find.text('更改工作目录…'), findsOneWidget);
    expect(find.text('在资源管理器中打开'), findsOneWidget);
    expect(find.text('当前工作目录：C:\\work'), findsOneWidget);
    expect(find.text('一键部署 DSH…'), findsOneWidget);
    expect(find.text('安装插件市场…'), findsOneWidget);

    // 运行日志
    await tester.tap(find.widgetWithText(DshSidebarItem, '运行日志'));
    await tester.pumpAndSettle();

    expect(find.text('一键部署 DSH…'), findsNothing);
    expect(find.text('更改工作目录…'), findsNothing);
    expect(find.text('运行日志'), findsNWidgets(2));
    expect(find.text('清空日志'), findsOneWidget);
    expect(find.byType(LogPanel), findsOneWidget);

    // 设置
    await tester.tap(find.widgetWithText(DshSidebarItem, '设置'));
    await tester.pumpAndSettle();

    expect(find.text('关于'), findsOneWidget);
    expect(find.text('DeepSeek Harness 本地服务管理'), findsOneWidget);
    expect(find.text('配置文件'), findsOneWidget);
    expect(find.text(r'C:\config\dsh-control.json'), findsOneWidget);
    expect(find.text('隐藏到托盘'), findsOneWidget);
    expect(find.text('退出并关闭 DSH'), findsOneWidget);

    // 外观 (first card) with its three options and the hint.
    expect(find.text('外观'), findsOneWidget);
    expect(find.text('深色'), findsOneWidget);
    expect(find.text('浅色'), findsOneWidget);
    expect(find.text('跟随系统'), findsOneWidget);
    expect(
      find.text('跟随系统时会随 Windows 的浅色 / 深色设置自动切换'),
      findsOneWidget,
    );

    // The autostart check box and the moved 配置迁移 buttons.
    expect(find.text('开机时自动启动 DSH（同时自启本程序）'), findsOneWidget);
    expect(find.text('配置迁移'), findsOneWidget);
    expect(find.text('导出配置…'), findsOneWidget);
    expect(find.text('导入配置…'), findsOneWidget);

    // Back to 控制台: nothing was lost.
    await tester.tap(find.widgetWithText(DshSidebarItem, '控制台'));
    await tester.pumpAndSettle();

    expect(find.text('服务地址：'), findsOneWidget);
    expect(find.text('运行日志'), findsOneWidget);
    expect(find.text('更改工作目录…'), findsNothing);
  });

  testWidgets('switching pages cross-fades and slides the incoming page', (
    WidgetTester tester,
  ) async {
    _useSurface(tester, const Size(1080, 720));

    final Directory temp = _newTempDir('dsh-form-test-');
    addTearDown(() {
      if (temp.existsSync()) {
        temp.deleteSync(recursive: true);
      }
    });
    final MainFormModel model =
        _newModel(uiSettingsPath: _tempSettingsPath(temp));
    addTearDown(model.dispose);

    await tester.pumpWidget(
      MaterialApp(theme: DshTheme.themeData(), home: MainForm(model: model)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(DshSidebarItem, '设置'));
    await tester.pump();
    // Half way through the 260 ms transition.
    await tester.pump(const Duration(milliseconds: 130));

    // Both pages are on screen while the old one fades out.
    expect(find.text('服务地址：'), findsOneWidget);
    expect(find.text('外观'), findsOneWidget);

    // The incoming page is half transparent and still sliding into place.
    final Iterable<Opacity> fades = tester.widgetList<Opacity>(
      find.ancestor(of: find.text('外观'), matching: find.byType(Opacity)),
    );
    expect(
      fades.where((Opacity fade) => fade.opacity > 0.0 && fade.opacity < 1.0),
      isNotEmpty,
      reason: 'the pages are not fully opaque mid-transition',
    );

    final Iterable<FractionalTranslation> slides = tester
        .widgetList<FractionalTranslation>(
          find.ancestor(
            of: find.text('外观'),
            matching: find.byType(FractionalTranslation),
          ),
        );
    expect(
      slides.where(
        (FractionalTranslation slide) => slide.translation.dx != 0.0,
      ),
      isNotEmpty,
      reason: 'the incoming page is not offset mid-transition',
    );

    await tester.pumpAndSettle();
    expect(find.text('服务地址：'), findsNothing);
    expect(find.text('外观'), findsOneWidget);
  });

  testWidgets('the sidebar selection pill slides between entries', (
    WidgetTester tester,
  ) async {
    _useSurface(tester, const Size(1080, 720));

    final Directory temp = _newTempDir('dsh-form-test-');
    addTearDown(() {
      if (temp.existsSync()) {
        temp.deleteSync(recursive: true);
      }
    });
    final MainFormModel model =
        _newModel(uiSettingsPath: _tempSettingsPath(temp));
    addTearDown(model.dispose);

    await tester.pumpWidget(
      MaterialApp(theme: DshTheme.themeData(), home: MainForm(model: model)),
    );
    await tester.pumpAndSettle();

    final Finder pill = find.descendant(
      of: find.byType(AnimatedPositioned),
      matching: find.byType(DecoratedBox),
    );
    expect(pill, findsOneWidget);
    final double start = tester.getTopLeft(pill).dy;

    // 设置 is the fourth entry, three rows below 控制台.
    const double travel = DshTheme.sidebarItemExtent * 3;
    await tester.tap(find.widgetWithText(DshSidebarItem, '设置'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 130));

    final double middle = tester.getTopLeft(pill).dy;
    expect(
      middle,
      allOf(greaterThan(start + 1), lessThan(start + travel - 1)),
      reason: 'the pill jumps instead of sliding',
    );

    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(pill).dy,
      moreOrLessEquals(start + travel, epsilon: 0.5),
    );
  });

  testWidgets('the layout fits the minimum window size', (
    WidgetTester tester,
  ) async {
    _useSurface(tester, const Size(960, 660));

    final Directory temp = _newTempDir('dsh-form-test-');
    addTearDown(() {
      if (temp.existsSync()) {
        temp.deleteSync(recursive: true);
      }
    });
    final MainFormModel model =
        _newModel(uiSettingsPath: _tempSettingsPath(temp));
    addTearDown(model.dispose);

    await tester.pumpWidget(
      MaterialApp(theme: DshTheme.themeData(), home: MainForm(model: model)),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('开启 DSH'), findsOneWidget);
  });

  for (final Brightness brightness in <Brightness>[
    Brightness.dark,
    Brightness.light,
  ]) {
    for (final Size size in <Size>[
      const Size(1080, 720),
      const Size(960, 660),
    ]) {
      testWidgets(
        'every page builds at $size in the ${brightness.name} palette',
        (WidgetTester tester) async {
          _useSurface(tester, size);

          final Directory temp = _newTempDir('dsh-form-test-');
          addTearDown(() {
            if (temp.existsSync()) {
              temp.deleteSync(recursive: true);
            }
          });
          final MainFormModel model =
              _newModel(uiSettingsPath: _tempSettingsPath(temp));
          addTearDown(model.dispose);

          await tester.pumpWidget(
            MaterialApp(
              theme: DshTheme.themeData(brightness),
              home: MainForm(model: model),
            ),
          );
          await tester.pump();
          expect(
            tester.takeException(),
            isNull,
            reason: 'dashboard at $size in ${brightness.name}',
          );

          for (final String label in <String>[
            'DSH管理',
            '运行日志',
            '设置',
            '控制台',
          ]) {
            await tester.tap(find.widgetWithText(DshSidebarItem, label));
            await tester.pumpAndSettle();
            expect(
              tester.takeException(),
              isNull,
              reason: '$label at $size in ${brightness.name}',
            );
          }
        },
      );
    }
  }

  testWidgets('log panel renders every line in its own colour', (
    WidgetTester tester,
  ) async {
    final ScrollController controller = ScrollController();
    addTearDown(controller.dispose);

    const List<LogLine> lines = <LogLine>[
      LogLine('[12:00:00] [控制] 控制程序已启动。', LogTone.app),
      LogLine('[12:00:01] [DSH] ready', LogTone.output),
      LogLine('[12:00:02] [控制] 失败', LogTone.error),
    ];

    for (final (Brightness brightness, DshPalette palette)
        in <(Brightness, DshPalette)>[
          (Brightness.dark, DshPalette.dark),
          (Brightness.light, DshPalette.light),
        ]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: DshTheme.themeData(brightness),
          home: Scaffold(
            body: LogPanel(lines: lines, controller: controller),
          ),
        ),
      );
      // MaterialApp animates a theme change, so let it settle before reading
      // the rendered colours.
      await tester.pumpAndSettle();

      final Text appLine = tester.widget<Text>(
        find.text('[12:00:00] [控制] 控制程序已启动。'),
      );
      final Text outputLine = tester.widget<Text>(
        find.text('[12:00:01] [DSH] ready'),
      );
      final Text errorLine = tester.widget<Text>(
        find.text('[12:00:02] [控制] 失败'),
      );

      expect(appLine.style?.color, palette.logApp);
      expect(outputLine.style?.color, palette.logOutput);
      expect(errorLine.style?.color, palette.logError);
    }
  });
}
