import 'package:dsh_control_flutter/services/config_transfer.dart';
import 'package:dsh_control_flutter/ui/dialogs.dart';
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
}
