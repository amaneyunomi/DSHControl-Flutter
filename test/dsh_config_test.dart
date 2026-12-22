import 'dart:io';

import 'package:dsh_control_flutter/models/dsh_config.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory temp;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('dsh-config-test-');
  });

  tearDown(() {
    if (temp.existsSync()) {
      temp.deleteSync(recursive: true);
    }
  });

  test('creates a default config when the file does not exist', () {
    final String path = p.join(temp.path, 'dsh-control.json');
    final DshConfig config = DshConfig.loadOrCreate(path);

    expect(File(path).existsSync(), isTrue);
    expect(config.workingDirectory, DshConfig.userProfile);
    expect(config.dshArgs, <String>['web', '--no-open']);
    expect(config.dshUrl, 'http://127.0.0.1:3080');
  });

  test('round trips through save and parse with PascalCase keys', () {
    final String path = p.join(temp.path, 'dsh-control.json');
    final DshConfig config = DshConfig(
      workingDirectory: temp.path,
      dshArgs: <String>['web', '--port', '4000'],
      dshUrl: 'http://127.0.0.1:4000',
      nodePath: r'C:\node\node.exe',
      dshScriptPath: r'C:\dsh\lib\bin.js',
      dshHome: r'C:\dsh-home',
    );
    config.save(path);

    final String json = File(path).readAsStringSync();
    expect(json, contains('"WorkingDirectory"'));
    expect(json, contains('"DshArgs"'));

    final DshConfig reloaded = DshConfig.loadOrCreate(path);
    expect(reloaded.workingDirectory, temp.path);
    expect(reloaded.dshArgs, <String>['web', '--port', '4000']);
    expect(reloaded.dshUrl, 'http://127.0.0.1:4000');
    expect(reloaded.nodePath, r'C:\node\node.exe');
    expect(reloaded.dshScriptPath, r'C:\dsh\lib\bin.js');
    expect(reloaded.dshHome, r'C:\dsh-home');
  });

  test('normalizes empty and invalid values', () {
    final DshConfig config = DshConfig(
      workingDirectory: '   ',
      dshArgs: <String>['  ', ' web '],
      dshUrl: 'not-a-url',
    );
    config.normalize();

    expect(config.workingDirectory, DshConfig.userProfile);
    expect(config.dshArgs, <String>['web']);
    expect(config.dshUrl, 'http://127.0.0.1:3080');
  });

  test('falls back to default args when none remain', () {
    final DshConfig config = DshConfig(dshArgs: <String>[' ', '']);
    config.normalize();
    expect(config.dshArgs, <String>['web', '--no-open']);
  });

  test('accepts comments, trailing commas and lower-case keys', () {
    const String json = '''
{
  // the working directory
  "workingDirectory": "D:\\\\work",
  "dshArgs": ["web", "--no-open",],
  "dshUrl": "https://127.0.0.1:3080",
}
''';
    final DshConfig config = DshConfig.parse(json);
    expect(config.workingDirectory, r'D:\work');
    expect(config.dshArgs, <String>['web', '--no-open']);
    expect(config.dshUrl, 'https://127.0.0.1:3080');
  });

  test('rejects a non-object document', () {
    expect(() => DshConfig.parse('[]'), throwsA(isA<FormatException>()));
  });

  test('copyFrom replaces every field', () {
    final DshConfig target = DshConfig();
    final DshConfig source = DshConfig(
      workingDirectory: temp.path,
      dshArgs: <String>['web'],
      dshUrl: 'http://127.0.0.1:9000',
      nodePath: 'node.exe',
      dshScriptPath: 'bin.js',
      dshHome: 'home',
    );
    target.copyFrom(source);
    expect(target.workingDirectory, temp.path);
    expect(target.dshArgs, <String>['web']);
    expect(target.dshUrl, 'http://127.0.0.1:9000');
    expect(target.nodePath, 'node.exe');
    expect(target.dshScriptPath, 'bin.js');
    expect(target.dshHome, 'home');
  });
}
