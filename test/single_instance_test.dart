import 'dart:async';
import 'dart:io';

import 'package:dsh_control_flutter/services/single_instance.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  test(
    'SingleInstance delivers activation from a second process',
    () async {
      final String suffix =
          '${DateTime.now().microsecondsSinceEpoch}-$pid';
      final String mutexName = 'Local\\DshControl.Test.Mutex.$suffix';
      final String eventName = 'Local\\DshControl.Test.Activate.$suffix';

      final SingleInstance primary = await SingleInstance.acquire(
        mutexName: mutexName,
        activateEventName: eventName,
      );
      addTearDown(primary.dispose);
      expect(primary.isPrimary, isTrue);

      final Completer<void> activated = Completer<void>();
      primary.listenForActivation(() {
        if (!activated.isCompleted) {
          activated.complete();
        }
      });

      final Directory tempDir =
          Directory.systemTemp.createTempSync('dsh-single-instance-test-');
      addTearDown(() {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      // Spawn a real second Dart process that calls SingleInstance.acquire with
      // the same mutex/event names so CreateMutexW + GetLastError + OpenEventW
      // + SetEvent + WaitForSingleObject are all exercised across OS processes.
      final File helper = File(p.join(tempDir.path, 'secondary.dart'));
      helper.writeAsStringSync(r'''
import 'dart:io';
import 'package:dsh_control_flutter/services/single_instance.dart';

Future<void> main(List<String> args) async {
  final SingleInstance secondary = await SingleInstance.acquire(
    mutexName: args[0],
    activateEventName: args[1],
  );
  final bool isPrimary = secondary.isPrimary;
  secondary.dispose();
  stdout.writeln('IS_PRIMARY=$isPrimary');
  if (isPrimary) {
    exitCode = 2;
  }
}
''');

      final String packageConfig = p.join(
        Directory.current.path,
        '.dart_tool',
        'package_config.json',
      );
      final ProcessResult result = await Process.run(
        'dart',
        <String>[
          '--packages=$packageConfig',
          helper.path,
          mutexName,
          eventName,
        ],
        workingDirectory: Directory.current.path,
      );

      expect(
        result.exitCode,
        0,
        reason: 'stdout: ${result.stdout}\nstderr: ${result.stderr}',
      );
      expect(result.stdout.toString(), contains('IS_PRIMARY=false'));

      await activated.future.timeout(
        const Duration(seconds: 3),
        onTimeout: () => fail(
          'Primary instance did not receive activation event from second '
          'process (check OpenEventW / SetEvent FFI signatures).',
        ),
      );
    },
    testOn: 'windows',
  );
}
