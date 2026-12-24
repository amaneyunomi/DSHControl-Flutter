import 'dart:async';
import 'dart:io';

import 'package:dsh_control_flutter/models/dsh_config.dart';
import 'package:dsh_control_flutter/services/config_transfer.dart';
import 'package:dsh_control_flutter/services/dsh_controller.dart';
import 'package:dsh_control_flutter/ui/dialogs.dart';
import 'package:dsh_control_flutter/ui/log_panel.dart';
import 'package:dsh_control_flutter/ui/main_form.dart';
import 'package:dsh_control_flutter/ui/main_form_model.dart';
import 'package:dsh_control_flutter/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// The form never opens a dialog in this test.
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

/// A controller that never touches a process or the network: the real one is
/// covered by `dsh_controller_test.dart`, this test only checks that the
/// buttons reach it and that the form follows its state changes.
class _FakeController extends DshController {
  _FakeController(super.config);

  final StreamController<DshState> _states =
      StreamController<DshState>.broadcast();
  final StreamController<DshLogEntry> _logs =
      StreamController<DshLogEntry>.broadcast();

  DshState _fakeState = DshState.stopped;
  int startCalls = 0;
  int stopCalls = 0;
  int restartCalls = 0;

  @override
  DshState get state => _fakeState;

  @override
  Stream<DshState> get stateChanges => _states.stream;

  @override
  Stream<DshLogEntry> get logs => _logs.stream;

  @override
  int? get currentProcessId =>
      _fakeState == DshState.running ? 4242 : null;

  @override
  String? get activeUrl => 'http://127.0.0.1:39871';

  @override
  void startMonitoring() {}

  @override
  Future<void> start() async {
    startCalls++;
    _emit(DshState.starting);
    _logs.add(
      DshLogEntry(LogLevel.success, 'DSH Web 服务已就绪：http://127.0.0.1:39871'),
    );
    _emit(DshState.running);
  }

  @override
  Future<void> stop() async {
    stopCalls++;
    _emit(DshState.stopping);
    _emit(DshState.stopped);
  }

  @override
  Future<void> restart() async {
    restartCalls++;
    _emit(DshState.restarting);
    _logs.add(
      DshLogEntry(LogLevel.success, 'DSH Web 服务已就绪：http://127.0.0.1:39871'),
    );
    _emit(DshState.running);
  }

  @override
  void dispose() {
    _states.close();
    _logs.close();
    super.dispose();
  }

  void _emit(DshState state) {
    _fakeState = state;
    if (!_states.isClosed) {
      _states.add(state);
    }
  }
}

void main() {
  testWidgets('the buttons drive the controller and the form follows', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final Directory temp = Directory.systemTemp.createTempSync('dsh-form-test-');
    addTearDown(() {
      if (temp.existsSync()) {
        temp.deleteSync(recursive: true);
      }
    });

    final DshConfig config = DshConfig(
      workingDirectory: temp.path,
      dshUrl: 'http://127.0.0.1:39871',
    );
    final _FakeController controller = _FakeController(config);
    final MainFormModel model = MainFormModel(
      config: config,
      configPath: p.join(temp.path, 'dsh-control.json'),
      defaultConfigPath: p.join(temp.path, 'dsh-control.json'),
      controller: controller,
      dialogHost: _NoDialogs(),
      autoStartDsh: false,
    );
    addTearDown(() {
      model.dispose();
      controller.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(theme: DshTheme.themeData(), home: MainForm(model: model)),
    );
    await tester.runAsync(model.initialize);
    await tester.pump();

    expect(find.text('已停止'), findsNWidgets(3));

    // 开启 DSH
    await tester.tap(find.text('开启 DSH'));
    await tester.pump();

    expect(controller.startCalls, 1);
    expect(model.state, DshState.running);
    expect(find.text('运行中'), findsNWidgets(3));
    expect(find.text('进程 PID：4242'), findsOneWidget);
    expect(
      model.lines.any((LogLine line) => line.text.contains('已就绪')),
      isTrue,
    );

    // 重启 DSH
    await tester.ensureVisible(find.text('重启 DSH'));
    await tester.tap(find.text('重启 DSH'));
    await tester.pump();

    expect(controller.restartCalls, 1);
    expect(model.state, DshState.running);

    // 关闭 DSH
    await tester.ensureVisible(find.text('关闭 DSH'));
    await tester.tap(find.text('关闭 DSH'));
    await tester.pump();

    expect(controller.stopCalls, 1);
    expect(model.state, DshState.stopped);
    expect(find.text('已停止'), findsNWidgets(3));

    // 清空日志（运行日志已从仪表盘移到“运行日志”页面）
    await tester.tap(find.text('运行日志'));
    await tester.pumpAndSettle();
    expect(model.lines, isNotEmpty);
    await tester.ensureVisible(find.text('清空日志'));
    await tester.tap(find.text('清空日志'));
    await tester.pump();
    // `ClearLog` only empties the display and says so in one new line.
    expect(model.lines, hasLength(1));
    expect(model.lines.single.text, contains('日志显示已清空'));
  });
}
