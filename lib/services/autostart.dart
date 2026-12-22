import 'dart:io';

import 'package:path/path.dart' as p;

/// Reads and writes the current-user "Run" autostart entry.
class AutoStartManager {
  static const String runKeyPath =
      r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run';
  static const String defaultValueName = 'DshControl';

  static Future<bool> isEnabled({String valueName = defaultValueName}) async {
    final String? command = await getCommand(valueName: valueName);
    return command != null && command.isNotEmpty;
  }

  static Future<String?> getCommand({String valueName = defaultValueName}) async {
    final ProcessResult result = await Process.run(
      'reg.exe',
      <String>['query', runKeyPath, '/v', valueName],
      runInShell: false,
    );
    if (result.exitCode != 0) {
      return null;
    }
    final String output = result.stdout.toString();
    for (final String line in output.split(RegExp(r'\r?\n'))) {
      final String trimmed = line.trim();
      if (!trimmed.toLowerCase().startsWith(valueName.toLowerCase())) {
        continue;
      }
      final RegExpMatch? match =
          RegExp(r'^\S+\s+REG_(EXPAND_)?SZ\s+(.*)$').firstMatch(trimmed);
      if (match != null) {
        return match.group(2)!.trim();
      }
    }
    return null;
  }

  static Future<void> setEnabled({
    required bool enabled,
    required String executablePath,
    required String configPath,
    required String defaultConfigPath,
    String valueName = defaultValueName,
  }) async {
    if (!enabled) {
      final ProcessResult result = await Process.run(
        'reg.exe',
        <String>['delete', runKeyPath, '/v', valueName, '/f'],
        runInShell: false,
      );
      if (result.exitCode != 0 &&
          !result.stderr.toString().toLowerCase().contains('cannot find')) {
        throw StateError('无法删除启动项：${result.stderr}');
      }
      return;
    }

    if (!File(executablePath).existsSync()) {
      throw FileSystemException('找不到控制程序的可执行文件。', executablePath);
    }

    final String command =
        buildCommand(executablePath, configPath, defaultConfigPath);
    final ProcessResult result = await Process.run(
      'reg.exe',
      <String>['add', runKeyPath, '/v', valueName, '/t', 'REG_SZ', '/d', command, '/f'],
      runInShell: false,
    );
    if (result.exitCode != 0) {
      throw StateError('无法写入启动项：${result.stderr}');
    }
  }

  static String buildCommand(
    String executablePath,
    String configPath,
    String defaultConfigPath,
  ) {
    String command = '${_quote(p.normalize(p.absolute(executablePath)))} --autostart';
    if (p.normalize(p.absolute(configPath)).toLowerCase() !=
        p.normalize(p.absolute(defaultConfigPath)).toLowerCase()) {
      command += ' --config ${_quote(p.normalize(p.absolute(configPath)))}';
    }
    return command;
  }

  static String _quote(String value) => '"$value"';
}
