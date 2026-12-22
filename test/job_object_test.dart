import 'dart:io';

import 'package:dsh_control_flutter/services/job_object.dart';
import 'package:test/test.dart';

void main() {
  test('kills the whole process tree when the job handle is closed', () async {
    final Process child = await Process.start(
      'cmd.exe',
      <String>['/d', '/s', '/c', 'ping -n 60 127.0.0.1 > nul'],
      runInShell: false,
    );
    final List<String> warnings = <String>[];
    final JobObject? job = JobObject.tryCreateFor(child.pid, warnings.add);

    expect(warnings, isEmpty, reason: 'job object creation must succeed');
    expect(job, isNotNull);

    job!.dispose();

    // Closing the last job handle terminates every process in the job.
    final int exitCode = await child.exitCode
        .timeout(const Duration(seconds: 10), onTimeout: () => -1);
    expect(exitCode, isNot(-1), reason: 'child must be terminated');
  }, timeout: const Timeout(Duration(seconds: 60)));

  test('terminate() stops the assigned process', () async {
    final Process child = await Process.start(
      'cmd.exe',
      <String>['/d', '/s', '/c', 'ping -n 60 127.0.0.1 > nul'],
    );
    final JobObject? job = JobObject.tryCreateFor(child.pid, null);
    expect(job, isNotNull);

    job!.terminate();
    final int exitCode = await child.exitCode
        .timeout(const Duration(seconds: 10), onTimeout: () => -1);
    expect(exitCode, isNot(-1));
    job.dispose();
  }, timeout: const Timeout(Duration(seconds: 60)));
}
