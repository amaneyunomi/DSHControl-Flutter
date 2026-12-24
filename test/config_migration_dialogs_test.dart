import 'package:dsh_control_flutter/services/config_transfer.dart';
import 'package:dsh_control_flutter/ui/dialogs.dart';
import 'package:dsh_control_flutter/ui/format.dart';
import 'package:dsh_control_flutter/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final List<ConfigMigrationItem> items = <ConfigMigrationItem>[
    const ConfigMigrationItem(
      id: 'profile/web/package.json',
      label: 'package.json',
      group: ConfigItemGroup.profile,
    ),
    const ConfigMigrationItem(
      id: 'plugins',
      label: '插件（npm 包名）',
      group: ConfigItemGroup.plugins,
      detail: '共 1 个：@test/plugin',
    ),
    const ConfigMigrationItem(
      id: 'home/settings.yaml',
      label: 'settings.yaml',
      group: ConfigItemGroup.homeSettings,
    ),
  ];

  ConfigImportPlan buildPlan() => ConfigImportPlan(
        archivePath: r'C:\tmp\config.zip',
        profile: 'web',
        includesPlugins: true,
        includesControllerConfig: false,
        layout: 'config',
        dshHome: null,
        exportedAt: null,
        dshVersion: null,
        pluginCount: 1,
        fileCount: 3,
        entryCount: 3,
        uncompressedBytes: 100,
        items: items,
        pluginPackages: const <String>['@test/plugin'],
      );

  Future<ConfigExportOptions?> openExport(WidgetTester tester) async {
    ConfigExportOptions? result;
    await tester.pumpWidget(
      MaterialApp(
        theme: DshTheme.themeData(Brightness.light),
        home: Builder(
          builder: (BuildContext context) => TextButton(
            onPressed: () async {
              result = await showExportOptionsDialog(
                context,
                profile: 'web',
                dshHome: r'C:\home',
                items: items,
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return result;
  }

  testWidgets('export dialog selects items, rejects empty, returns selection',
      (WidgetTester tester) async {
    await openExport(tester);
    expect(find.byType(ExportOptionsDialog), findsOneWidget);
    expect(find.textContaining('已选择 3 / 3 项'), findsOneWidget);

    await tester.tap(find.text('全不选'));
    await tester.pumpAndSettle();
    expect(find.textContaining('已选择 0 / 3 项'), findsOneWidget);

    await tester.tap(find.text('开始导出'));
    await tester.pumpAndSettle();
    expect(find.text('请至少选择一项要导出的配置。'), findsOneWidget);
    expect(find.byType(ExportOptionsDialog), findsOneWidget);

    await tester.tap(find.text('package.json'));
    await tester.pumpAndSettle();
    expect(find.textContaining('已选择 1 / 3 项'), findsOneWidget);

    await tester.tap(find.text('开始导出'));
    await tester.pumpAndSettle();
    expect(find.byType(ExportOptionsDialog), findsNothing);
  });

  testWidgets('import dialog returns only the checked items',
      (WidgetTester tester) async {
    ConfigImportOptions? result;
    await tester.pumpWidget(
      MaterialApp(
        theme: DshTheme.themeData(Brightness.light),
        home: Builder(
          builder: (BuildContext context) => TextButton(
            onPressed: () async {
              result = await showImportOptionsDialog(
                context,
                plan: buildPlan(),
                targetHome: r'C:\home',
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(ImportOptionsDialog), findsOneWidget);
    expect(find.textContaining('已选择 3 / 3 项'), findsOneWidget);

    await tester.tap(find.text('插件（npm 包名）（共 1 个：@test/plugin）'));
    await tester.pumpAndSettle();
    expect(find.textContaining('已选择 2 / 3 项'), findsOneWidget);

    await tester.tap(find.text('开始导入'));
    await tester.pumpAndSettle();
    expect(find.byType(ImportOptionsDialog), findsNothing);
    expect(result, isNotNull);
    expect(
      result!.selectedItems,
      <String>{'profile/web/package.json', 'home/settings.yaml'},
    );
    expect(result!.includes('plugins'), isFalse);
  });

  test('buildImportSummary reflects whether controller config is selected', () {
    final List<ConfigMigrationItem> withController = <ConfigMigrationItem>[
      ...items,
      const ConfigMigrationItem(
        id: 'dsh-control.json',
        label: 'dsh-control.json',
        group: ConfigItemGroup.controllerConfig,
      ),
    ];
    final ConfigImportPlan plan = ConfigImportPlan(
      archivePath: r'C:\tmp\config.zip',
      profile: 'web',
      includesPlugins: true,
      includesControllerConfig: true,
      layout: 'config',
      dshHome: r'C:\home',
      exportedAt: null,
      dshVersion: null,
      pluginCount: 1,
      fileCount: 4,
      entryCount: 4,
      uncompressedBytes: 200,
      items: withController,
      pluginPackages: const <String>['@test/plugin'],
    );

    final String unchecked = buildImportSummary(
      plan,
      'other-profile',
      r'C:\home',
      selectedItems: const <String>{'profile/web/package.json'},
    );
    expect(unchecked, contains('未勾选控制器配置，将保留本程序当前的启动配置。'));
    expect(unchecked, isNot(contains('包含控制器配置（dsh-control.json）')));
    expect(unchecked, contains('注意：配置包的 profile 为 “web”'));

    final String checked = buildImportSummary(
      plan,
      'other-profile',
      r'C:\home',
      selectedItems: const <String>{
        'profile/web/package.json',
        'dsh-control.json',
      },
    );
    expect(checked, contains('包含控制器配置（dsh-control.json），导入后会更新本程序的启动配置。'));
    expect(checked, isNot(contains('注意：配置包的 profile 为')));
  });

  testWidgets('option dialogs fit 960x660 with many items and empty error', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(960, 660);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final List<ConfigMigrationItem> manyItems = <ConfigMigrationItem>[
      for (int i = 0; i < 16; i++)
        ConfigMigrationItem(
          id: 'item-$i',
          label: '配置文件-$i.yaml',
          group: i < 6
              ? ConfigItemGroup.profile
              : i < 12
              ? ConfigItemGroup.pluginConfigs
              : ConfigItemGroup.homeSettings,
          detail: i.isEven ? '示例说明 $i' : null,
        ),
    ];

    final ConfigImportPlan manyPlan = ConfigImportPlan(
      archivePath: r'C:\very\long\path\to\dsh-config-backup-20261224.zip',
      profile: 'web',
      includesPlugins: false,
      includesControllerConfig: false,
      layout: 'config',
      dshHome: r'C:\Users\Administrator\AppData\Local\dsh-home',
      exportedAt: null,
      dshVersion: null,
      pluginCount: 0,
      fileCount: 16,
      entryCount: 16,
      uncompressedBytes: 4096,
      items: manyItems,
      pluginPackages: const <String>[],
    );

    // ExportOptionsDialog with many items + validation error
    await tester.pumpWidget(
      MaterialApp(
        theme: DshTheme.themeData(Brightness.light),
        home: Scaffold(
          body: ExportOptionsDialog(
            profile: 'web',
            dshHome: r'C:\Users\Administrator\AppData\Local\dsh-home',
            items: manyItems,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'ExportOptionsDialog initial');
    await tester.tap(find.text('全不选'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('开始导出'));
    await tester.pumpAndSettle();
    expect(
      tester.takeException(),
      isNull,
      reason: 'ExportOptionsDialog with empty error',
    );

    // ImportOptionsDialog with many items + validation error
    await tester.pumpWidget(
      MaterialApp(
        theme: DshTheme.themeData(Brightness.dark),
        home: Scaffold(
          body: ImportOptionsDialog(
            plan: manyPlan,
            targetHome: r'C:\Users\Administrator\AppData\Local\dsh-home',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'ImportOptionsDialog initial');
    await tester.tap(find.text('全不选'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('开始导入'));
    await tester.pumpAndSettle();
    expect(
      tester.takeException(),
      isNull,
      reason: 'ImportOptionsDialog with empty error',
    );

    // DeployOptionsDialog
    await tester.pumpWidget(
      MaterialApp(
        theme: DshTheme.themeData(Brightness.dark),
        home: const Scaffold(
          body: DeployOptionsDialog(
            profile: 'web',
            runtimeRoot: r'C:\Users\Administrator\AppData\Local\DshControl\runtime',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'DeployOptionsDialog');
  });
}
