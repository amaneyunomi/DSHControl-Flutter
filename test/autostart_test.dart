import 'package:dsh_control_flutter/services/autostart.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  test('omits --config when the config is the default one', () {
    const String exe = r'C:\Program Files\DshControl\DshControl.exe';
    const String config = r'C:\Program Files\DshControl\dsh-control.json';

    final String command =
        AutoStartManager.buildCommand(exe, config, config);

    expect(command, '"$exe" --autostart');
    expect(command, isNot(contains('--config')));
  });

  test('adds --config for a custom config path', () {
    const String exe = r'C:\app\DshControl.exe';
    const String config = r'D:\configs\dsh-control.json';
    const String defaultConfig = r'C:\app\dsh-control.json';

    final String command =
        AutoStartManager.buildCommand(exe, config, defaultConfig);

    expect(command, '"$exe" --autostart --config "$config"');
  });

  test('config path comparison ignores case', () {
    const String exe = r'C:\app\DshControl.exe';
    final String command = AutoStartManager.buildCommand(
      exe,
      r'C:\APP\DSH-CONTROL.JSON',
      r'c:\app\dsh-control.json',
    );
    expect(command, isNot(contains('--config')));
  });

  test('command uses full paths', () {
    final String command = AutoStartManager.buildCommand(
      r'.\DshControl.exe',
      p.join('conf', 'dsh-control.json'),
      r'C:\app\dsh-control.json',
    );
    expect(command, startsWith('"'));
    expect(command, isNot(contains(r'.\DshControl.exe')));
  });
}
