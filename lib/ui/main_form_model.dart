// ignore_for_file: deprecated_member_use

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:window_manager/legacy.dart';

import '../models/dsh_config.dart';
import '../models/ui_settings.dart';
import '../services/autostart.dart';
import '../services/config_transfer.dart';
import '../services/dsh_controller.dart';
import '../services/dsh_deployer.dart';
import 'dialogs.dart';
import 'format.dart';
import 'log_panel.dart';
import 'native_dialogs.dart';
import 'status_badge.dart';
import 'tray.dart';

/// An exception that only carries a user facing message, like the
/// `ArgumentException` / `DirectoryNotFoundException` the form threw.
class _MessageException implements Exception {
  const _MessageException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Port of `MainForm`: every behaviour of the form, without the widgets.
///
/// The view listens to this notifier and rebuilds; long running work (export,
/// import, deploy, plugin market) sets [busy] and streams its progress
/// callback into the log panel, exactly like the C# `SetBusy` + `UiLog`.
class MainFormModel extends ChangeNotifier {
  MainFormModel({
    required this.config,
    required this.configPath,
    required this.defaultConfigPath,
    required this.controller,
    required this.dialogHost,
    required this.autoStartDsh,
    String? uiSettingsPath,
  }) : logFilePath = buildLogFilePath(),
       uiSettingsPath = uiSettingsPath ?? UiSettings.defaultPath,
       _themeMode = UiSettings.load(uiSettingsPath ?? UiSettings.defaultPath) {
    tray = TrayHost(onCommand: handleTrayCommand, onDoubleClick: showFromTray);
  }

  final DshConfig config;
  final String configPath;
  final String defaultConfigPath;
  final DshController controller;
  final DialogHost dialogHost;
  final bool autoStartDsh;

  /// `%LOCALAPPDATA%\DshControl\logs\dsh-control-yyyyMMdd.log`.
  final String logFilePath;

  /// 外观设置文件位置（默认 `%LOCALAPPDATA%\DshControl\ui-settings.json`）。
  final String uiSettingsPath;

  late final TrayHost tray;

  String get executablePath => Platform.resolvedExecutable;

  DshState _state = DshState.stopped;
  DshState get state => _state;

  bool _busy = false;
  bool get busy => _busy;

  bool _exiting = false;
  bool get exiting => _exiting;

  bool _autoStartEnabled = false;
  bool get autoStartEnabled => _autoStartEnabled;

  /// 当前外观模式；构造时同步读取，首帧就是正确的主题。
  AppThemeMode _themeMode;
  AppThemeMode get themeMode => _themeMode;

  /// 切换外观：立即生效并落盘。
  Future<void> setThemeMode(AppThemeMode mode) async {
    _themeMode = mode;
    UiSettings.save(mode, uiSettingsPath);
    notifyListeners();
  }

  final List<LogLine> _lines = <LogLine>[];
  List<LogLine> get lines => List<LogLine>.unmodifiable(_lines);

  /// Mirrors `RichTextBox.TextLength`, which drives `TrimLog`.
  int _logLength = 0;

  /// Called after every appended line so the view can scroll to the end.
  VoidCallback? onLogAppended;

  bool _shutdownDone = false;
  StreamSubscription<DshLogEntry>? _logSubscription;
  StreamSubscription<DshState>? _stateSubscription;
  Timer? _autoStartTimer;

  // ---------------------------------------------------------------------
  // Start up
  // ---------------------------------------------------------------------

  /// `MainForm` constructor body: wire the controller, refresh the autostart
  /// state, write the opening log lines and optionally start DSH.
  Future<void> initialize() async {
    _logSubscription = controller.logs.listen(_appendLog);
    _stateSubscription = controller.stateChanges.listen(updateUi);
    controller.startMonitoring();

    await refreshAutoStartUi();
    if (await _safeAutoStartEnabled()) {
      try {
        // Keeps the stored command in sync with the current executable and
        // config path; a failure here must never stop the program.
        await AutoStartManager.setEnabled(
          enabled: true,
          executablePath: executablePath,
          configPath: configPath,
          defaultConfigPath: defaultConfigPath,
        );
      } on Object {
        // Ignored, like the empty catch in the constructor.
      }
    }

    updateUi(controller.state);
    uiLog(LogLevel.app, '控制程序已启动。');
    uiLog(LogLevel.app, '配置文件：$configPath');
    uiLog(LogLevel.app, '工作目录：${config.workingDirectory}');
    uiLog(LogLevel.app, '服务地址：${config.dshUrl}');

    if (autoStartDsh) {
      _autoStartTimer = Timer(const Duration(milliseconds: 400), startDsh);
    }
  }

