import 'dart:async';
import 'dart:io';

import 'package:dsh_control_flutter/models/dsh_config.dart';
import 'package:dsh_control_flutter/services/dsh_controller.dart';
import 'package:dsh_control_flutter/services/launch_plan.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

const String _serverSource = '''
const http = require('http');
const port = Number(process.env.FAKE_DSH_PORT || 0);
const server = http.createServer((req, res) => {
  res.writeHead(200, { 'Content-Type': 'text/plain' });
  res.end('ok');
});
server.listen(port, '127.0.0.1', () => {
  const actual = server.address().port;
  console.log('dsh web: http://127.0.0.1:' + actual);
});
setInterval(() => {}, 1000);
''';

Future<int> _freePort() async {
  final ServerSocket socket = await ServerSocket.bind('127.0.0.1', 0);
  final int port = socket.port;
  await socket.close();
  return port;
}

Future<DshState> _waitForState(
  DshController controller,
  bool Function(DshState) predicate, {
  Duration timeout = const Duration(seconds: 30),
}) async {
  if (predicate(controller.state)) {
    return controller.state;
  }
  final Completer<DshState> completer = Completer<DshState>();
  late StreamSubscription<DshState> subscription;
  subscription = controller.stateChanges.listen((DshState state) {
    if (predicate(state) && !completer.isCompleted) {
      completer.complete(state);
    }
  });
  try {
    return await completer.future.timeout(timeout);
  } finally {
    await subscription.cancel();
  }
}

void main() {
  final String? node = LaunchPlan.findInPath('node.exe') ??
      LaunchPlan.findInPath('node');

  group('DshController', () {
    late Directory temp;
    late int port;
    late String script;
    DshController? controllerRef;

    setUp(() async {
      temp = Directory.systemTemp.createTempSync('dsh-controller-test-');
      script = p.join(temp.path, 'fake-dsh.js');
      File(script).writeAsStringSync(_serverSource);
      port = await _freePort();
    });

    tearDown(() async {
      final int? pid = controllerRef?.currentProcessId;
      try {
        await controllerRef?.stop();
      } catch (_) {
        // Ignore: the controller may already be stopped.
      }
      controllerRef?.dispose();
      controllerRef = null;
      if (pid != null) {
        try {
          Process.killPid(pid);
        } catch (_) {
          // Already gone.
        }
      }
      for (int i = 0; i < 5 && temp.existsSync(); i++) {
        try {
          temp.deleteSync(recursive: true);
        } catch (_) {
          sleep(const Duration(milliseconds: 300));
        }
      }
    });

    DshConfig config() {
      final DshConfig config = DshConfig(
        workingDirectory: temp.path,
        dshArgs: <String>[],
        dshUrl: 'http://127.0.0.1:$port',
        nodePath: node ?? '',
        dshScriptPath: script,
      );
      config.normalize();
      return config;
    }

    test('starts, becomes ready, reports the URL and stops', () async {
      final DshController controller = DshController(config());
      controllerRef = controller;
      final List<DshLogEntry> logs = <DshLogEntry>[];
      controller.logs.listen(logs.add);
      controller.startMonitoring();

      await controller.start();
      expect(controller.state, DshState.starting);

      try {
        await _waitForState(controller, (DshState s) => s == DshState.running);
      } catch (_) {
        // ignore: avoid_print
        print('state=${controller.state} url=${controller.activeUrl} '
            'pid=${controller.currentProcessId}');
        for (final DshLogEntry entry in logs) {
          // ignore: avoid_print
          print('[${entry.level}] ${entry.message}');
        }
        rethrow;
      }
      expect(controller.state, DshState.running);
      expect(controller.currentProcessId, isNotNull);

      // The tokenized URL printed by the child must be captured.
      await Future<void>.delayed(const Duration(milliseconds: 500));
      final String? activeUrl = controller.activeUrl;
      expect(activeUrl, isNotNull);
      expect(activeUrl, startsWith('http://127.0.0.1:'));
      final int listeningPort = int.parse(activeUrl!.split(':').last);
      expect(logs.any((DshLogEntry e) => e.message.contains('已就绪')), isTrue);

      await controller.stop();
      await _waitForState(controller, (DshState s) => s == DshState.stopped);
      expect(controller.state, DshState.stopped);

      // The port must be free again, i.e. the process tree is really gone.
      final ServerSocket probe =
          await ServerSocket.bind('127.0.0.1', listeningPort);
      await probe.close();

      controller.dispose();
    }, skip: node == null, timeout: const Timeout(Duration(minutes: 2)));

    test('does not take over an externally started DSH', () async {
      final Process external = await Process.start(
        node!,
        <String>[script],
        environment: <String, String>{'FAKE_DSH_PORT': '$port'},
      );
      addTearDown(() => external.kill());

      // Wait until the external server answers.
      for (int i = 0; i < 50; i++) {
        try {
          final HttpClient client = HttpClient();
          final HttpClientRequest request =
              await client.getUrl(Uri.parse('http://127.0.0.1:$port'));
          final HttpClientResponse response = await request.close();
          await response.drain<void>();
          client.close();
          break;
        } catch (_) {
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
      }

      final DshController controller = DshController(config());
      controllerRef = controller;
      controller.startMonitoring();
      await controller.start();

      expect(controller.state, DshState.external);
      expect(controller.currentProcessId, isNull);

      // Stopping must not kill the external process.
      await controller.stop();
      expect(controller.state, DshState.external);

      controller.dispose();
    }, skip: node == null, timeout: const Timeout(Duration(minutes: 2)));

    test('reports a start failure when the launcher is missing', () async {
      final int deadPort = await _freePort();
      final DshConfig broken = DshConfig(
        workingDirectory: temp.path,
        dshUrl: 'http://127.0.0.1:$deadPort',
        dshScriptPath: p.join(temp.path, 'does-not-exist.js'),
      );
      broken.normalize();

      final DshController controller = DshController(broken);
      controllerRef = controller;
      final List<DshLogEntry> logs = <DshLogEntry>[];
      controller.logs.listen(logs.add);

      await controller.start();

      expect(controller.state, DshState.stopped);
      expect(logs.any((DshLogEntry e) => e.level == LogLevel.error), isTrue);
      controller.dispose();
    });
  });
}
