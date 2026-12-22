// ignore_for_file: deprecated_member_use

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path/path.dart' as p;
import 'package:win32/win32.dart' as win32;
import 'package:window_manager/legacy.dart';

import 'models/dsh_config.dart';
import 'models/ui_settings.dart';
import 'services/dsh_controller.dart';
import 'services/single_instance.dart';
import 'ui/dialogs.dart';
import 'ui/main_form.dart';
import 'ui/main_form_model.dart';
import 'ui/native_dialogs.dart';
import 'ui/theme.dart';

/// `MainForm.Text`.
const String _windowTitle = 'DSH 控制器';

/// `MainForm.InitializeForm`: `ClientSize` and `MinimumSize`.
const Size _initialSize = Size(1080, 800);
const Size _minimumSize = Size(960, 660);

/// The window size to ask for: [_initialSize], but never larger than the
/// desktop. A window taller than the screen would be centred with its title
/// bar off-screen and could not be dragged any more, so on a short screen the
/// dashboard scrolls instead.
Size _fitToScreen(Size wanted) {
  final Iterable<ui.FlutterView> views = ui.PlatformDispatcher.instance.views;
  if (views.isEmpty) {
    return wanted;
  }
  final double scale = views.first.devicePixelRatio;
  final int screenWidth = win32.GetSystemMetrics(win32.SM_CXSCREEN);
  final int screenHeight = win32.GetSystemMetrics(win32.SM_CYSCREEN);
  if (scale <= 0 || screenWidth <= 0 || screenHeight <= 0) {
    return wanted;
  }
  // Leave room for the taskbar and the window frame.
  final double maxWidth = screenWidth / scale - 32;
  final double maxHeight = screenHeight / scale - 72;
  return Size(
    wanted.width > maxWidth ? maxWidth : wanted.width,
    wanted.height > maxHeight ? maxHeight : wanted.height,
  );
}

void main(List<String> args) {
  // Everything below has to run inside one zone: the binding remembers the zone
  // it was created in, and `runApp` refuses to build the widget tree in another
  // one (`Zone mismatch`). Frame callbacks then land in the binding's zone while
  // the app schedules them in this one, and the render tree stops being flushed
  // at all: the window stays blank. So the binding is created inside the zone.
  runZonedGuarded(
    () async {
      // The binding must exist before any plugin channel (window_manager, tray)
      // or dart:ui callback is used.
      WidgetsFlutterBinding.ensureInitialized();

      // Publish the semantics tree so Windows accessibility tools (Narrator, UI
      // Automation) can see and drive the controls, like the WinForms original.
      semanticsHandle = SemanticsBinding.instance.ensureSemantics();

      // `Program.Main` installs the crash handlers before anything else runs.
      ui.PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
        reportCrash('UI thread', error, stack);
        return true;
      };
      FlutterError.onError = (FlutterErrorDetails details) {
        reportCrash('UI thread', details.exception, details.stack);
        FlutterError.presentError(details);
      };

      final int? exitCode = await _run(args);
      if (exitCode != null) {
        exit(exitCode);
      }
    },
    (Object error, StackTrace stack) {
      reportCrash('AppDomain', error, stack);
    },
  );
}

/// Keeps the semantics tree alive for the whole process lifetime.
SemanticsHandle? semanticsHandle;

/// `Program.ReportCrash`: appends to `dsh-control-crash.log` next to the
/// executable and never throws.
void reportCrash(String source, Object? error, [StackTrace? stack]) {
  try {
    final DateTime now = DateTime.now();
    final String stamp = '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')} '
        '${now.hour.toString().padLeft(2, '0')}:'
        '${now.minute.toString().padLeft(2, '0')}:'
        '${now.second.toString().padLeft(2, '0')}';
    final String details = error == null
        ? '(no exception object)'
        : '$error${stack == null ? '' : '\n$stack'}';
    final File file = File(
      p.join(p.dirname(Platform.resolvedExecutable), 'dsh-control-crash.log'),
    );
    file.writeAsStringSync(
      '[$stamp] $source\r\n$details\r\n\r\n',
      mode: FileMode.append,
      encoding: utf8,
    );
  } on Object {
    // ReportCrash swallows every failure.
  }
}