  static String buildLogFilePath() {
    final String? localAppData = Platform.environment['LOCALAPPDATA'];
    final String base = localAppData == null || localAppData.isEmpty
        ? Directory.systemTemp.path
        : localAppData;
    final DateTime now = DateTime.now();
    final String stamp =
        '${now.year.toString().padLeft(4, '0')}'
        '${now.month.toString().padLeft(2, '0')}'
        '${now.day.toString().padLeft(2, '0')}';
    return p.join(base, 'DshControl', 'logs', 'dsh-control-$stamp.log');
  }

  // ---------------------------------------------------------------------
  // State
  // ---------------------------------------------------------------------

  /// `UpdateUi`: badge, button enablement, tray icon, tray tooltip and menu.
  void updateUi(DshState state) {
    _state = state;
    unawaited(tray.applyState(state));
    tray.updateMenu(_trayMenuState());
    notifyListeners();
  }

  void setBusy(bool value) {
    _busy = value;
    updateUi(controller.state);
  }

  bool get _idle => !_exiting && !_busy;

  bool get _running =>
      _state == DshState.starting ||
      _state == DshState.running ||
      _state == DshState.restarting;

  bool get canStart => _idle && _state == DshState.stopped;
  bool get canStop =>
      _idle &&
      (_state == DshState.starting || _state == DshState.running);
  bool get canRestart =>
      _idle &&
      (_state == DshState.starting || _state == DshState.running);
  bool get canOpenPage =>
      !_exiting &&
      (_state == DshState.running || _state == DshState.external);
  bool get canHide => !_exiting;
  bool get canExit => !_exiting && !_busy;
  bool get canClearLog => !_exiting;
  bool get canToggleAutoStart => _idle;
  bool get canExport => _idle;
  bool get canImport => _idle;
  bool get canDeploy => _idle;
  bool get canInstallPluginMarket => _idle;
  bool get canChangeWorkingDirectory => _idle;
  bool get canOpenWorkingDirectory => !_exiting;

  TrayMenuState _trayMenuState() {
    return TrayMenuState(
      canStart: canStart,
      canStop: canStop,
      canRestart: canRestart,
      canToggleAutoStart: canToggleAutoStart,
      autoStartChecked: _autoStartEnabled,
      canOpenWorkingDirectory: canOpenWorkingDirectory,
      canChangeWorkingDirectory: canChangeWorkingDirectory,
      canExport: canExport,
      canImport: canImport,
      canDeploy: canDeploy,
      canInstallPluginMarket: canInstallPluginMarket,
      canExit: canExit,
    );
  }

  StatusBadgeStyle get badgeStyle => switch (_state) {
    DshState.stopped => const StatusBadgeStyle(
      '已停止',
      DshStatusKind.stopped,
    ),
    DshState.starting => const StatusBadgeStyle(
      '正在启动…',
      DshStatusKind.busy,
    ),
    DshState.running => const StatusBadgeStyle(
      '运行中',
      DshStatusKind.running,
    ),
    DshState.stopping => const StatusBadgeStyle(
      '正在停止…',
      DshStatusKind.busy,
    ),
    DshState.restarting => const StatusBadgeStyle(
      '正在重启…',
      DshStatusKind.busy,
    ),
    DshState.external => const StatusBadgeStyle(
      '运行中（外部）',
      DshStatusKind.external,
    ),
  };

  String get urlText => config.dshUrl;
  String get workingDirectoryText => config.workingDirectory;
  int? get processId => controller.currentProcessId;

  // ---------------------------------------------------------------------
  // Log
  // ---------------------------------------------------------------------

  /// `UiLog`.
  void uiLog(LogLevel level, String message) {
    _appendLog(DshLogEntry(level, message));
  }

  void _logProgress(String message) => uiLog(LogLevel.app, message);

  /// `AppendLog`: one coloured line per `\n` split piece, the same text also
  /// appended to the daily log file.
  void _appendLog(DshLogEntry entry) {
    final String message = entry.message
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n');
    final List<String> pieces = message.split('\n');
    final String source =
        entry.level == LogLevel.output || entry.level == LogLevel.errorOutput
        ? '[DSH] '
        : '[控制] ';
    final LogTone tone = _logTone(entry.level);
    final String time = _formatTime(entry.time);

    for (int i = 0; i < pieces.length; i++) {
      final String prefix = i == 0 ? '[$time] $source' : ' ' * 17;
      final String line = '$prefix${pieces[i]}';
      _appendColoredText(line, tone);
      _writeLogFile('$line\r\n');
    }

    onLogAppended?.call();
    notifyListeners();
  }

  static LogTone _logTone(LogLevel level) => switch (level) {
    LogLevel.success => LogTone.success,
    LogLevel.warning => LogTone.warning,
    LogLevel.error => LogTone.error,
    LogLevel.output => LogTone.output,
    LogLevel.errorOutput => LogTone.errorOutput,
    LogLevel.app => LogTone.app,
  };

