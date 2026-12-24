import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/config_transfer.dart';
import 'theme.dart';
import 'widgets.dart';

/// Shows the port of `ConfigExportOptionsDialog`; null when cancelled.
Future<ConfigExportOptions?> showExportOptionsDialog(
  BuildContext context, {
  required String profile,
  required String dshHome,
  required List<ConfigMigrationItem> items,
}) {
  return showDialog<ConfigExportOptions>(
    context: context,
    barrierDismissible: false,
    builder: (BuildContext context) => ExportOptionsDialog(
      profile: profile,
      dshHome: dshHome,
      items: items,
    ),
  );
}

/// Shows the import options dialog; null when cancelled.
Future<ConfigImportOptions?> showImportOptionsDialog(
  BuildContext context, {
  required ConfigImportPlan plan,
  required String targetHome,
}) {
  return showDialog<ConfigImportOptions>(
    context: context,
    barrierDismissible: false,
    builder: (BuildContext context) =>
        ImportOptionsDialog(plan: plan, targetHome: targetHome),
  );
}

/// Shows the port of `DeployOptionsDialog`; null when cancelled, otherwise the
/// value of the "同时安装 DSH 插件市场" checkbox.
Future<bool?> showDeployOptionsDialog(
  BuildContext context, {
  required String profile,
  required String runtimeRoot,
}) {
  return showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (BuildContext context) =>
        DeployOptionsDialog(profile: profile, runtimeRoot: runtimeRoot),
  );
}

/// The two option dialogs need a Flutter `BuildContext`; everything else
/// (message boxes, file and folder pickers) is native Win32.
abstract class DialogHost {
  Future<ConfigExportOptions?> showExportOptions({
    required String profile,
    required String dshHome,
    required List<ConfigMigrationItem> items,
  });

  Future<ConfigImportOptions?> showImportOptions({
    required ConfigImportPlan plan,
    required String targetHome,
  });

  Future<bool?> showDeployOptions({
    required String profile,
    required String runtimeRoot,
  });
}

class NavigatorDialogHost implements DialogHost {
  NavigatorDialogHost(this.navigatorKey);

  final GlobalKey<NavigatorState> navigatorKey;

  BuildContext? get _context => navigatorKey.currentContext;

  @override
  Future<ConfigExportOptions?> showExportOptions({
    required String profile,
    required String dshHome,
    required List<ConfigMigrationItem> items,
  }) {
    final BuildContext? context = _context;
    if (context == null) {
      return Future<ConfigExportOptions?>.value();
    }
    return showExportOptionsDialog(
      context,
      profile: profile,
      dshHome: dshHome,
      items: items,
    );
  }

  @override
  Future<ConfigImportOptions?> showImportOptions({
    required ConfigImportPlan plan,
    required String targetHome,
  }) {
    final BuildContext? context = _context;
    if (context == null) {
      return Future<ConfigImportOptions?>.value();
    }
    return showImportOptionsDialog(
      context,
      plan: plan,
      targetHome: targetHome,
    );
  }

  @override
  Future<bool?> showDeployOptions({
    required String profile,
    required String runtimeRoot,
  }) {
    final BuildContext? context = _context;
    if (context == null) {
      return Future<bool?>.value();
    }
    return showDeployOptionsDialog(
      context,
      profile: profile,
      runtimeRoot: runtimeRoot,
    );
  }
}

/// Port of `ConfigExportOptionsDialog` (540x268, "导出选项").
class ExportOptionsDialog extends StatefulWidget {
  const ExportOptionsDialog({
    super.key,
    required this.profile,
    required this.dshHome,
    required this.items,
  });

  final String profile;
  final String dshHome;
  final List<ConfigMigrationItem> items;

  @override
  State<ExportOptionsDialog> createState() => _ExportOptionsDialogState();
}

class _ExportOptionsDialogState extends State<ExportOptionsDialog> {
  late final Set<String> _selected = widget.items
      .map((ConfigMigrationItem item) => item.id)
      .toSet();
  bool _showEmptyError = false;

  void _submit() {
    if (_selected.isEmpty) {
      setState(() => _showEmptyError = true);
      return;
    }
    final ConfigExportOptions options =
        ConfigExportOptions(selectedItems: _selected);
    Navigator.of(context).pop(options);
  }

