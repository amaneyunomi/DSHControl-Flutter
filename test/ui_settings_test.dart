import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:dsh_control_flutter/models/ui_settings.dart';

void main() {
  late Directory temp;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('dsh-ui-settings-test-');
  });

  tearDown(() {
    if (temp.existsSync()) {
      temp.deleteSync(recursive: true);
    }
  });

  test('defaultPath points at %LOCALAPPDATA%\\DshControl\\ui-settings.json', () {
    final String? localAppData = Platform.environment['LOCALAPPDATA'];
    final String expectedBase =
        (localAppData != null && localAppData.isNotEmpty)
        ? localAppData
        : Directory.systemTemp.path;
    expect(
      UiSettings.defaultPath,
      p.join(expectedBase, 'DshControl', 'ui-settings.json'),
    );
  });

  test('load falls back to dark for a missing, broken or unknown file', () {
    // Missing file.
    expect(
      UiSettings.load(p.join(temp.path, 'missing.json')),
      AppThemeMode.dark,
    );

    // Unreadable path (a directory where a file is expected).
    final Directory asFile = Directory(p.join(temp.path, 'dir.json'))
      ..createSync();
    expect(UiSettings.load(asFile.path), AppThemeMode.dark);

    // Invalid JSON.
    final File invalid = File(p.join(temp.path, 'invalid.json'))
      ..writeAsStringSync('{ not json');
    expect(UiSettings.load(invalid.path), AppThemeMode.dark);

    // JSON that is not an object.
    final File notObject = File(p.join(temp.path, 'array.json'))
      ..writeAsStringSync('[1, 2, 3]');
    expect(UiSettings.load(notObject.path), AppThemeMode.dark);

    // Unknown value and wrong key.
    final File unknown = File(p.join(temp.path, 'unknown.json'))
      ..writeAsStringSync('{"ThemeMode": "solarized"}');
    expect(UiSettings.load(unknown.path), AppThemeMode.dark);

    final File wrongKey = File(p.join(temp.path, 'wrong-key.json'))
      ..writeAsStringSync('{"themeMode": "light"}');
    expect(UiSettings.load(wrongKey.path), AppThemeMode.dark);
  });

  test('save creates the directory and writes the PascalCase key', () {
    final String path = p.join(temp.path, 'a', 'b', 'ui-settings.json');
    UiSettings.save(AppThemeMode.light, path);

    expect(File(path).existsSync(), isTrue);
    final Object? decoded = jsonDecode(File(path).readAsStringSync());
    expect(decoded, isA<Map<String, dynamic>>());
    expect((decoded! as Map<String, dynamic>)['ThemeMode'], 'light');
    expect(UiSettings.load(path), AppThemeMode.light);

    for (final AppThemeMode mode in AppThemeMode.values) {
      UiSettings.save(mode, path);
      expect(UiSettings.load(path), mode);
    }
  });

  test('save never throws when the file cannot be written', () {
    final File blocker = File(p.join(temp.path, 'blocker'))
      ..writeAsStringSync('x');
    // The parent of the target is a file, so creating the directory fails.
    expect(
      () => UiSettings.save(
        AppThemeMode.light,
        p.join(blocker.path, 'ui-settings.json'),
      ),
      returnsNormally,
    );
  });
}