  static String _formatTime(DateTime time) {
    String two(int value) => value.toString().padLeft(2, '0');
    return '${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
  }

  /// `AppendColoredText`.
  void _appendColoredText(String text, LogTone tone) {
    if (_logLength > 300000) {
      _trimLog();
    }
    _lines.add(LogLine(text, tone));
    _logLength += text.length + 1;
  }

  /// `TrimLog`: drop everything up to the first line break at or after a
  /// quarter of the text.
  void _trimLog() {
    if (_lines.isEmpty) {
      return;
    }
    final int cut = _logLength ~/ 4;
    int position = 0;
    int removeCount = 0;
    for (final LogLine line in _lines) {
      position += line.text.length + 1;
      removeCount++;
      if (position > cut) {
        break;
      }
    }
    _lines.removeRange(0, removeCount);
    _logLength = 0;
    for (final LogLine line in _lines) {
      _logLength += line.text.length + 1;
    }
  }

  /// `WriteLogFile`: UTF-8 without BOM, failures are swallowed.
  void _writeLogFile(String line) {
    try {
      final File file = File(logFilePath);
      final Directory directory = file.parent;
      if (!directory.existsSync()) {
        directory.createSync(recursive: true);
      }
      file.writeAsStringSync(line, mode: FileMode.append, encoding: utf8);
    } on FileSystemException {
      // The log file is best effort.
    }
  }

  /// `ClearLog`: only the display is cleared, the file keeps its content.
  void clearLog() {
    _lines.clear();
    _logLength = 0;
    uiLog(LogLevel.app, '日志显示已清空（日志文件保留）。');
  }

  // ---------------------------------------------------------------------
  // Auto start
  // ---------------------------------------------------------------------

  Future<bool> _safeAutoStartEnabled() async {
    try {
      return await AutoStartManager.isEnabled();
    } on Object {
      return false;
    }
  }

  /// `RefreshAutoStartUi`.
  Future<void> refreshAutoStartUi() async {
    _autoStartEnabled = await _safeAutoStartEnabled();
    tray.updateMenu(_trayMenuState());
    notifyListeners();
  }

  /// `ApplyAutoStart`.
  Future<void> applyAutoStart(bool enabled) async {
    try {
      await AutoStartManager.setEnabled(
        enabled: enabled,
        executablePath: executablePath,
        configPath: configPath,
        defaultConfigPath: defaultConfigPath,
      );
      uiLog(
        LogLevel.success,
        enabled
            ? '已开启开机自启：登录 Windows 后将自动启动本程序，并由本程序启动 DSH。'
            : '已关闭开机自启。',
      );
    } on Object catch (error) {
      uiLog(LogLevel.error, '设置开机自启失败：${_message(error)}');
    }
    await refreshAutoStartUi();
  }

  Future<void> toggleAutoStart() async {
    final bool current = await _safeAutoStartEnabled();
    await applyAutoStart(!current);
  }

  // ---------------------------------------------------------------------
  // DSH control
  // ---------------------------------------------------------------------

  Future<void> startDsh() async {
    if (_exiting) {
      return;
    }
    try {
      await controller.start();
    } on Object catch (error) {
      uiLog(LogLevel.error, '启动操作失败：${_message(error)}');
    }
  }

  Future<void> stopDsh() async {
    if (_exiting) {
      return;
    }
    try {
      await controller.stop();
    } on Object catch (error) {
      uiLog(LogLevel.error, '关闭操作失败：${_message(error)}');
    }
  }

  Future<void> restartDsh() async {
    if (_exiting) {
      return;
    }
    try {
      await controller.restart();
    } on Object catch (error) {
      uiLog(LogLevel.error, '重启操作失败：${_message(error)}');
    }
  }

  /// `OpenDshPage`.
  void openDshPage() {
    final String url = controller.activeUrl ?? config.dshUrl;
    try {
      if (!NativeDialogs.open(url)) {
        throw const _MessageException('ShellExecute 未能打开该地址。');
      }
      uiLog(LogLevel.app, '已打开 DSH 页面：$url');
    } on Object catch (error) {
      uiLog(LogLevel.error, '打开 DSH 页面失败：${_message(error)}');
    }
  }

  // ---------------------------------------------------------------------
  // Export
  // ---------------------------------------------------------------------

