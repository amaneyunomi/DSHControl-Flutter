import 'dart:io';

import 'package:dsh_control_flutter/models/dsh_config.dart';
import 'package:dsh_control_flutter/services/launch_plan.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory temp;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('dsh-launch-test-');
  });

  tearDown(() {
    if (temp.existsSync()) {
      temp.deleteSync(recursive: true);
    }
  });

  DshConfig configWith({
    String? script,
    String nodePath = '',
    List<String>? args,
  }) {
    final DshConfig config = DshConfig(
      workingDirectory: temp.path,
      dshArgs: args ?? <String>['web', '--no-open'],
      nodePath: nodePath,
      dshScriptPath: script ?? '',
    );
    config.normalize();
    return config;
  }

  test('resolves a .js script through the configured node', () {
    final String script = p.join(temp.path, 'bin.js');
    File(script).writeAsStringSync('');
    final String node = p.join(temp.path, 'node.exe');
    File(node).writeAsStringSync('');

    final LaunchPlan plan =
        LaunchPlan.resolve(configWith(script: script, nodePath: node));

    expect(plan.fileName, node);
    expect(plan.processArguments, <String>[script, 'web', '--no-open']);
    expect(plan.workingDirectory, temp.path);
    expect(plan.displayCommand, contains('bin.js'));
    plan.dispose();
  });

  test('rejects a missing working directory', () {
    final DshConfig config = DshConfig(workingDirectory: p.join(temp.path, 'nope'));
    config.normalize();
    expect(() => LaunchPlan.resolve(config), throwsA(isA<FileSystemException>()));
  });

  test('rejects a configured script that does not exist', () {
    final DshConfig config = configWith(script: p.join(temp.path, 'missing.js'));
    expect(() => LaunchPlan.resolve(config), throwsA(isA<FileSystemException>()));
  });

  test('rejects a configured node path that does not exist', () {
    final String script = p.join(temp.path, 'bin.js');
    File(script).writeAsStringSync('');
    final DshConfig config =
        configWith(script: script, nodePath: p.join(temp.path, 'no-node.exe'));
    expect(() => LaunchPlan.resolve(config), throwsA(isA<FileSystemException>()));
  });

  test('wraps a .cmd shim that cannot be resolved to node + bin.js', () {
    final String shim = p.join(temp.path, 'dsh.cmd');
    File(shim).writeAsStringSync('@echo off\r\nrem nothing useful\r\n');

    final LaunchPlan plan = LaunchPlan.resolve(configWith(script: shim));

    expect(p.basename(plan.fileName).toLowerCase(), 'cmd.exe');
    expect(plan.processArguments.first, '/d');
    expect(plan.processArguments[1], '/s');
    expect(plan.processArguments[2], '/c');
    expect(plan.wrapperScriptPath, isNotNull);
    expect(File(plan.wrapperScriptPath!).existsSync(), isTrue);
    expect(File(plan.wrapperScriptPath!).readAsStringSync(), contains('dsh.cmd'));
    plan.dispose();
    expect(File(plan.wrapperScriptPath!).existsSync(), isFalse);
  });

  test('resolves a .cmd shim that points at bin.js to node + script', () {
    final Directory lib = Directory(p.join(temp.path, 'node_modules', '@deepseek-ai',
        'dsh', 'lib'))
      ..createSync(recursive: true);
    final String script = p.join(lib.path, 'bin.js');
    File(script).writeAsStringSync('');
    final String node = p.join(temp.path, 'node.exe');
    File(node).writeAsStringSync('');
    final String shim = p.join(temp.path, 'dsh.cmd');
    File(shim).writeAsStringSync(
        '@echo off\r\nnode "%~dp0node_modules\\@deepseek-ai\\dsh\\lib\\bin.js" %*\r\n');

    final LaunchPlan plan = LaunchPlan.resolve(configWith(script: shim));

    expect(plan.fileName, node);
    expect(plan.processArguments.first, script);
    plan.dispose();
  });

  test('uses powershell for a .ps1 launcher', () {
    final String script = p.join(temp.path, 'dsh.ps1');
    File(script).writeAsStringSync('');

    final LaunchPlan plan = LaunchPlan.resolve(configWith(script: script));

    expect(p.basename(plan.fileName).toLowerCase(), 'powershell.exe');
    expect(plan.processArguments, containsAllInOrder(<String>[
      '-NoLogo',
      '-NoProfile',
      '-ExecutionPolicy',
      'Bypass',
      '-File',
      script,
    ]));
    plan.dispose();
  });

  test('runs an executable launcher directly', () {
    final String exe = p.join(temp.path, 'dsh.exe');
    File(exe).writeAsStringSync('');

    final LaunchPlan plan = LaunchPlan.resolve(configWith(script: exe));

    expect(plan.fileName, exe);
    expect(plan.processArguments, <String>['web', '--no-open']);
    plan.dispose();
  });

  test('findInPath locates a file on PATH', () {
    final String? found = LaunchPlan.findInPath('cmd.exe');
    expect(found, isNotNull);
    expect(File(found!).existsSync(), isTrue);
  });
}
