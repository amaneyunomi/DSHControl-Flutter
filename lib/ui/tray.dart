// The legacy (pre-nativeapi) tray API is deprecated on purpose; the brief asks
// for `TrayManager.setIcon`, and the legacy layer is the one that forwards
// menu item clicks.
// ignore_for_file: deprecated_member_use

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:tray_manager/legacy.dart';
import 'package:tray_manager/tray_manager.dart' as native;

import '../services/dsh_controller.dart';

/// Commands the tray menu can trigger, in the order of `MainForm.BuildTray`.
enum TrayCommand {
  start,
  stop,
  restart,
  toggleAutoStart,
  openWorkingDirectory,
  changeWorkingDirectory,
  exportConfig,
  importConfig,
  deploy,
  installPluginMarket,
  exit,
}

/// Enable / check state of the tray menu (`MainForm.RefreshTrayMenu`).
class TrayMenuState {
  const TrayMenuState({
    required this.canStart,
    required this.canStop,
    required this.canRestart,
    required this.canToggleAutoStart,
    required this.autoStartChecked,
    required this.canOpenWorkingDirectory,
    required this.canChangeWorkingDirectory,
    required this.canExport,
    required this.canImport,
    required this.canDeploy,
    required this.canInstallPluginMarket,
    required this.canExit,
  });

  final bool canStart;
  final bool canStop;
  final bool canRestart;
  final bool canToggleAutoStart;
  final bool autoStartChecked;
  final bool canOpenWorkingDirectory;
  final bool canChangeWorkingDirectory;
  final bool canExport;
  final bool canImport;
  final bool canDeploy;
  final bool canInstallPluginMarket;
  final bool canExit;
}

/// The system tray icon and its context menu (`MainForm.BuildTray`).
class TrayHost {
  TrayHost({required this.onCommand, required this.onDoubleClick});

  final void Function(TrayCommand command) onCommand;
  final VoidCallback onDoubleClick;

  final Map<TrayCommand, MenuItem> _items = <TrayCommand, MenuItem>{};
  final Map<DshState, String> _iconPaths = <DshState, String>{};
  MenuItem? _autoStartItem;
  native.ListenerId? _doubleClickListener;
  DshState? _currentState;
  bool _ready = false;

  bool get isReady => _ready;

  /// Creates the icons, the menu and the tray icon itself.
  Future<void> init() async {
    for (final DshState state in DshState.values) {
      _iconPaths[state] = await _writeIcon(state);
    }

    _items[TrayCommand.start] = _item(TrayCommand.start, '开启 DSH');
    _items[TrayCommand.stop] = _item(TrayCommand.stop, '关闭 DSH');
    _items[TrayCommand.restart] = _item(TrayCommand.restart, '重启 DSH');
    _autoStartItem = MenuItem.checkbox(
      key: 'autostart',
      label: '开机自启（同时自启本程序）',
      toolTip: '勾选后，登录 Windows 时自动启动本程序和 DSH。',
      checked: false,
      onClick: (MenuItem item) => onCommand(TrayCommand.toggleAutoStart),
    );
    _items[TrayCommand.openWorkingDirectory] = _item(
      TrayCommand.openWorkingDirectory,
      '打开工作目录',
    );
    _items[TrayCommand.changeWorkingDirectory] = _item(
      TrayCommand.changeWorkingDirectory,
      '更改工作目录…',
    );
    _items[TrayCommand.exportConfig] = _item(
      TrayCommand.exportConfig,
      '导出配置…',
    );
    _items[TrayCommand.importConfig] = _item(
      TrayCommand.importConfig,
      '导入配置…',
    );
    _items[TrayCommand.deploy] = _item(TrayCommand.deploy, '一键部署 DSH…');
    _items[TrayCommand.installPluginMarket] = _item(
      TrayCommand.installPluginMarket,
      '安装插件市场…',
    );
    _items[TrayCommand.exit] = _item(
      TrayCommand.exit,
      '退出控制程序并关闭 DSH',
    );

    final Menu menu = Menu(
      items: <MenuItem>[
        _items[TrayCommand.start]!,
        _items[TrayCommand.stop]!,
        _items[TrayCommand.restart]!,
        MenuItem.separator(),
        _autoStartItem!,
        MenuItem.separator(),
        _items[TrayCommand.openWorkingDirectory]!,
        _items[TrayCommand.changeWorkingDirectory]!,
        MenuItem.separator(),
        _items[TrayCommand.exportConfig]!,
        _items[TrayCommand.importConfig]!,
        MenuItem.separator(),
        _items[TrayCommand.deploy]!,
        _items[TrayCommand.installPluginMarket]!,
        MenuItem.separator(),
        _items[TrayCommand.exit]!,
      ],
    );

    await trayManager.setIcon(_iconPaths[DshState.stopped]!);
    await trayManager.setToolTip(_toolTip(DshState.stopped));
    await trayManager.setContextMenu(menu);
    _currentState = DshState.stopped;

    // The legacy layer drops double clicks and only enables the automatic
    // context-menu trigger on Linux (native default is `none`), so configure
    // both on the native tray icon.
    final native.TrayIcon? icon = trayManager.trayIcon;
    if (icon != null) {
      icon.setContextMenuTrigger(native.ContextMenuTrigger.rightClicked);
      _doubleClickListener = icon.addListener((native.TrayIconEvent event) {
        if (event is native.TrayIconDoubleClickedEvent) {
          onDoubleClick();
        }
      });
    }
    _ready = true;
  }

  /// Mirrors `MainForm.UpdateUi`: icon + tooltip per state.
  Future<void> applyState(DshState state) async {
    if (!_ready || _currentState == state) {
      return;
    }
    _currentState = state;
    final String? path = _iconPaths[state];
    if (path == null) {
      return;
    }
    await trayManager.setIcon(path);
    await trayManager.setToolTip(_toolTip(state));
  }