  /// `ExportConfigAsync`.
  Future<void> exportConfig() async {
    if (_exiting || _busy) {
      return;
    }
    final String profile = ConfigTransfer.getProfileName(config);
    final String dshHome = ConfigTransfer.getDshHome(config);
    final List<ConfigMigrationItem> items = ConfigTransfer.scanExportItems(
      config,
      configPath: configPath,
    );
    if (items.isEmpty) {
      NativeDialogs.showMessageBox(
        text: '未找到可导出的配置项。\n请确认 DSH 已初始化，并检查 dsh-control.json 的 DshArgs 与 DshHome。',
        caption: '导出配置',
        icon: NativeMessageBoxIcon.warning,
      );
      return;
    }
    final String? zipPath = NativeDialogs.saveFile(
      title: '导出 DSH 配置',
      filter: 'DSH 配置包 (*.zip)|*.zip',
      defaultFileName: 'dsh-config-$profile-${_timestamp()}.zip',
      initialDirectory: _documentsDirectory(),
      defaultExtension: 'zip',
    );
    if (zipPath == null) {
      return;
    }

    final ConfigExportOptions? options = await dialogHost.showExportOptions(
      profile: profile,
      dshHome: dshHome,
      items: items,
    );
    if (options == null) {
      return;
    }

    setBusy(true);
    try {
      uiLog(LogLevel.app, '开始导出配置：$zipPath');
      final ConfigExportResult result = await ConfigTransfer.export(
        config,
        configPath,
        zipPath,
        options,
        progress: _logProgress,
      );
      uiLog(LogLevel.success, '配置已导出：${result.path}');
      uiLog(
        LogLevel.app,
        'profile “${result.profile}”，${result.fileCount} 个文件，'
        '${result.includesPlugins ? "含插件清单（${result.pluginPackages.length} 个 npm 包）" : "不含插件清单"}'
        '${result.includesControllerConfig ? "，含控制器配置" : ""}，'
        '大小 ${formatSize(result.bytes)}。',
      );
      if (result.pluginPackages.isNotEmpty) {
        uiLog(LogLevel.app, '插件包名：${result.pluginPackages.join("、")}');
      }
      for (final String warning in result.warnings) {
        uiLog(LogLevel.warning, warning);
      }

      final NativeMessageBoxResult openFolder = NativeDialogs.showMessageBox(
        text:
            '配置已导出：\n${result.path}\n\n'
            '包含 ${result.fileCount} 个文件，大小 ${formatSize(result.bytes)}。\n'
            '是否打开所在文件夹？',
        caption: '导出完成',
        buttons: NativeMessageBoxButtons.yesNo,
        icon: NativeMessageBoxIcon.information,
      );
      if (openFolder == NativeMessageBoxResult.yes) {
        NativeDialogs.revealInExplorer(result.path);
      }
    } on Object catch (error) {
      uiLog(LogLevel.error, '导出配置失败：${_message(error)}');
      NativeDialogs.showMessageBox(
        text: '导出配置失败：\n${_message(error)}',
        caption: '导出配置',
        icon: NativeMessageBoxIcon.error,
      );
    } finally {
      setBusy(false);
    }
  }

  // ---------------------------------------------------------------------
  // Import
  // ---------------------------------------------------------------------

