import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/dsh_config.dart';

/// Resolves how to start the installed DSH CLI without opening a console window.
class LaunchPlan {
  LaunchPlan({
    required this.fileName,
    List<String>? arguments,
    this.rawArguments,
    this.wrapperScriptPath,
    required this.workingDirectory,
    required this.displayCommand,
  }) : arguments = arguments ?? <String>[];

  final String fileName;
  final List<String> arguments;

  /// Used for cmd.exe wrappers where per-argument quoting is not suitable.
  final String? rawArguments;

  /// Temporary .cmd wrapper generated for a shim that could not be resolved to
  /// node + bin.js. The caller deletes it once the process has exited.
  final String? wrapperScriptPath;

  final String workingDirectory;
  final String displayCommand;

  /// The argument vector handed to `Process.start`.
  List<String> get processArguments =>
      rawArguments != null ? <String>[rawArguments!] : arguments;

  void dispose() {
    final String? wrapper = wrapperScriptPath;
    if (wrapper != null) {
      try {
        File(wrapper).deleteSync();
      } catch (_) {
        // Best effort.
      }
    }
  }

  static LaunchPlan resolve(DshConfig config) {
    String workingDirectory;
    try {
      workingDirectory = p.normalize(p.absolute(config.workingDirectory));
    } catch (error) {
      throw StateError('工作目录无效：${config.workingDirectory}（$error）');
    }

    if (!Directory(workingDirectory).existsSync()) {
      throw FileSystemException('工作目录不存在：$workingDirectory');
    }

    final List<String> dshArgs = config.dshArgs.isNotEmpty
        ? config.dshArgs
        : List<String>.from(DshConfig.defaultArgs);

    if (config.dshScriptPath.trim().isNotEmpty) {
      String script = config.dshScriptPath;
      if (!p.isAbsolute(script)) {
        script = p.absolute(script);
      }
      if (!File(script).existsSync()) {
        throw FileSystemException('配置的 DSH 脚本不存在：$script');
      }
      return _planForScript(script, dshArgs, workingDirectory, config.nodePath);
    }

    // Standard npm global layout on Windows:
    // <prefix>\dsh.cmd + <prefix>\node_modules\@deepseek-ai\dsh\lib\bin.js
    final String? shim = findInPath('dsh.cmd') ?? findInPath('dsh.bat');
    if (shim != null) {
      final String prefix = p.dirname(shim);
      final String js = p.join(
          prefix, 'node_modules', '@deepseek-ai', 'dsh', 'lib', 'bin.js');
      if (File(js).existsSync()) {
        final String? localNode =
            File(p.join(prefix, 'node.exe')).existsSync()
                ? p.join(prefix, 'node.exe')
                : null;
        return _planForJavaScript(
            js, dshArgs, workingDirectory, config.nodePath, localNode);
      }

      // If the shim exists but the standard layout is not found, let cmd.exe resolve it.
      return _planForCmd(shim, dshArgs, workingDirectory);
    }

    final String? exe = findInPath('dsh.exe');
    if (exe != null) {
      return _planForExecutable(exe, dshArgs, workingDirectory);
    }

    // PATH may omit the npm prefix in some shells; still look in the default per-user npm root.
    final String npmPrefix = p.join(_appData, 'npm');
    final String npmJs = p.join(
        npmPrefix, 'node_modules', '@deepseek-ai', 'dsh', 'lib', 'bin.js');
    if (File(npmJs).existsSync()) {
      final String? localNode =
          File(p.join(npmPrefix, 'node.exe')).existsSync()
              ? p.join(npmPrefix, 'node.exe')
              : null;
      return _planForJavaScript(
          npmJs, dshArgs, workingDirectory, config.nodePath, localNode);
    }

    final String? ps1 = findInPath('dsh.ps1');
    if (ps1 != null) {
      return _planForPowerShell(ps1, dshArgs, workingDirectory);
    }

    throw FileSystemException(
      '未找到 DSH。请确认已全局安装 @deepseek-ai/dsh 且 dsh 在 PATH 中，或在 dsh-control.json 中填写 DshScriptPath。',
    );
  }

  static LaunchPlan _planForScript(
    String script,
    List<String> dshArgs,
    String workingDirectory,
    String configuredNodePath,
  ) {
    final String extension = p.extension(script).toLowerCase();
    switch (extension) {
      case '.js':
      case '.mjs':
      case '.cjs':
        return _planForJavaScript(
            script, dshArgs, workingDirectory, configuredNodePath, null);
      case '.cmd':
      case '.bat':
        return _planForCmd(script, dshArgs, workingDirectory);
      case '.ps1':
        return _planForPowerShell(script, dshArgs, workingDirectory);
      default:
        return _planForExecutable(script, dshArgs, workingDirectory);
    }
  }

  static LaunchPlan _planForJavaScript(
    String script,
    List<String> dshArgs,
    String workingDirectory,
    String configuredNodePath,
    String? localNode,
  ) {
    final String node = _resolveNode(configuredNodePath, localNode);
    final List<String> args = <String>[script, ...dshArgs];
    return LaunchPlan(
      fileName: node,
      arguments: args,
      workingDirectory: workingDirectory,
      displayCommand:
          '${_quote(node)} ${_quote(script)} ${_joinForDisplay(dshArgs)}',
    );
  }