  @override
  Widget build(BuildContext context) {
    final DshPalette p = DshTheme.paletteOf(context);
    return _OptionDialogFrame(
      title: '导出选项',
      width: 540,
      onAccept: _submit,
      onCancel: () => Navigator.of(context).pop(),
      acceptText: '开始导出',
      children: <Widget>[
        Text(
          '将导出 profile “${widget.profile}” 的配置\nDSH_HOME：${widget.dshHome}',
          style: DshTheme.dialogInfo(p),
        ),
        const SizedBox(height: 10),
        _MigrationItemPicker(
          items: widget.items,
          selected: _selected,
          onChanged: (Set<String> selected) => setState(() {
            _selected
              ..clear()
              ..addAll(selected);
            _showEmptyError = false;
          }),
        ),
        if (_showEmptyError) ...<Widget>[
          const SizedBox(height: 6),
          Text(
            '请至少选择一项要导出的配置。',
            style: DshTheme.mutedBody(p).copyWith(color: p.dangerForeground),
          ),
        ],
        const SizedBox(height: 8),
        SizedBox(
          width: 500,
          child: Text(
            '插件只导出 npm 包名（plugins.json），导入时按包名自动安装。不包含会话记录、附件、缓存、日志和密钥文件（.env、.credentials.yaml、openai-gateway/api-key 等）；迁移后请重新填写密钥。',
            style: DshTheme.mutedBody(p),
          ),
        ),
      ],
    );
  }
}

/// Import options: choose which items of a package to import.
class ImportOptionsDialog extends StatefulWidget {
  const ImportOptionsDialog({
    super.key,
    required this.plan,
    required this.targetHome,
  });

  final ConfigImportPlan plan;
  final String targetHome;

  @override
  State<ImportOptionsDialog> createState() => _ImportOptionsDialogState();
}

class _ImportOptionsDialogState extends State<ImportOptionsDialog> {
  late final Set<String> _selected = widget.plan.items
      .map((ConfigMigrationItem item) => item.id)
      .toSet();
  bool _showEmptyError = false;

  void _submit() {
    if (_selected.isEmpty) {
      setState(() => _showEmptyError = true);
      return;
    }
    Navigator.of(context)
        .pop(ConfigImportOptions(selectedItems: _selected));
  }

  @override
  Widget build(BuildContext context) {
    final DshPalette p = DshTheme.paletteOf(context);
    return _OptionDialogFrame(
      title: '导入选项',
      width: 600,
      onAccept: _submit,
      onCancel: () => Navigator.of(context).pop(),
      acceptText: '开始导入',
      children: <Widget>[
        Text(
          '配置包：${widget.plan.archivePath}\n'
          'Profile：${widget.plan.profile}\n'
          '目标 DSH_HOME：${widget.targetHome}',
          style: DshTheme.dialogInfo(p),
        ),
        const SizedBox(height: 10),
        _MigrationItemPicker(
          items: widget.plan.items,
          selected: _selected,
          onChanged: (Set<String> selected) => setState(() {
            _selected
              ..clear()
              ..addAll(selected);
            _showEmptyError = false;
          }),
        ),
        if (_showEmptyError) ...<Widget>[
          const SizedBox(height: 6),
          Text(
            '请至少选择一项要导入的配置。',
            style: DshTheme.mutedBody(p).copyWith(color: p.dangerForeground),
          ),
        ],
        const SizedBox(height: 8),
        SizedBox(
          width: 560,
          child: Text(
            '导入前会自动备份当前配置。勾选“插件（npm 包名）”后，导入时会按包名自动安装插件（需要网络连接与可用的 DSH/Node.js 环境）。',
            style: DshTheme.mutedBody(p),
          ),
        ),
      ],
    );
  }
}

/// Grouped checkbox list shared by the export and import option dialogs.
class _MigrationItemPicker extends StatelessWidget {
  const _MigrationItemPicker({
    required this.items,
    required this.selected,
    required this.onChanged,
  });

  final List<ConfigMigrationItem> items;
  final Set<String> selected;
  final ValueChanged<Set<String>> onChanged;