  /// `ImportConfigAsync`.
  Future<void> importConfig() async {
    if (_exiting || _busy) {
      return;
    }
    final String? archivePath = NativeDialogs.openFile(
      title: '导入 DSH 配置',
      filter: 'DSH 配置包 (*.zip)|*.zip|所有文件 (*.*)|*.*',
    );
    if (archivePath == null) {
      return;
    }

    final String currentProfile = ConfigTransfer.getProfileName(config);
    final ConfigImportPlan plan;
    try {
      plan = await ConfigTransfer.inspect(
        archivePath,
        fallbackProfile: currentProfile,
      );
    } on Object catch (error) {
      NativeDialogs.showMessageBox(
        text: '无法读取配置包：\n${_message(error)}',
        caption: '导入配置',
        icon: NativeMessageBoxIcon.error,
      );
      return;
    }

    final String targetHome = plan.dshHome ?? ConfigTransfer.getDshHome(config);
    final ConfigImportOptions? importOptions =
        await dialogHost.showImportOptions(plan: plan, targetHome: targetHome);
    if (importOptions == null) {
      return;
    }
    final String summary = buildImportSummary(
      plan,
      currentProfile,
      targetHome,
      selectedItems: importOptions.selectedItems,
    );
    final NativeMessageBoxResult confirm = NativeDialogs.showMessageBox(
      text: '$summary\n导入前会自动备份当前配置。是否继续？',
      caption: '确认导入',
      buttons: NativeMessageBoxButtons.okCancel,
      icon: NativeMessageBoxIcon.question,
    );
    if (confirm != NativeMessageBoxResult.ok) {
      return;
    }

    if (_state == DshState.external) {
      NativeDialogs.showMessageBox(
        text:
            '当前 DSH 正在由外部进程运行，控制程序无法安全地停止它。\n'
            '请先手动停止该 DSH 进程，然后再导入配置。',
        caption: '无法导入',
        icon: NativeMessageBoxIcon.warning,
      );
      return;
    }

    setBusy(true);
    bool stoppedByUs = false;
    try {
      if (_running) {
        uiLog(LogLevel.app, '导入配置前先停止 DSH…');
        await controller.stop();
        stoppedByUs = true;
        if (controller.state != DshState.stopped) {
          uiLog(LogLevel.error, 'DSH 未能停止，已取消导入。');
          return;
        }
      }

      final String backupDirectory = ConfigTransfer.getBackupDirectory();
      uiLog(LogLevel.app, '开始导入配置：$archivePath');
      final ConfigImportResult result = await ConfigTransfer.import(
        config,
        configPath,
        archivePath,
        backupDirectory,
        options: importOptions,
        progress: _logProgress,
      );

      // The controller config may have been replaced by the archive.
      notifyListeners();

      uiLog(
        LogLevel.success,
        '配置已导入：${result.filesRestored} 个文件，profile “${result.profile}”。',
      );
      uiLog(LogLevel.app, 'DSH_HOME：${result.dshHome}');
      if (result.restoredPlugins) {
        uiLog(LogLevel.success, '已恢复已安装插件文件（node_modules）。');
      }
      if (result.installedPlugins.isNotEmpty) {
        uiLog(
          LogLevel.success,
          '已按 npm 包名安装插件：${result.installedPlugins.join("、")}',
        );
      }
      final Set<String> loggedPluginFailures = <String>{
        for (final MapEntry<String, String> failure
            in result.pluginInstallErrors.entries)
          '插件 ${failure.key} 安装失败：${failure.value}',
      };
      for (final MapEntry<String, String> failure
          in result.pluginInstallErrors.entries) {
        uiLog(
          LogLevel.error,
          '插件 ${failure.key} 安装失败：${failure.value}',
        );
      }
      if (result.controllerConfigApplied) {
        uiLog(LogLevel.app, '控制器配置（dsh-control.json）已更新。');
      }
      if (result.backupPath != null) {
        uiLog(LogLevel.app, '导入前备份：${result.backupPath}');
      }
      for (final String warning in result.warnings) {
        if (!loggedPluginFailures.contains(warning)) {
          uiLog(LogLevel.warning, warning);
        }
      }

      final String completionMessage =
          '配置导入完成：已恢复 ${result.filesRestored} 个文件，'
          'profile “${result.profile}”。'
          '${result.installedPlugins.isNotEmpty ? "\n已安装插件：${result.installedPlugins.join("、")}" : ""}'
          '${result.pluginInstallErrors.isNotEmpty ? "\n${result.pluginInstallErrors.length} 个插件未能安装（${result.pluginInstallErrors.keys.join("、")}），详情见运行日志。" : ""}'
          '${result.backupPath != null ? "\n\n导入前备份：${result.backupPath}" : ""}';

      final bool hasPluginErrors = result.pluginInstallErrors.isNotEmpty;
      bool restart = false;
      if (stoppedByUs) {
        restart =
            NativeDialogs.showMessageBox(
              text: '$completionMessage\n\n是否立即启动 DSH？',
              caption: '导入完成',
              buttons: NativeMessageBoxButtons.yesNo,
              icon: hasPluginErrors
                  ? NativeMessageBoxIcon.warning
                  : NativeMessageBoxIcon.question,
            ) ==
            NativeMessageBoxResult.yes;
      } else {
        NativeDialogs.showMessageBox(
          text: completionMessage,
          caption: '导入完成',
          icon: hasPluginErrors
              ? NativeMessageBoxIcon.warning
              : NativeMessageBoxIcon.information,
        );
      }

      if (restart) {
        try {
          await controller.start();
        } on Object catch (error) {
          uiLog(LogLevel.error, '导入后启动 DSH 失败：${_message(error)}');
        }
      }
    } on Object catch (error) {
      uiLog(LogLevel.error, '导入配置失败：${_message(error)}');
      final String extra = stoppedByUs
          ? '\n\nDSH 当前保持停止状态，可稍后手动开启。'
          : '';
      NativeDialogs.showMessageBox(
        text: '导入配置失败：\n${_message(error)}$extra',
        caption: '导入配置',
        icon: NativeMessageBoxIcon.error,
      );
    } finally {
      setBusy(false);
    }
  }

  // ---------------------------------------------------------------------
  // Deploy
  // ---------------------------------------------------------------------

