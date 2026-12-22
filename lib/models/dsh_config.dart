import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// Controller configuration, stored as `dsh-control.json` next to the executable.
///
/// The JSON keys stay PascalCase so the file stays interchangeable with the
/// original C# controller.
class DshConfig {
  DshConfig({
    this.workingDirectory = '',
    List<String>? dshArgs,
    this.dshUrl = 'http://127.0.0.1:3080',
    this.nodePath = '',
    this.dshScriptPath = '',
    this.dshHome = '',
  }) : dshArgs = dshArgs ?? <String>['web', '--no-open'];

  String workingDirectory;
  List<String> dshArgs;
  String dshUrl;

  /// Optional explicit node.exe path. Empty means auto-detect.
  String nodePath;

  /// Optional explicit DSH launcher: lib\bin.js, dsh.cmd, dsh.exe or dsh.ps1.
  String dshScriptPath;

  /// Optional DSH_HOME override. Empty inherits the user's normal DSH home.
  String dshHome;

  static const List<String> defaultArgs = <String>['web', '--no-open'];
  static const String defaultUrl = 'http://127.0.0.1:3080';

  static String get defaultPath =>
      p.join(p.dirname(Platform.resolvedExecutable), 'dsh-control.json');

  static String get userProfile {
    final String? profile = Platform.environment['USERPROFILE'];
    if (profile != null && profile.isNotEmpty) {
      return profile;
    }
    final String? home = Platform.environment['HOME'];
    if (home != null && home.isNotEmpty) {
      return home;
    }
    return Directory.current.path;
  }

  static DshConfig loadOrCreate(String path) {
    final File file = File(path);
    if (!file.existsSync()) {
      final DshConfig created = DshConfig(workingDirectory: userProfile);
      created.normalize();
      created.save(path);
      return created;
    }
    return parse(file.readAsStringSync());
  }

  static DshConfig parse(String json) {
    final Object? decoded = jsonDecode(_stripJsonComments(json));
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('配置文件为空。');
    }
    final DshConfig config = DshConfig(
      workingDirectory: _string(decoded, 'WorkingDirectory'),
      dshArgs: _stringList(decoded, 'DshArgs'),
      dshUrl: _string(decoded, 'DshUrl'),
      nodePath: _string(decoded, 'NodePath'),
      dshScriptPath: _string(decoded, 'DshScriptPath'),
      dshHome: _string(decoded, 'DshHome'),
    );
    config.normalize();
    return config;
  }

  void copyFrom(DshConfig source) {
    workingDirectory = source.workingDirectory;
    dshArgs = List<String>.from(source.dshArgs);
    dshUrl = source.dshUrl;
    nodePath = source.nodePath;
    dshScriptPath = source.dshScriptPath;
    dshHome = source.dshHome;
    normalize();
  }

  void normalize() {
    workingDirectory = workingDirectory.trim();
    if (workingDirectory.isEmpty) {
      workingDirectory = userProfile;
    }

    dshArgs = dshArgs
        .where((String a) => a.trim().isNotEmpty)
        .map((String a) => a.trim())
        .toList();
    if (dshArgs.isEmpty) {
      dshArgs = List<String>.from(defaultArgs);
    }

    dshUrl = dshUrl.trim();
    final Uri? uri = Uri.tryParse(dshUrl);
    if (uri == null ||
        !uri.hasScheme ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      dshUrl = defaultUrl;
    }

    nodePath = nodePath.trim();
    dshScriptPath = dshScriptPath.trim();
    dshHome = dshHome.trim();
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'WorkingDirectory': workingDirectory,
        'DshArgs': dshArgs,
        'DshUrl': dshUrl,
        'NodePath': nodePath,
        'DshScriptPath': dshScriptPath,
        'DshHome': dshHome,
      };

  void save(String path) {
    final String directory = p.dirname(path);
    if (directory.isNotEmpty) {
      Directory(directory).createSync(recursive: true);
    }
    const JsonEncoder encoder = JsonEncoder.withIndent('  ');
    File(path).writeAsStringSync('${encoder.convert(toJson())}\n');
  }

  static String _string(Map<String, dynamic> map, String key) {
    for (final MapEntry<String, dynamic> entry in map.entries) {
      if (entry.key.toLowerCase() == key.toLowerCase()) {
        final Object? value = entry.value;
        return value is String ? value : (value?.toString() ?? '');
      }
    }
    return '';
  }

  static List<String> _stringList(Map<String, dynamic> map, String key) {
    for (final MapEntry<String, dynamic> entry in map.entries) {
      if (entry.key.toLowerCase() == key.toLowerCase()) {
        final Object? value = entry.value;
        if (value is List) {
          return value.map((Object? e) => e?.toString() ?? '').toList();
        }
      }
    }
    return <String>[];
  }

  /// Strips `//` and `/* */` comments and trailing commas, which the C#
  /// reader accepted.
  static String _stripJsonComments(String source) {
    final StringBuffer buffer = StringBuffer();
    bool inString = false;
    bool escaped = false;
    for (int i = 0; i < source.length; i++) {
      final String char = source[i];
      if (inString) {
        buffer.write(char);
        if (escaped) {
          escaped = false;
        } else if (char == r'\') {
          escaped = true;
        } else if (char == '"') {
          inString = false;
        }
        continue;
      }
      if (char == '"') {
        inString = true;
        buffer.write(char);
        continue;
      }
      if (char == '/' && i + 1 < source.length && source[i + 1] == '/') {
        while (i < source.length && source[i] != '\n') {
          i++;
        }
        buffer.write('\n');
        continue;
      }
      if (char == '/' && i + 1 < source.length && source[i + 1] == '*') {
        i += 2;
        while (i + 1 < source.length &&
            !(source[i] == '*' && source[i + 1] == '/')) {
          i++;
        }
        i++;
        continue;
      }
      buffer.write(char);
    }
    // Remove trailing commas before } or ].
    return buffer.toString().replaceAllMapped(
        RegExp(r',(\s*[}\]])'), (Match match) => match.group(1)!);
  }
}