  static LaunchPlan _planForCmd(
    String shim,
    List<String> dshArgs,
    String workingDirectory,
  ) {
    // Prefer node + bin.js when the shim points at the standard npm layout;
    // this avoids cmd.exe quoting entirely.
    final String? script = _findScriptInShim(shim);
    if (script != null) {
      final String prefix = p.dirname(shim);
      final String? localNode = File(p.join(prefix, 'node.exe')).existsSync()
          ? p.join(prefix, 'node.exe')
          : null;
      return _planForJavaScript(
          script, dshArgs, workingDirectory, '', localNode);
    }

    final String comspec = Platform.environment['ComSpec'] ?? 'cmd.exe';
    final String command =
        _quote(shim) + (dshArgs.isNotEmpty ? ' ${_joinForDisplay(dshArgs)}' : '');
    final String wrapper = _writeWrapper(command);
    return LaunchPlan(
      fileName: comspec,
      arguments: <String>['/d', '/s', '/c', _quote(wrapper)],
      wrapperScriptPath: wrapper,
      workingDirectory: workingDirectory,
      displayCommand: '${_quote(shim)} ${_joinForDisplay(dshArgs)}',
    );
  }

  /// Reads an npm-generated .cmd/.bat shim and returns the absolute path of the
  /// JavaScript entry point it launches, when it can be determined.
  static String? _findScriptInShim(String shim) {
    try {
      final String content = File(shim).readAsStringSync();
      final RegExpMatch? match = RegExp(
        r'node_modules[\\/]@deepseek-ai[\\/]dsh[\\/]lib[\\/]bin\.js',
        caseSensitive: false,
      ).firstMatch(content);
      if (match == null) {
        return null;
      }

      // Walk back over the prefix that belongs to the path (drive, %~dp0, ".\").
      int start = match.start;
      while (start > 0 &&
          !<String>['"', "'", ' ', '\t', '\r', '\n', '=', ';']
              .contains(content[start - 1])) {
        start--;
      }
      String candidate = content.substring(start, match.end);
      candidate = candidate.replaceAll('%~dp0', '');
      candidate = candidate.replaceAll('%dp0%', '');
      while (candidate.startsWith('.') || candidate.startsWith(r'\')) {
        candidate = candidate.substring(1);
      }

      final String base = p.dirname(shim);
      final List<String> tries = <String>[
        p.normalize(p.join(base, candidate)),
        p.normalize(p.join(base, candidate.replaceAll('/', r'\'))),
        p.normalize(p.join(base, candidate.replaceAll(r'\', '/'))),
      ];
      for (final String tryPath in tries) {
        if (File(tryPath).existsSync()) {
          return tryPath;
        }
      }
    } catch (_) {
      // Fall through to the cmd.exe wrapper.
    }
    return null;
  }

  static String _writeWrapper(String command) {
    final Directory temp = Directory.systemTemp.createTempSync('dsh-control-');
    final String wrapper = p.join(temp.path, 'launch.cmd');
    File(wrapper).writeAsStringSync('@echo off\r\n$command\r\n');
    return wrapper;
  }

  static LaunchPlan _planForPowerShell(
    String script,
    List<String> dshArgs,
    String workingDirectory,
  ) {
    final String powershell = findInPath('powershell.exe') ?? 'powershell.exe';
    final List<String> args = <String>[
      '-NoLogo',
      '-NoProfile',
      '-ExecutionPolicy',
      'Bypass',
      '-File',
      script,
      ...dshArgs,
    ];
    return LaunchPlan(
      fileName: powershell,
      arguments: args,
      workingDirectory: workingDirectory,
      displayCommand:
          '${_quote(powershell)} ${_quote(script)} ${_joinForDisplay(dshArgs)}',
    );
  }

  static LaunchPlan _planForExecutable(
    String executable,
    List<String> dshArgs,
    String workingDirectory,
  ) {
    return LaunchPlan(
      fileName: executable,
      arguments: List<String>.from(dshArgs),
      workingDirectory: workingDirectory,
      displayCommand: '${_quote(executable)} ${_joinForDisplay(dshArgs)}',
    );
  }

  static String _resolveNode(String configuredNodePath, String? localNode) {
    if (configuredNodePath.trim().isNotEmpty) {
      if (!File(configuredNodePath).existsSync()) {
        throw FileSystemException('配置的 Node 路径不存在：$configuredNodePath');
      }
      return configuredNodePath;
    }

    if (localNode != null && File(localNode).existsSync()) {
      return localNode;
    }

    final String? node =
        findInPath('node.exe') ?? findInPath('node');
    if (node == null) {
      throw FileSystemException(
          '未找到 node.exe，请安装 Node.js 或在 dsh-control.json 中填写 NodePath。');
    }
    return node;
  }

  static String? findInPath(String fileName) {
    final String? path = Platform.environment['PATH'];
    if (path == null || path.isEmpty) {
      return null;
    }

    for (final String rawDirectory in path.split(';')) {
      final String directory = rawDirectory.trim().replaceAll('"', '');
      if (directory.isEmpty) {
        continue;
      }
      try {
        final String candidate = p.join(directory, fileName);
        if (File(candidate).existsSync()) {
          return p.normalize(p.absolute(candidate));
        }
      } catch (_) {
        // Ignore malformed PATH entries.
      }
    }

    return null;
  }

  static String get _appData {
    final String? appData = Platform.environment['APPDATA'];
    if (appData != null && appData.isNotEmpty) {
      return appData;
    }
    return p.join(DshConfig.userProfile, 'AppData', 'Roaming');
  }

  static String _joinForDisplay(List<String> args) =>
      args.map(_quoteForCmdIfNeeded).join(' ');

  static String _quoteForCmdIfNeeded(String value) {
    if (value.isEmpty ||
        value.contains(RegExp(r'\s')) ||
        value.contains('"')) {
      return _quote(value.replaceAll('"', r'\"'));
    }
    return value;
  }

  static String _quote(String value) => '"$value"';
}