  /// `DeployDshAsync`.
  Future<void> deployDsh() async {
    if (_exiting || _busy) {
      return;
    }
    final String profile = DshDeployer.getProfileName(config);
    final bool? includeMarket = await dialogHost.showDeployOptions(
      profile: profile,
      runtimeRoot: DshDeployer.getRuntimeRoot(),
    );
    if (includeMarket == null) {
      return;
    }

    if (_state == DshState.external) {
      NativeDialogs.showMessageBox(
        text:
            '当前 DSH 正在由外部进程运行，控制程序无法安全地停止它。\n'
            '请先手动停止该 DSH 进程，然后再部署。',
        caption: '无法部署',
        icon: NativeMessageBoxIcon.warning,
      );
      return;
    }

    setBusy(true);
    try {
      if (_running) {
        uiLog(LogLevel.app, '部署前先停止 DSH…');
        await controller.stop();
        if (controller.state != DshState.stopped) {
          uiLog(LogLevel.error, 'DSH 未能停止，已取消部署。');
          return;
        }
      }

      uiLog(LogLevel.app, '开始一键部署 DSH…');
      final DeployResult result = await DshDeployer.deploy(
        config,
        DeployOptions(installPluginMarket: includeMarket),
        progress: _logProgress,
      );

      config
        ..nodePath = result.nodePath
        ..dshScriptPath = result.dshPath
        ..save(configPath);
      controller.replaceConfig(config);

      uiLog(
        LogLevel.success,
        'DSH 部署完成：Node ${result.nodeVersion}，DSH ${result.dshVersion}。',
      );
      uiLog(LogLevel.app, '运行时目录：${result.runtimeRoot}');
      uiLog(LogLevel.app, 'Node 路径：${result.nodePath}');
      uiLog(LogLevel.app, 'DSH 脚本：${result.dshPath}');
      uiLog(LogLevel.app, 'pnpm 路径：${result.pnpmPath}');
      uiLog(
        LogLevel.success,
        result.pluginMarketInstalled
            ? '插件市场 ${DshDeployer.marketPackage} 已安装到 profile “$profile”。'
            : '未安装插件市场，可稍后使用“安装插件市场…”单独安装。',
      );
      uiLog(LogLevel.app, '控制器配置已更新，后续启动将使用该托管运行时。');
      for (final String warning in result.warnings) {
        uiLog(LogLevel.warning, warning);
      }

      final bool start =
          NativeDialogs.showMessageBox(
            text:
                'DSH 部署完成。\n\n'
                'Node：${result.nodeVersion}\n'
                'DSH：${result.dshVersion}\n'
                'Profile：$profile\n'
                '运行时目录：${result.runtimeRoot}\n\n'
                '是否立即启动 DSH？',
            caption: '部署完成',
            buttons: NativeMessageBoxButtons.yesNo,
            icon: NativeMessageBoxIcon.information,
          ) ==
          NativeMessageBoxResult.yes;
      if (start) {
        try {
          await controller.start();
        } on Object catch (error) {
          uiLog(LogLevel.error, '部署后启动 DSH 失败：${_message(error)}');
        }
      }
    } on Object catch (error) {
      uiLog(LogLevel.error, '一键部署失败：${_message(error)}');
      NativeDialogs.showMessageBox(
        text: '一键部署失败：\n${_message(error)}',
        caption: '一键部署 DSH',
        icon: NativeMessageBoxIcon.error,
      );
    } finally {
      setBusy(false);
    }
  }

  // ---------------------------------------------------------------------
  // Plugin market
  // ---------------------------------------------------------------------

  /// `InstallPluginMarketAsync`.
  Future<void> installPluginMarket() async {
    if (_exiting || _busy) {
      return;
    }
    if (_state == DshState.external) {
      NativeDialogs.showMessageBox(
        text:
            '当前 DSH 正在由外部进程运行，控制程序无法安全地停止它。\n'
            '请先手动停止该 DSH 进程，然后再安装插件市场。',
        caption: '无法安装',
        icon: NativeMessageBoxIcon.warning,
      );
      return;
    }

    final String profile = DshDeployer.getProfileName(config);
    final NativeMessageBoxResult confirm = NativeDialogs.showMessageBox(
      text:
          '将在 profile “$profile” 中安装 DSH 插件市场'
          '（${DshDeployer.marketPackage}）。\n\n'
          '安装前会停止正在运行的 DSH。是否继续？',
      caption: '安装插件市场',
      buttons: NativeMessageBoxButtons.okCancel,
      icon: NativeMessageBoxIcon.question,
    );
    if (confirm != NativeMessageBoxResult.ok) {
      return;
    }

    setBusy(true);
    try {
      if (_running) {
        uiLog(LogLevel.app, '安装插件市场前先停止 DSH…');
        await controller.stop();
        if (controller.state != DshState.stopped) {
          uiLog(LogLevel.error, 'DSH 未能停止，已取消安装。');
          return;
        }
      }

      uiLog(
        LogLevel.app,
        '开始安装 DSH 插件市场 ${DshDeployer.marketPackage}…',
      );
      final PluginInstallResult result = await DshDeployer.installPluginMarket(
        config,
        progress: _logProgress,
      );
      uiLog(
        LogLevel.success,
        '插件市场 ${result.marketPackage} 已安装到 profile “${result.profile}”。',
      );
      uiLog(LogLevel.app, 'DSH：${result.dshPath}');
      uiLog(LogLevel.app, 'pnpm：${result.pnpmPath}');

      final bool start =
          NativeDialogs.showMessageBox(
            text:
                'DSH 插件市场 ${result.marketPackage} 已安装到 '
                'profile “${result.profile}”。\n\n是否立即启动 DSH？',
            caption: '安装完成',
            buttons: NativeMessageBoxButtons.yesNo,
            icon: NativeMessageBoxIcon.information,
          ) ==
          NativeMessageBoxResult.yes;
      if (start) {
        try {
          await controller.start();
        } on Object catch (error) {
          uiLog(LogLevel.error, '安装后启动 DSH 失败：${_message(error)}');
        }
      }
    } on Object catch (error) {
      uiLog(LogLevel.error, '安装插件市场失败：${_message(error)}');
      NativeDialogs.showMessageBox(
        text: '安装插件市场失败：\n${_message(error)}',
        caption: '安装插件市场',
        icon: NativeMessageBoxIcon.error,
      );
    } finally {
      setBusy(false);
    }
  }