  @override
  Widget build(BuildContext context) {
    final DshPalette p = DshTheme.paletteOf(context);
    final List<ConfigItemGroup> groups = ConfigItemGroup.values
        .where(
          (ConfigItemGroup group) =>
              items.any((ConfigMigrationItem item) => item.group == group),
        )
        .toList();
    final int selectedCount = items
        .where((ConfigMigrationItem item) => selected.contains(item.id))
        .length;

    void toggle(ConfigMigrationItem item, bool value) {
      final Set<String> next = Set<String>.from(selected);
      if (value) {
        next.add(item.id);
      } else {
        next.remove(item.id);
      }
      onChanged(next);
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Text(
              '已选择 $selectedCount / ${items.length} 项',
              style: DshTheme.mutedBody(p),
            ),
            const Spacer(),
            DshLinkButton(
              text: '全选',
              width: 52,
              height: 24,
              enabled: selectedCount != items.length,
              onTap: () => onChanged(
                items.map((ConfigMigrationItem item) => item.id).toSet(),
              ),
            ),
            DshLinkButton(
              text: '全不选',
              width: 64,
              height: 24,
              enabled: selectedCount != 0,
              onTap: () => onChanged(<String>{}),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 320),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                for (int i = 0; i < groups.length; i++) ...<Widget>[
                  Padding(
                    padding: EdgeInsets.only(
                      top: i == 0 ? 0 : 10,
                      bottom: 4,
                    ),
                    child: Text(
                      groups[i].title,
                      style: TextStyle(
                        fontFamily: DshTheme.uiFont,
                        fontFamilyFallback: DshTheme.uiFontFallback,
                        fontSize: DshTheme.baseFontSize,
                        fontWeight: FontWeight.bold,
                        color: p.strongText,
                      ),
                    ),
                  ),
                  for (final ConfigMigrationItem item in items.where(
                    (ConfigMigrationItem item) => item.group == groups[i],
                  ))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: DshCheckbox(
                        value: selected.contains(item.id),
                        onChanged: (bool value) => toggle(item, value),
                        label: item.detail == null
                            ? item.label
                            : '${item.label}（${item.detail}）',
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Port of `DeployOptionsDialog` (560x292, "一键部署 DSH").
class DeployOptionsDialog extends StatefulWidget {
  const DeployOptionsDialog({
    super.key,
    required this.profile,
    required this.runtimeRoot,
  });

  final String profile;
  final String runtimeRoot;

  @override
  State<DeployOptionsDialog> createState() => _DeployOptionsDialogState();
}

class _DeployOptionsDialogState extends State<DeployOptionsDialog> {
  bool _installMarket = true;

  @override
  Widget build(BuildContext context) {
    final DshPalette p = DshTheme.paletteOf(context);
    return _OptionDialogFrame(
      title: '一键部署 DSH',
      width: 560,
      onAccept: () => Navigator.of(context).pop(_installMarket),
      onCancel: () => Navigator.of(context).pop(),
      acceptText: '开始部署',
      children: <Widget>[
        Text(
          '将部署最新版 DSH 到托管运行时\nProfile：${widget.profile}\n运行时目录：${widget.runtimeRoot}',
          style: DshTheme.dialogInfo(p),
        ),
        const SizedBox(height: 10),
        DshCheckbox(
          value: _installMarket,
          onChanged: (bool value) => setState(() => _installMarket = value),
          label:
              '同时安装 DSH 插件市场（dshmarket）\n安装到当前 profile，并允许在 DSH 的“插件 → 插件市场”中浏览和安装插件。',
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: 520,
          child: Text(
            '部署内容：自动检测 Node.js 版本要求，必要时下载 Node.js，安装最新版 @deepseek-ai/dsh 与 pnpm，并可同时安装插件市场 dshmarket。需要网络连接；完成后会把控制器配置切换到该托管运行时。部署前会自动停止正在运行的 DSH。',
            style: DshTheme.mutedBody(p),
          ),
        ),
        const SizedBox(height: 8),
        Text('安装日志会显示在主窗口的运行日志中。', style: DshTheme.mutedBody(p)),
      ],
    );
  }
}

/// Shared chrome of the two option dialogs: white fixed width dialog, the
/// WinForms caption rendered as a heading, `AcceptButton` / `CancelButton`
/// bound to Enter / Escape and the right-to-left button row.
class _OptionDialogFrame extends StatelessWidget {
  const _OptionDialogFrame({
    required this.title,
    required this.width,
    required this.acceptText,
    required this.onAccept,
    required this.onCancel,
    required this.children,
  });

  final String title;
  final double width;
  final String acceptText;
  final VoidCallback onAccept;
  final VoidCallback onCancel;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final DshPalette p = DshTheme.paletteOf(context);
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): onCancel,
        const SingleActivator(LogicalKeyboardKey.enter): onAccept,
      },
      child: Focus(
        autofocus: true,
        child: Dialog(
          backgroundColor: p.dialogBackground,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(DshTheme.cardRadius),
            side: BorderSide(color: p.dialogBorder),
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: width, maxWidth: width),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: TextStyle(
                      fontFamily: DshTheme.uiFont,
                      fontFamilyFallback: DshTheme.uiFontFallback,
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: p.strongText,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: children,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: <Widget>[
                      DshButton(
                        text: acceptText,
                        background: p.primaryBackground,
                        foreground: p.primaryForeground,
                        border: p.primaryBackground,
                        minWidth: 96,
                        minHeight: 34,
                        bold: true,
                        margin: EdgeInsets.zero,
                        onTap: onAccept,
                      ),
                      DshButton(
                        text: '取消',
                        background: p.neutralBackground,
                        foreground: p.slateForeground,
                        border: p.neutralBorder,
                        minWidth: 84,
                        minHeight: 34,
                        margin: const EdgeInsets.only(left: 8),
                        onTap: onCancel,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