  /// Mirrors `MainForm.RefreshTrayMenu`.
  void updateMenu(TrayMenuState state) {
    if (!_ready) {
      return;
    }
    _items[TrayCommand.start]?.disabled = !state.canStart;
    _items[TrayCommand.stop]?.disabled = !state.canStop;
    _items[TrayCommand.restart]?.disabled = !state.canRestart;
    _autoStartItem
      ?..disabled = !state.canToggleAutoStart
      ..checked = state.autoStartChecked;
    _items[TrayCommand.openWorkingDirectory]?.disabled =
        !state.canOpenWorkingDirectory;
    _items[TrayCommand.changeWorkingDirectory]?.disabled =
        !state.canChangeWorkingDirectory;
    _items[TrayCommand.exportConfig]?.disabled = !state.canExport;
    _items[TrayCommand.importConfig]?.disabled = !state.canImport;
    _items[TrayCommand.deploy]?.disabled = !state.canDeploy;
    _items[TrayCommand.installPluginMarket]?.disabled =
        !state.canInstallPluginMarket;
    _items[TrayCommand.exit]?.disabled = !state.canExit;
  }

  Future<void> destroy() async {
    if (!_ready) {
      return;
    }
    _ready = false;
    final native.ListenerId? listener = _doubleClickListener;
    if (listener != null) {
      trayManager.trayIcon?.removeListener(listener);
      _doubleClickListener = null;
    }
    await trayManager.destroy();
    for (final String path in _iconPaths.values) {
      try {
        final File file = File(path);
        if (file.existsSync()) {
          file.deleteSync();
        }
      } on FileSystemException {
        // The temp file is disposable.
      }
    }
    _iconPaths.clear();
  }

  MenuItem _item(TrayCommand command, String label) {
    return MenuItem(
      key: command.name,
      label: label,
      onClick: (MenuItem item) => onCommand(command),
    );
  }

  static String _toolTip(DshState state) {
    return switch (state) {
      DshState.stopped => 'DSH 控制器 - 已停止',
      DshState.starting => 'DSH 控制器 - 正在启动',
      DshState.running => 'DSH 控制器 - 运行中',
      DshState.stopping => 'DSH 控制器 - 正在停止',
      DshState.restarting => 'DSH 控制器 - 正在重启',
      DshState.external => 'DSH 控制器 - 外部运行中',
    };
  }

  /// `MainForm.CreateTrayIcons` / `MakeTrayIcon`: 32x32 bitmap, the app icon
  /// with a white ellipse at (18,18,14,14) and a state coloured dot at
  /// (21,21,8,8), rendered with dart:ui and written to a temp PNG.
  static Future<String> _writeIcon(DshState state) async {
    final ui.PictureRecorder recorder = ui.PictureRecorder();
    final Canvas canvas = Canvas(recorder);
    _drawBaseIcon(canvas);
    canvas.drawOval(
      const Rect.fromLTWH(18, 18, 14, 14),
      Paint()..color = Colors.white,
    );
    canvas.drawOval(
      const Rect.fromLTWH(21, 21, 8, 8),
      Paint()..color = _dotColor(state),
    );
    final ui.Picture picture = recorder.endRecording();
    final ui.Image image = await picture.toImage(32, 32);
    final ByteData? data = await image.toByteData(
      format: ui.ImageByteFormat.png,
    );
    image.dispose();
    picture.dispose();
    if (data == null) {
      throw StateError('无法生成托盘图标。');
    }

    final File file = File(
      p.join(Directory.systemTemp.path, 'dsh-control-tray-${state.name}.png'),
    );
    await file.writeAsBytes(data.buffer.asUint8List(), flush: true);
    return file.path;
  }

  static Color _dotColor(DshState state) {
    return switch (state) {
      DshState.stopped => const Color(0xFF94A3B8), // rgb(148,163,184)
      DshState.starting => const Color(0xFFF59E0B), // rgb(245,158,11)
      DshState.running => const Color(0xFF22C55E), // rgb(34,197,94)
      DshState.stopping => const Color(0xFFF59E0B), // rgb(245,158,11)
      DshState.restarting => const Color(0xFFF59E0B), // rgb(245,158,11)
      DshState.external => const Color(0xFF3B82F6), // rgb(59,130,246)
    };
  }

  /// The application icon (`app.ico`): a navy rounded tile with a white
  /// chevron, a green dot at the top right and a cyan bar at the bottom right.
  static void _drawBaseIcon(Canvas canvas) {
    final RRect tile = RRect.fromRectAndRadius(
      const Rect.fromLTWH(1, 1, 30, 30),
      const Radius.circular(7),
    );
    canvas.drawRRect(
      tile,
      Paint()
        ..shader = ui.Gradient.linear(
          const Offset(1, 1),
          const Offset(31, 31),
          const <Color>[Color(0xFF1E2A5A), Color(0xFF1B3A8E)],
        ),
    );

    final Paint stroke = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(
      Path()
        ..moveTo(8.5, 9)
        ..lineTo(14.5, 16)
        ..lineTo(8.5, 23),
      stroke,
    );

    canvas.drawCircle(
      const Offset(23.5, 8.5),
      4.2,
      Paint()..color = Colors.white,
    );
    canvas.drawCircle(
      const Offset(23.5, 8.5),
      3.0,
      Paint()..color = const Color(0xFF22C55E),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(17, 21.5, 9, 3),
        const Radius.circular(1.5),
      ),
      Paint()..color = const Color(0xFF38BDF8),
    );
  }
}