  // ---------------------------------------------------------------------
  // Working directory
  // ---------------------------------------------------------------------

  /// `ApplyWorkingDirectory`.
  ({bool ok, String error}) applyWorkingDirectory(String newDirectory) {
    try {
      final String trimmed = newDirectory.trim();
      if (trimmed.isEmpty) {
        throw const _MessageException('工作目录不能为空。');
      }
      final String fullPath = p.normalize(p.absolute(trimmed));
      if (!Directory(fullPath).existsSync()) {
        throw _MessageException('目录不存在：$fullPath');
      }

      final String previous = config.workingDirectory;
      config.workingDirectory = fullPath;
      config.normalize();
      try {
        config.save(configPath);
      } on Object {
        config.workingDirectory = previous;
        config.normalize();
        rethrow;
      }
      uiLog(LogLevel.success, '默认工作目录已更改为：${config.workingDirectory}');
      return (ok: true, error: '');
    } on Object catch (error) {
      final String message = _message(error);
      uiLog(LogLevel.error, '更改工作目录失败：$message');
      return (ok: false, error: message);
    }
  }

  /// `ChangeWorkingDirectoryAsync`.
  Future<void> changeWorkingDirectory() async {
    if (_exiting || _busy) {
      return;
    }
    final String current = config.workingDirectory;
    final String? selected = NativeDialogs.pickFolder(
      description: '选择 DSH 的默认工作目录（新会话的默认工作区）',
      initialDirectory: Directory(current).existsSync() ? current : null,
    );
    if (selected == null) {
      return;
    }

    final String fullSelected = p.normalize(p.absolute(selected));
    String fullCurrent = current;
    try {
      fullCurrent = p.normalize(p.absolute(current));
    } on Object {
      // Keep the raw value for comparison; applyWorkingDirectory reports any
      // problem, exactly like the C# catch.
    }
    if (fullCurrent.toLowerCase() == fullSelected.toLowerCase()) {
      uiLog(LogLevel.app, '工作目录未更改：$fullSelected');
      return;
    }

    final ({bool ok, String error}) result = applyWorkingDirectory(
      fullSelected,
    );
    if (!result.ok) {
      NativeDialogs.showMessageBox(
        text: '更改工作目录失败：\n${result.error}',
        caption: '更改工作目录',
        icon: NativeMessageBoxIcon.error,
      );
      return;
    }

    final DshState currentState = controller.state;
    if (currentState == DshState.external) {
      uiLog(
        LogLevel.app,
        'DSH 正在由外部进程运行，新工作目录将在外部 DSH 重启后生效。',
      );
    } else if (currentState == DshState.starting ||
        currentState == DshState.running ||
        currentState == DshState.restarting) {
      final NativeMessageBoxResult restart = NativeDialogs.showMessageBox(
        text:
            '默认工作目录已保存。\n\n'
            'DSH 正在运行，新工作目录将在重启 DSH 后生效。\n是否立即重启 DSH？',
        caption: '更改工作目录',
        buttons: NativeMessageBoxButtons.yesNo,
        icon: NativeMessageBoxIcon.question,
      );
      if (restart == NativeMessageBoxResult.yes) {
        await restartDsh();
      }
    } else {
      uiLog(LogLevel.app, '新工作目录将在下次启动 DSH 时生效。');
    }
  }