/// Port of `Program.Main` + the `MainForm` constructor.
///
/// Returns `null` when the application keeps running, otherwise the process
/// exit code.
Future<int?> _run(List<String> args) async {
  bool autoStart = false;
  String? configArgument;
  for (int i = 0; i < args.length; i++) {
    final String argument = args[i].toLowerCase();
    if (argument == '--autostart') {
      autoStart = true;
    } else if (argument == '--config' && i + 1 < args.length) {
      configArgument = args[++i];
    }
  }

  final SingleInstance instance = await SingleInstance.acquire();
  if (!instance.isPrimary) {
    // The running instance has been asked to show itself; leave immediately.
    return 0;
  }

  final String defaultConfigPath = DshConfig.defaultPath;
  String configPath = defaultConfigPath;
  if (configArgument != null && configArgument.isNotEmpty) {
    try {
      configPath = p.normalize(p.absolute(configArgument));
    } on Object catch (error) {
      NativeDialogs.showMessageBox(
        text: '配置文件路径无效：\n$configArgument\n\n$error',
        caption: _windowTitle,
        icon: NativeMessageBoxIcon.error,
      );
      return 1;
    }
  }

  final DshConfig config;
  try {
    config = DshConfig.loadOrCreate(configPath);
  } on Object catch (error) {
    NativeDialogs.showMessageBox(
      text: '无法读取配置文件：\n$configPath\n\n$error',
      caption: _windowTitle,
      icon: NativeMessageBoxIcon.error,
    );
    return 1;
  }

  try {
    await windowManager.ensureInitialized();

    final GlobalKey<NavigatorState> navigatorKey =
        GlobalKey<NavigatorState>();
    final DshController controller = DshController(config);
    final MainFormModel model = MainFormModel(
      config: config,
      configPath: configPath,
      defaultConfigPath: defaultConfigPath,
      controller: controller,
      dialogHost: NavigatorDialogHost(navigatorKey),
      autoStartDsh: autoStart,
    );

    windowManager.addListener(_MainWindowListener(model));
    runApp(DshControlApp(model: model, navigatorKey: navigatorKey));

    // Every window call has to wait until the engine owns a view: resizing or
    // hiding the runner window before the first frame leaves the Flutter view
    // with a zero size and nothing is ever painted.
    final Completer<void> firstFrame = Completer<void>();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!firstFrame.isCompleted) {
        firstFrame.complete();
      }
    });
    await firstFrame.future;

    await windowManager.setPreventClose(true);
    await _applyWindowSetup(autoStart: autoStart);
    if (autoStart) {
      // The runner shows the window when the engine presents its first frame,
      // which can still happen after the first post-frame callback, so the
      // hidden start repeats the hide until the engine has settled.
      for (final Duration delay in _autostartHideDelays) {
        Timer(delay, () => unawaited(windowManager.hide()));
      }
    }

    await model.tray.init();
    await model.initialize();
    instance.listenForActivation(model.showFromTray);
  } on Object catch (error, stack) {
    reportCrash('Main', error, stack);
    NativeDialogs.showMessageBox(
      text: '控制程序启动失败：\n$error\n\n详细信息已写入 dsh-control-crash.log。',
      caption: _windowTitle,
      icon: NativeMessageBoxIcon.error,
    );
    return 1;
  }

  return null;
}

/// `MainForm.InitializeForm` plus `Form.Show()` / the hidden `--autostart`
/// start.
Future<void> _applyWindowSetup({required bool autoStart}) async {
  await windowManager.setSize(_fitToScreen(_initialSize));
  await windowManager.setMinimumSize(_minimumSize);
  await windowManager.setAlignment(Alignment.center);
  await windowManager.setTitle(_windowTitle);
  if (autoStart) {
    await windowManager.hide();
  } else {
    await windowManager.show();
    await windowManager.focus();
  }
}

/// How long after the first frame an `--autostart` start keeps hiding the
/// window the runner may still be showing.
const List<Duration> _autostartHideDelays = <Duration>[
  Duration(milliseconds: 150),
  Duration(milliseconds: 600),
  Duration(milliseconds: 1500),
];

/// `MainForm.OnFormClosing`: a user close is cancelled and the window is
/// hidden to the tray instead.
class _MainWindowListener extends WindowListener {
  _MainWindowListener(this.model);

  final MainFormModel model;

  @override
  void onWindowClose() {
    unawaited(model.hideToTray());
  }
}

class DshControlApp extends StatelessWidget {
  const DshControlApp({
    super.key,
    required this.model,
    required this.navigatorKey,
  });

  final MainFormModel model;
  final GlobalKey<NavigatorState> navigatorKey;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: model,
      builder: (BuildContext context, Widget? child) {
        return MaterialApp(
          navigatorKey: navigatorKey,
          title: _windowTitle,
          debugShowCheckedModeBanner: false,
          theme: DshTheme.themeData(Brightness.light),
          darkTheme: DshTheme.themeData(Brightness.dark),
          // 主题切换时整窗颜色一起渐变，而不是瞬间跳变。
          themeAnimationDuration: const Duration(milliseconds: 320),
          themeAnimationCurve: DshTheme.emphasized,
          themeMode: switch (model.themeMode) {
            AppThemeMode.dark => ThemeMode.dark,
            AppThemeMode.light => ThemeMode.light,
            AppThemeMode.system => ThemeMode.system,
          },
          home: MainForm(model: model),
        );
      },
    );
  }
}