  /// `OpenWorkingDirectory`.
  void openWorkingDirectory() {
    String directory = config.workingDirectory;
    if (directory.trim().isEmpty) {
      directory =
          Platform.environment['USERPROFILE'] ?? Directory.current.path;
    }
    final String fullPath = p.normalize(p.absolute(directory));
    try {
      if (!Directory(fullPath).existsSync()) {
        final NativeMessageBoxResult create = NativeDialogs.showMessageBox(
          text: '工作目录不存在：\n$fullPath\n\n是否创建该目录？',
          caption: '打开工作目录',
          buttons: NativeMessageBoxButtons.yesNo,
          icon: NativeMessageBoxIcon.question,
        );
        if (create != NativeMessageBoxResult.yes) {
          return;
        }
        Directory(fullPath).createSync(recursive: true);
      }
      if (!NativeDialogs.open(fullPath)) {
        throw const _MessageException('ShellExecute 未能打开该目录。');
      }
      uiLog(LogLevel.app, '已在资源管理器中打开工作目录：$fullPath');
    } on Object catch (error) {
      uiLog(LogLevel.error, '打开工作目录失败：${_message(error)}');
      NativeDialogs.showMessageBox(
        text: '打开工作目录失败：\n${_message(error)}',
        caption: '打开工作目录',
        icon: NativeMessageBoxIcon.error,
      );
    }
  }

  // ---------------------------------------------------------------------
  // Window and tray
  // ---------------------------------------------------------------------

  /// `HideToTray`.
  Future<void> hideToTray() async {
    if (!await windowManager.isVisible()) {
      return;
    }
    await windowManager.hide();
    // The C# code showed a balloon tip here; tray_manager has no balloon API.
  }

  /// `ShowFromTray`.
  Future<void> showFromTray() async {
    if (_exiting) {
      return;
    }
    if (!await windowManager.isVisible()) {
      await windowManager.show();
    }
    if (await windowManager.isMinimized()) {
      await windowManager.restore();
    }
    await windowManager.focus();
  }

  /// `ExitAsync`: stop DSH, drop the tray icon and leave.
  Future<void> exitApp() async {
    if (_exiting) {
      return;
    }
    _exiting = true;
    uiLog(LogLevel.app, '正在退出控制程序并关闭 DSH...');
    updateUi(controller.state);

    try {
      await controller.stop();
    } on Object catch (error) {
      uiLog(LogLevel.warning, '退出时关闭 DSH 出现问题：${_message(error)}');
    }

    await shutdown();
    await windowManager.destroy();
    exit(0);
  }

  /// The tray menu and the double click on the tray icon.
  void handleTrayCommand(TrayCommand command) {
    final Future<void> Function() action = switch (command) {
      TrayCommand.start => startDsh,
      TrayCommand.stop => stopDsh,
      TrayCommand.restart => restartDsh,
      TrayCommand.toggleAutoStart => toggleAutoStart,
      TrayCommand.openWorkingDirectory => () async => openWorkingDirectory(),
      TrayCommand.changeWorkingDirectory => () =>
          _showThen(changeWorkingDirectory),
      TrayCommand.exportConfig => () => _showThen(exportConfig),
      TrayCommand.importConfig => () => _showThen(importConfig),
      TrayCommand.deploy => () => _showThen(deployDsh),
      TrayCommand.installPluginMarket => () => _showThen(installPluginMarket),
      TrayCommand.exit => exitApp,
    };
    unawaited(action());
  }

  /// Tray actions that need the window (the export and deploy dialogs are
  /// Flutter dialogs) open it first.
  Future<void> _showThen(Future<void> Function() action) async {
    await showFromTray();
    await action();
  }

  /// `Cleanup`, without touching the notifier so it can run before `exit`.
  Future<void> shutdown() async {
    if (_shutdownDone) {
      return;
    }
    _shutdownDone = true;
    _autoStartTimer?.cancel();
    _autoStartTimer = null;
    await _logSubscription?.cancel();
    _logSubscription = null;
    await _stateSubscription?.cancel();
    _stateSubscription = null;
    await tray.destroy();
    controller.dispose();
  }

  @override
  void dispose() {
    unawaited(shutdown());
    super.dispose();
  }

  // ---------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------

  static String _message(Object error) {
    if (error is _MessageException) {
      return error.message;
    }
    if (error is ConfigTransferException) {
      return error.message;
    }
    if (error is ProfileDirectoryNotFoundException) {
      return error.message;
    }
    if (error is FileSystemException) {
      return error.message;
    }
    if (error is FormatException) {
      return error.message;
    }
    return error.toString();
  }

  static String _timestamp() {
    final DateTime now = DateTime.now();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${now.year.toString().padLeft(4, '0')}'
        '${two(now.month)}${two(now.day)}-'
        '${two(now.hour)}${two(now.minute)}${two(now.second)}';
  }

  static String? _documentsDirectory() {
    final String? profile = Platform.environment['USERPROFILE'];
    if (profile == null || profile.isEmpty) {
      return null;
    }
    final String documents = p.join(profile, 'Documents');
    return Directory(documents).existsSync() ? documents : null;
  }
}
