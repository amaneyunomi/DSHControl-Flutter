import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:archive/archive_io.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../models/dsh_config.dart';

/// Options for a one-click deployment.
///
/// Mirrors the C# `DeployOptions`: the plugin market is installed by default.
class DeployOptions {
  DeployOptions({this.installPluginMarket = true});

  bool installPluginMarket;
}

/// Result of a successful one-click deployment.
class DeployResult {
  const DeployResult({
    required this.runtimeRoot,
    required this.nodePath,
    required this.nodeVersion,
    required this.dshPath,
    required this.dshVersion,
    required this.pnpmPath,
    this.pluginMarketInstalled = false,
    List<String>? warnings,
  }) : warnings = warnings ?? const <String>[];

  final String runtimeRoot;
  final String nodePath;
  final String nodeVersion;
  final String dshPath;
  final String dshVersion;
  final String pnpmPath;
  final bool pluginMarketInstalled;
  final List<String> warnings;
}

/// Result of a plugin-market-only installation.
class PluginInstallResult {
  const PluginInstallResult({
    required this.dshPath,
    required this.profile,
    required this.pnpmPath,
    required this.marketPackage,
  });

  final String dshPath;
  final String profile;
  final String pnpmPath;
  final String marketPackage;
}

/// Result of installing a list of plugins by npm package name.
class PluginInstallOutcome {
  const PluginInstallOutcome({
    required this.installed,
    required this.failures,
  });

  final List<String> installed;

  /// Package name → error message for the packages that failed to install.
  final Map<String, String> failures;
}

/// A minimal semantic version (major.minor.patch), used for Node.js checks.
class SemVer implements Comparable<SemVer> {
  const SemVer(this.major, this.minor, this.patch);

  final int major;
  final int minor;
  final int patch;

  @override
  int compareTo(SemVer other) {
    final int byMajor = major.compareTo(other.major);
    if (byMajor != 0) {
      return byMajor;
    }
    final int byMinor = minor.compareTo(other.minor);
    if (byMinor != 0) {
      return byMinor;
    }
    return patch.compareTo(other.patch);
  }

  bool operator <(SemVer other) => compareTo(other) < 0;
  bool operator <=(SemVer other) => compareTo(other) <= 0;
  bool operator >(SemVer other) => compareTo(other) > 0;
  bool operator >=(SemVer other) => compareTo(other) >= 0;

  @override
  String toString() => '$major.$minor.$patch';

  @override
  bool operator ==(Object other) =>
      other is SemVer &&
      other.major == major &&
      other.minor == minor &&
      other.patch == patch;

  @override
  int get hashCode => Object.hash(major, minor, patch);

  /// Parses `1.2.3`, `v1.2.3`, `1.2` and versions carrying a `-`/`+` suffix.
  static SemVer? tryParse(String text) {
    String value = text.trim();
    if (value.isEmpty) {
      return null;
    }
    if (value.startsWith('v') || value.startsWith('V')) {
      value = value.substring(1);
    }

    int suffix = -1;
    for (int i = 0; i < value.length; i++) {
      final String char = value[i];
      if (char == '-' || char == '+') {
        suffix = i;
        break;
      }
    }
    if (suffix >= 0) {
      value = value.substring(0, suffix);
    }

    final List<String> parts = value.split('.');
    if (parts.length < 2 || parts.length > 3) {
      return null;
    }

    final int? major = int.tryParse(parts[0]);
    final int? minor = int.tryParse(parts[1]);
    if (major == null || minor == null) {
      return null;
    }

    int patch = 0;
    if (parts.length == 3) {
      final int? parsed = int.tryParse(parts[2]);
      if (parsed == null) {
        return null;
      }
      patch = parsed;
    }

    return SemVer(major, minor, patch);
  }
}

/// One-click deployment of a self-contained DSH runtime (Node.js +
/// `@deepseek-ai/dsh` + pnpm) and installation of the DSH plugin market
/// (`dshmarket`).
class DshDeployer {
  DshDeployer._();

  static const String marketPackage = 'dshmarket';

  /// Environment used by [getRuntimeRoot]. Defaults to the process
  /// environment; the tests (and any UI that wants to simulate one) may swap
  /// it for a copy.
  static Map<String, String> environment = Platform.environment;

  // ---------------------------------------------------------------------
  // Public helpers
  // ---------------------------------------------------------------------

  /// Returns the managed runtime root, honouring `DSH_CONTROL_RUNTIME_ROOT`.
  static String getRuntimeRoot() {
    final String? overrideRoot = environment['DSH_CONTROL_RUNTIME_ROOT'];
    if (overrideRoot != null && overrideRoot.trim().isNotEmpty) {
      return _fullPath(overrideRoot.trim());
    }

    return p.join(_localApplicationData, 'DshControl', 'runtime');
  }

  /// Checks a Node.js version (e.g. `v24.22.3`) against an npm engines range.
  static bool isNodeVersionCompatible(String nodeVersion, String? range) {
    final SemVer? version = SemVer.tryParse(nodeVersion);
    return version != null && nodeSatisfies(version, range);
  }

  /// True when [version] satisfies the (simplified) npm engines [range].
  static bool nodeSatisfies(SemVer version, String? range) {
    if (range == null || range.trim().isEmpty || range.trim() == '*') {
      return true;
    }

    for (final String alternative in range.split('||')) {
      final String trimmedAlternative = alternative.trim();
      if (trimmedAlternative.isEmpty) {
        continue;
      }

      bool matches = true;
      for (final String token in trimmedAlternative
          .split(RegExp(r'\s+'))
          .where((String token) => token.isNotEmpty)) {
        if (!_matchesComparator(version, token)) {
          matches = false;
          break;
        }
      }

      if (matches) {
        return true;
      }
    }

    return false;
  }

  /// Best-effort profile name from `DshArgs` (`--profile <name>`,
  /// `--profile=<name>`, or the first positional argument).
  static String getProfileName(DshConfig config) {
    final List<String> args = config.dshArgs;
    for (int i = 0; i < args.length; i++) {
      final String arg = args[i];
      if (arg.toLowerCase() == '--profile' && i + 1 < args.length) {
        return _sanitizeProfile(args[i + 1]);
      }
      if (arg.toLowerCase().startsWith('--profile=')) {
        return _sanitizeProfile(arg.substring('--profile='.length));
      }
    }

    String? first;
    for (final String arg in args) {
      if (arg.trim().isNotEmpty && !arg.trimLeft().startsWith('-')) {
        first = arg;
        break;
      }
    }
    return _sanitizeProfile(first ?? 'web');
  }

  /// Returns the DSH home directory used by the given controller config.
  static String getDshHome(DshConfig config) {
    final String configured = config.dshHome.trim();
    if (configured.isNotEmpty) {
      return _fullPath(configured);
    }

    final String? env = Platform.environment['DSH_HOME'];
    if (env != null && env.trim().isNotEmpty) {
      return _fullPath(env.trim());
    }

    return p.join(DshConfig.userProfile, '.dsh');
  }

  // ---------------------------------------------------------------------
  // Deployment
  // ---------------------------------------------------------------------

  /// Runs the full deployment.
  static Future<DeployResult> deploy(
    DshConfig config,
    DeployOptions options, {
    void Function(String message)? progress,
    String? runtimeRoot,
  }) async {
    final String root = runtimeRoot ?? getRuntimeRoot();
    Directory(root).createSync(recursive: true);
    final http.Client client = _createHttpClient(const Duration(seconds: 90));

    try {
      progress?.call('正在读取 DSH 最新版本信息…');
      final _DshPackageInfo dshInfo = await _fetchDshInfo(client);
      progress?.call(
        'DSH 最新版本：${dshInfo.version}（要求 Node：${dshInfo.nodeRange ?? "无限制"}）',
      );

      String nodeExe;
      String nodeVersion;
      final String? managedNode =
          await _findManagedSatisfyingNode(root, dshInfo.nodeRange);
      if (managedNode != null) {
        nodeExe = managedNode;
        nodeVersion = await _getNodeVersion(managedNode) ?? '未知版本';
        progress?.call('复用已部署的 Node.js $nodeVersion：$nodeExe');
      } else {
        final String? existingNode =
            await _findSatisfyingNode(config.nodePath, dshInfo.nodeRange);
        if (existingNode != null) {
          nodeExe = existingNode;
          nodeVersion = await _getNodeVersion(existingNode) ?? '未知版本';
          progress?.call('使用已安装的 Node.js $nodeVersion：$nodeExe');
        } else {
          progress?.call('本机未找到满足要求的 Node.js，正在读取 Node.js 版本列表…');
          final _NodeTarget nodeTarget =
              await _selectNodeTarget(client, dshInfo.nodeRange);
          progress?.call(
            '已选择 Node.js ${nodeTarget.version}（${nodeTarget.isLts ? "LTS" : "Current"}）',
          );
          nodeExe = await _downloadAndExtractNode(
            client,
            root,
            nodeTarget,
            progress,
          );
          nodeVersion = nodeTarget.version;
        }
      }

      progress?.call('Node.js $nodeVersion 就绪：$nodeExe');

      final String dshPrefix = p.join(root, 'dsh');
      final String dshBin = p.join(
        dshPrefix,
        'node_modules',
        '@deepseek-ai',
        'dsh',
        'lib',
        'bin.js',
      );
      final String? installedDsh = _readInstalledVersion(
        p.join(dshPrefix, 'node_modules', '@deepseek-ai', 'dsh', 'package.json'),
      );
      if (File(dshBin).existsSync() && installedDsh == dshInfo.version) {
        progress?.call('DSH ${dshInfo.version} 已安装，跳过安装。');
      } else {
        progress?.call('正在安装 DSH ${dshInfo.version} 到托管运行时…');
        Directory(dshPrefix).createSync(recursive: true);
        await _runNpm(
          nodeExe,
          dshPrefix,
          <String>[
            'install',
            '--prefix',
            dshPrefix,
            '--no-audit',
            '--no-fund',
            '--loglevel=error',
            '@deepseek-ai/dsh@${dshInfo.version}',
          ],
          progress,
          '安装 DSH',
          timeoutMinutes: 30,
        );

        if (!File(dshBin).existsSync()) {
          throw StateError('DSH 安装完成但未找到 lib\\bin.js：$dshBin');
        }
      }

      final String pnpmBin = await _ensurePnpm(nodeExe, root, progress);
      progress?.call('pnpm 就绪：$pnpmBin');

      bool marketInstalled = false;
      if (options.installPluginMarket) {
        await _installMarketWith(
          nodeExe,
          dshBin,
          root,
          p.dirname(pnpmBin),
          config,
          progress,
        );
        marketInstalled = true;
      }

      return DeployResult(
        runtimeRoot: root,
        nodePath: nodeExe,
        nodeVersion: nodeVersion,
        dshPath: dshBin,
        dshVersion: dshInfo.version,
        pnpmPath: pnpmBin,
        pluginMarketInstalled: marketInstalled,
      );
    } finally {
      client.close();
    }
  }

  /// Installs `dshmarket` into the profile used by the controller.
  static Future<PluginInstallResult> installPluginMarket(
    DshConfig config, {
    void Function(String message)? progress,
    String? runtimeRoot,
  }) async {
    final String root = runtimeRoot ?? getRuntimeRoot();
    Directory(root).createSync(recursive: true);
    progress?.call('正在定位 DSH 与 Node.js…');
    final _DshCommandTarget target = _resolveDshCommand(config);
    progress?.call('DSH：${target.display}');

    final String nodeDir = p.dirname(target.nodeExe);
    final String pnpmBin =
        await _resolvePnpmForPlugin(target.nodeExe, root, progress);
    progress?.call('pnpm 就绪：$pnpmBin');

    final String profile = getProfileName(config);
    final String dshHome = getDshHome(config);
    final String pathPrefix = '$nodeDir;${p.dirname(pnpmBin)}';
    final String workingDirectory =
        config.workingDirectory.trim().isNotEmpty &&
                Directory(config.workingDirectory).existsSync()
            ? _fullPath(config.workingDirectory)
            : root;

    final List<String> pluginArgs = <String>[
      'plugin',
      '--profile',
      profile,
      'add',
      marketPackage,
    ];
    progress?.call('正在安装 DSH 插件市场 $marketPackage（profile：$profile）…');
    if (target.shimPath != null) {
      final String commandLine = <String>[
        _quote(target.shimPath!),
        ...pluginArgs.map(_quote),
      ].join(' ');
      await _runCmd(
        commandLine,
        workingDirectory,
        pathPrefix,
        dshHome,
        progress,
        '安装插件市场 dshmarket',
        timeoutMinutes: 30,
      );
    } else {
      final List<String> args = <String>[
        ...target.prefixArguments,
        ...pluginArgs,
      ];
      await _runProcess(
        target.fileName,
        args,
        workingDirectory,
        pathPrefix,
        dshHome,
        progress,
        '安装插件市场 dshmarket',
        timeoutMinutes: 30,
      );
    }

    progress?.call('DSH 插件市场 $marketPackage 安装完成。');
    return PluginInstallResult(
      dshPath: target.scriptPath ?? target.display,
      profile: profile,
      pnpmPath: pnpmBin,
      marketPackage: marketPackage,
    );
  }

  /// Installs each plugin by its npm package name into [profile] of [dshHome].
  ///
  /// The installation goes through DSH's own plugin command, which installs
  /// from the npm registry and updates the profile's dependencies and bundles.
  /// A failing package does not stop the remaining ones; failures are
  /// collected in the returned [PluginInstallOutcome].
  static Future<PluginInstallOutcome> installPlugins(
    DshConfig config,
    List<String> packages, {
    String? profile,
    String? dshHome,
    void Function(String message)? progress,
  }) async {
    final List<String> installed = <String>[];
    final Map<String, String> failures = <String, String>{};
    if (packages.isEmpty) {
      return PluginInstallOutcome(installed: installed, failures: failures);
    }

    final String effectiveProfile = profile ?? getProfileName(config);
    final String effectiveHome = dshHome ?? getDshHome(config);
    final String root = getRuntimeRoot();
    Directory(root).createSync(recursive: true);
    progress?.call('正在定位 DSH 与 Node.js…');
    final _DshCommandTarget target = _resolveDshCommand(config);
    progress?.call('DSH：${target.display}');

    final String nodeDir = p.dirname(target.nodeExe);
    final String pnpmBin =
        await _resolvePnpmForPlugin(target.nodeExe, root, progress);
    progress?.call('pnpm 就绪：$pnpmBin');

    final String pathPrefix = '$nodeDir;${p.dirname(pnpmBin)}';
    final String workingDirectory =
        config.workingDirectory.trim().isNotEmpty &&
                Directory(config.workingDirectory).existsSync()
            ? _fullPath(config.workingDirectory)
            : root;

    for (final String package in packages) {
      final String name = package.trim();
      if (name.isEmpty ||
          name.startsWith('-') ||
          RegExp(r'\s').hasMatch(name)) {
        failures[package] = '无效的插件包名。';
        continue;
      }
      final List<String> pluginArgs = <String>[
        'plugin',
        '--profile',
        effectiveProfile,
        'add',
        name,
      ];
      progress?.call('正在安装插件 $name（profile：$effectiveProfile）…');
      try {
        if (target.shimPath != null) {
          final String commandLine = <String>[
            _quote(target.shimPath!),
            ...pluginArgs.map(_quote),
          ].join(' ');
          await _runCmd(
            commandLine,
            workingDirectory,
            pathPrefix,
            effectiveHome,
            progress,
            '安装插件 $name',
            timeoutMinutes: 30,
          );
        } else {
          final List<String> args = <String>[
            ...target.prefixArguments,
            ...pluginArgs,
          ];
          await _runProcess(
            target.fileName,
            args,
            workingDirectory,
            pathPrefix,
            effectiveHome,
            progress,
            '安装插件 $name',
            timeoutMinutes: 30,
          );
        }
        installed.add(name);
        progress?.call('插件 $name 安装完成。');
      } catch (error) {
        final String message = _formatPluginError(error);
        failures[name] = message;
        progress?.call('插件 $name 安装失败：$message');
      }
    }
    return PluginInstallOutcome(installed: installed, failures: failures);
  }

  static String _formatPluginError(Object error) {
    if (error is StateError) {
      return error.message;
    }
    if (error is FileSystemException) {
      return error.message;
    }
    if (error is FormatException) {
      return error.message;
    }
    return error.toString();
  }

  // ---------------------------------------------------------------------
  // Deployment helpers
  // ---------------------------------------------------------------------

  static Future<_DshPackageInfo> _fetchDshInfo(http.Client client) async {
    final String json = await _getString(
      client,
      'https://registry.npmjs.org/@deepseek-ai%2Fdsh/latest',
    );
    final Object? decoded = jsonDecode(json);
    if (decoded is! Map) {
      throw StateError('npm registry 未返回 DSH 的版本号。');
    }
    final Object? version = decoded['version'];
    final String versionText = version is String ? version : '';
    if (versionText.trim().isEmpty) {
      throw StateError('npm registry 未返回 DSH 的版本号。');
    }

    String? nodeRange;
    final Object? engines = decoded['engines'];
    if (engines is Map) {
      final Object? node = engines['node'];
      if (node is String) {
        nodeRange = node;
      }
    }

    return _DshPackageInfo(versionText, nodeRange);
  }

  static Future<_NodeTarget> _selectNodeTarget(
    http.Client client,
    String? nodeRange,
  ) async {
    final String json =
        await _getString(client, 'https://nodejs.org/dist/index.json');
    final Object? decoded = jsonDecode(json);
    if (decoded is! List) {
      throw StateError('Node.js 版本列表格式无效。');
    }

    _NodeTarget? bestLts;
    _NodeTarget? bestAny;
    SemVer? bestLtsVersion;
    SemVer? bestAnyVersion;

    for (final Object? item in decoded) {
      if (item is! Map) {
        continue;
      }
      final Object? versionElement = item['version'];
      if (versionElement is! String) {
        continue;
      }
      final SemVer? parsed = SemVer.tryParse(versionElement);
      if (parsed == null) {
        continue;
      }

      final Object? files = item['files'];
      if (files is! List ||
          !files.any((Object? file) =>
              file is String && file == 'win-x64-zip')) {
        continue;
      }

      if (!nodeSatisfies(parsed, nodeRange)) {
        continue;
      }

      final bool isLts = item['lts'] is String;
      if (isLts && (bestLts == null || parsed > bestLtsVersion!)) {
        bestLts = _NodeTarget(versionElement, true);
        bestLtsVersion = parsed;
      }

      if (bestAny == null || parsed > bestAnyVersion!) {
        bestAny = _NodeTarget(versionElement, isLts);
        bestAnyVersion = parsed;
      }
    }

    if (bestLts != null) {
      return bestLts;
    }
    if (bestAny != null) {
      return bestAny;
    }

    throw StateError(
      '未找到满足 Node 要求（${nodeRange ?? "任意版本"}）的 Windows x64 Node.js 版本。',
    );
  }

  static Future<String?> _findSatisfyingNode(
    String? configuredNodePath,
    String? nodeRange,
  ) async {
    final List<String> candidates = <String>[];
    if (configuredNodePath != null && configuredNodePath.trim().isNotEmpty) {
      candidates.add(configuredNodePath.trim());
    }

    final String? pathNode = _findInPath('node.exe') ?? _findInPath('node');
    if (pathNode != null && pathNode.trim().isNotEmpty) {
      candidates.add(pathNode);
    }

    for (final String candidate in candidates) {
      if (!File(candidate).existsSync()) {
        continue;
      }

      final String? version = await _getNodeVersion(candidate);
      if (version != null && isNodeVersionCompatible(version, nodeRange)) {
        return _fullPath(candidate);
      }
    }

    return null;
  }

  static Future<String?> _findManagedSatisfyingNode(
    String runtimeRoot,
    String? nodeRange,
  ) async {
    final String nodeRoot = p.join(runtimeRoot, 'node');
    if (!Directory(nodeRoot).existsSync()) {
      return null;
    }

    String? bestPath;
    SemVer? bestVersion;
    final List<FileSystemEntity> entries =
        Directory(nodeRoot).listSync(followLinks: false);
    for (final FileSystemEntity entity in entries) {
      if (entity is! Directory) {
        continue;
      }
      final String candidate = p.join(entity.path, 'node.exe');
      if (!File(candidate).existsSync()) {
        continue;
      }

      final String? version = await _getNodeVersion(candidate);
      if (version == null) {
        continue;
      }
      final SemVer? parsed = SemVer.tryParse(version);
      if (parsed == null || !nodeSatisfies(parsed, nodeRange)) {
        continue;
      }

      if (bestPath == null || parsed > bestVersion!) {
        bestPath = candidate;
        bestVersion = parsed;
      }
    }

    return bestPath;
  }

  static Future<String> _downloadAndExtractNode(
    http.Client client,
    String runtimeRoot,
    _NodeTarget target,
    void Function(String message)? progress,
  ) async {
    final String nodeRoot = p.join(runtimeRoot, 'node');
    Directory(nodeRoot).createSync(recursive: true);
    final String targetDir = p.join(nodeRoot, target.version);
    if (File(p.join(targetDir, 'node.exe')).existsSync()) {
      return p.join(targetDir, 'node.exe');
    }

    final String downloadsDir = p.join(runtimeRoot, 'downloads');
    Directory(downloadsDir).createSync(recursive: true);
    final String zipPath = p.join(
      downloadsDir,
      'node-${target.version}-win-x64-${_newGuid()}.zip',
    );

    final List<String> mirrors = <String>[];
    final String? customMirror =
        Platform.environment['DSH_CONTROL_NODE_MIRROR'];
    if (customMirror != null && customMirror.trim().isNotEmpty) {
      mirrors.add(_trimTrailingSlash(customMirror.trim()));
    }
    mirrors.add('https://nodejs.org/dist');
    mirrors.add('https://npmmirror.com/mirrors/node');
    mirrors.add('https://mirrors.ustc.edu.cn/node');
    mirrors.add('https://mirrors.tuna.tsinghua.edu.cn/nodejs-release');

    final List<String> distinctMirrors = <String>[];
    for (final String mirror in mirrors) {
      if (!distinctMirrors
          .any((String existing) => existing.toLowerCase() == mirror.toLowerCase())) {
        distinctMirrors.add(mirror);
      }
    }

    Object? lastError;
    bool downloaded = false;
    for (final String mirror in distinctMirrors) {
      final String url =
          '$mirror/${target.version}/node-${target.version}-win-x64.zip';
      progress?.call('正在下载 Node.js ${target.version}：$url');
      try {
        final File existing = File(zipPath);
        if (existing.existsSync()) {
          existing.deleteSync();
        }

        await _downloadFile(
          client,
          url,
          zipPath,
          progress,
          'Node.js ${target.version}',
        );
        downloaded = true;
        break;
      } catch (error) {
        lastError = error;
        progress?.call('该下载源不可用（$error），尝试下一个下载源…');
      }
    }

    if (!downloaded) {
      throw StateError(
        '无法下载 Node.js ${target.version}，所有下载源均不可用。'
        '${lastError == null ? "" : " 最后一个错误：$lastError"}',
      );
    }

    String staging = p.join(nodeRoot, '.staging-${_newGuid()}');
    Directory(staging).createSync(recursive: true);
    try {
      progress?.call('正在解压 Node.js…');
      await extractFileToDisk(zipPath, staging, throwOnError: true);

      String? nodeExe;
      await for (final FileSystemEntity entity
          in Directory(staging).list(recursive: true, followLinks: false)) {
        if (entity is File && p.basename(entity.path) == 'node.exe') {
          nodeExe = entity.path;
          break;
        }
      }
      if (nodeExe == null) {
        throw StateError('Node.js 压缩包中未找到 node.exe。');
      }

      final String sourceDir = p.dirname(nodeExe);
      final String tempTarget = '$targetDir.tmp-${_newGuid()}';
      if (_fullPath(sourceDir).toLowerCase() == _fullPath(staging).toLowerCase()) {
        Directory(staging).renameSync(tempTarget);
        staging = '';
      } else {
        Directory(sourceDir).renameSync(tempTarget);
      }

      if (Directory(targetDir).existsSync()) {
        Directory(targetDir).deleteSync(recursive: true);
      }

      Directory(tempTarget).renameSync(targetDir);
      progress?.call('Node.js 已解压到：$targetDir');
      return p.join(targetDir, 'node.exe');
    } finally {
      if (staging.isNotEmpty && Directory(staging).existsSync()) {
        try {
          Directory(staging).deleteSync(recursive: true);
        } catch (_) {
          // Cleanup is best effort.
        }
      }

      try {
        final File zip = File(zipPath);
        if (zip.existsSync()) {
          zip.deleteSync();
        }
      } catch (_) {
        // Cleanup is best effort.
      }
    }
  }

  static Future<String> _ensurePnpm(
    String nodeExe,
    String runtimeRoot,
    void Function(String message)? progress,
  ) async {
    final String toolsDir = p.join(runtimeRoot, 'tools');
    final String managed =
        p.join(toolsDir, 'node_modules', '.bin', 'pnpm.cmd');
    if (File(managed).existsSync()) {
      return managed;
    }

    final String? systemPnpm =
        _findInPath('pnpm.cmd') ?? _findInPath('pnpm');
    if (systemPnpm != null) {
      progress?.call('使用已安装的 pnpm：$systemPnpm');
      return systemPnpm;
    }

    progress?.call('未找到 pnpm，正在安装 pnpm 到托管运行时…');
    final http.Client client = _createHttpClient(const Duration(seconds: 60));
    String version;
    try {
      version = await _fetchPnpmVersion(client);
    } finally {
      client.close();
    }

    Directory(toolsDir).createSync(recursive: true);
    await _runNpm(
      nodeExe,
      toolsDir,
      <String>[
        'install',
        '--prefix',
        toolsDir,
        '--no-audit',
        '--no-fund',
        '--loglevel=error',
        'pnpm@$version',
      ],
      progress,
      '安装 pnpm',
      timeoutMinutes: 20,
    );

    if (File(managed).existsSync()) {
      return managed;
    }

    final String fallback =
        p.join(toolsDir, 'node_modules', 'pnpm', 'bin', 'pnpm.cmd');
    if (File(fallback).existsSync()) {
      return fallback;
    }

    throw StateError('pnpm 安装完成但未找到可执行文件：$managed');
  }

  static Future<String> _resolvePnpmForPlugin(
    String nodeExe,
    String runtimeRoot,
    void Function(String message)? progress,
  ) async {
    final String managed = p.join(
      runtimeRoot,
      'tools',
      'node_modules',
      '.bin',
      'pnpm.cmd',
    );
    if (File(managed).existsSync()) {
      return managed;
    }

    final String? systemPnpm =
        _findInPath('pnpm.cmd') ?? _findInPath('pnpm');
    if (systemPnpm != null) {
      progress?.call('使用已安装的 pnpm：$systemPnpm');
      return systemPnpm;
    }

    return _ensurePnpm(nodeExe, runtimeRoot, progress);
  }

  static Future<String> _fetchPnpmVersion(http.Client client) async {
    final String json =
        await _getString(client, 'https://registry.npmjs.org/pnpm/latest');
    final Object? decoded = jsonDecode(json);
    if (decoded is! Map) {
      throw StateError('npm registry 未返回 pnpm 的版本号。');
    }
    final Object? element = decoded['version'];
    final String version = element is String ? element : '';
    if (version.trim().isEmpty) {
      throw StateError('npm registry 未返回 pnpm 的版本号。');
    }
    return version;
  }

  static Future<void> _installMarketWith(
    String nodeExe,
    String dshBin,
    String workingDirectory,
    String pnpmBinDir,
    DshConfig config,
    void Function(String message)? progress,
  ) async {
    final String profile = getProfileName(config);
    final String dshHome = getDshHome(config);
    final String nodeDir = p.dirname(nodeExe);
    final String pathPrefix = '$nodeDir;$pnpmBinDir';

    progress?.call('正在安装 DSH 插件市场 $marketPackage（profile：$profile）…');
    await _runProcess(
      nodeExe,
      <String>[dshBin, 'plugin', '--profile', profile, 'add', marketPackage],
      workingDirectory,
      pathPrefix,
      dshHome,
      progress,
      '安装插件市场 dshmarket',
      timeoutMinutes: 30,
    );
    progress?.call('DSH 插件市场 $marketPackage 安装完成。');
  }

  static String? _readInstalledVersion(String packageJsonPath) {
    try {
      final File file = File(packageJsonPath);
      if (!file.existsSync()) {
        return null;
      }
      final Object? decoded = jsonDecode(file.readAsStringSync());
      if (decoded is! Map) {
        return null;
      }
      final Object? element = decoded['version'];
      return element is String ? element : null;
    } catch (_) {
      return null;
    }
  }

  static Future<String?> _getNodeVersion(String nodeExe) async {
    try {
      final Process process = await Process.start(
        nodeExe,
        <String>['--version'],
        runInShell: false,
      );
      final Future<String> out = process.stdout
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 10));
      final Future<String> err = process.stderr
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 10));
      final int code = await process.exitCode.timeout(
        const Duration(seconds: 10),
        onTimeout: () async {
          _killTree(process.pid);
          return -1;
        },
      );
      final String output = (await out).trim();
      await err;
      return code == 0 && output.isNotEmpty ? output : null;
    } catch (_) {
      return null;
    }
  }

  // ---------------------------------------------------------------------
  // Locating an already installed DSH (for plugin-only installation)
  // ---------------------------------------------------------------------

  static _DshCommandTarget _resolveDshCommand(DshConfig config) {
    final String configuredScript = config.dshScriptPath.trim();
    if (configuredScript.isNotEmpty) {
      String script = configuredScript;
      if (!p.isAbsolute(script)) {
        script = _fullPath(script);
      }

      if (!File(script).existsSync()) {
        throw FileSystemException('配置的 DSH 脚本不存在：$script', script);
      }

      return _buildTargetForScript(script, config);
    }

    final String? shim = _findInPath('dsh.cmd') ?? _findInPath('dsh.bat');
    if (shim != null) {
      final String prefix = p.dirname(shim);
      final String js = p.join(
        prefix,
        'node_modules',
        '@deepseek-ai',
        'dsh',
        'lib',
        'bin.js',
      );
      if (File(js).existsSync()) {
        final String localNode = p.join(prefix, 'node.exe');
        return _buildJavaScriptTarget(
          js,
          config,
          File(localNode).existsSync() ? localNode : null,
        );
      }

      final String node = _resolveNodeExe(config.nodePath, null);
      return _DshCommandTarget(
        fileName: Platform.environment['ComSpec'] ?? 'cmd.exe',
        shimPath: shim,
        nodeExe: node,
        display: shim,
      );
    }

    final String? exe = _findInPath('dsh.exe');
    if (exe != null) {
      final String node = _resolveNodeExe(config.nodePath, null);
      return _DshCommandTarget(
        fileName: exe,
        nodeExe: node,
        display: exe,
      );
    }

    final String npmPrefix = p.join(_applicationData, 'npm');
    final String npmJs = p.join(
      npmPrefix,
      'node_modules',
      '@deepseek-ai',
      'dsh',
      'lib',
      'bin.js',
    );
    if (File(npmJs).existsSync()) {
      final String localNode = p.join(npmPrefix, 'node.exe');
      return _buildJavaScriptTarget(
        npmJs,
        config,
        File(localNode).existsSync() ? localNode : null,
      );
    }

    final String? ps1 = _findInPath('dsh.ps1');
    if (ps1 != null) {
      return _buildTargetForScript(ps1, config);
    }

    throw FileSystemException(
      '未找到 DSH。请先使用“一键部署 DSH”，或在 dsh-control.json 中配置 DshScriptPath。',
    );
  }

  static _DshCommandTarget _buildTargetForScript(
    String script,
    DshConfig config,
  ) {
    final String extension = p.extension(script).toLowerCase();
    switch (extension) {
      case '.js':
      case '.mjs':
      case '.cjs':
        return _buildJavaScriptTarget(script, config, null);
      case '.cmd':
      case '.bat':
        return _DshCommandTarget(
          fileName: Platform.environment['ComSpec'] ?? 'cmd.exe',
          shimPath: script,
          nodeExe: _resolveNodeExe(config.nodePath, null),
          display: script,
        );
      case '.ps1':
        return _DshCommandTarget(
          fileName: _findInPath('powershell.exe') ?? 'powershell.exe',
          prefixArguments: <String>[
            '-NoLogo',
            '-NoProfile',
            '-ExecutionPolicy',
            'Bypass',
            '-File',
            script,
          ],
          nodeExe: _resolveNodeExe(config.nodePath, null),
          display: script,
        );
      default:
        return _DshCommandTarget(
          fileName: script,
          nodeExe: _resolveNodeExe(config.nodePath, null),
          display: script,
        );
    }
  }

  static _DshCommandTarget _buildJavaScriptTarget(
    String script,
    DshConfig config,
    String? localNode,
  ) {
    final String node = _resolveNodeExe(config.nodePath, localNode);
    return _DshCommandTarget(
      fileName: node,
      prefixArguments: <String>[script],
      scriptPath: script,
      nodeExe: node,
      display: '${_quote(node)} ${_quote(script)}',
    );
  }

  static String _resolveNodeExe(
    String? configuredNodePath,
    String? localNode,
  ) {
    if (configuredNodePath != null && configuredNodePath.trim().isNotEmpty) {
      final String configured = configuredNodePath.trim();
      if (File(configured).existsSync()) {
        return _fullPath(configured);
      }
      throw FileSystemException('配置的 Node 路径不存在：$configured', configured);
    }

    if (localNode != null &&
        localNode.trim().isNotEmpty &&
        File(localNode).existsSync()) {
      return _fullPath(localNode);
    }

    final String? found = _findInPath('node.exe') ?? _findInPath('node');
    if (found != null) {
      return found;
    }
    throw FileSystemException(
      '未找到 node.exe。请先使用“一键部署 DSH”，或安装 Node.js 并在 dsh-control.json 中填写 NodePath。',
    );
  }

  static String? _findInPath(String fileName) {
    final String? path = Platform.environment['PATH'] ??
        Platform.environment['Path'] ??
        Platform.environment['path'];
    if (path == null || path.isEmpty) {
      return null;
    }

    for (final String rawDirectory in path.split(';')) {
      String directory = rawDirectory.trim();
      while (directory.startsWith('"')) {
        directory = directory.substring(1);
      }
      while (directory.endsWith('"')) {
        directory = directory.substring(0, directory.length - 1);
      }
      if (directory.isEmpty) {
        continue;
      }

      try {
        final String candidate = p.join(directory, fileName);
        if (File(candidate).existsSync()) {
          return _fullPath(candidate);
        }
      } catch (_) {
        // Ignore malformed PATH entries.
      }
    }

    return null;
  }

  // ---------------------------------------------------------------------
  // Process, network and file helpers
  // ---------------------------------------------------------------------

  static http.Client _createHttpClient(Duration timeout) {
    final http.Client client = http.Client();
    return _TimeoutClient(client, timeout);
  }

  static Future<String> _getString(http.Client client, String url) async {
    final http.Response response = await client.get(Uri.parse(url));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError(
        '请求 $url 失败：HTTP ${response.statusCode} ${response.reasonPhrase ?? ""}',
      );
    }
    return utf8.decode(response.bodyBytes);
  }

  static Future<void> _downloadFile(
    http.Client client,
    String url,
    String destination,
    void Function(String message)? progress,
    String label,
  ) async {
    final http.StreamedResponse response =
        await client.send(http.Request('GET', Uri.parse(url)));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError(
        '下载 $label 失败：HTTP ${response.statusCode} ${response.reasonPhrase ?? ""}',
      );
    }

    final int total = response.contentLength ?? -1;
    final IOSink sink = File(destination).openWrite();

    int read = 0;
    int lastReportedBytes = 0;
    int lastPercent = -1;
    try {
      await for (final List<int> chunk in response.stream) {
        sink.add(chunk);
        read += chunk.length;
        final int percent = total > 0 ? (read * 100 ~/ total) : -1;
        final bool reportByPercent =
            percent >= 0 && percent >= lastPercent + 10;
        final bool reportByBytes =
            percent < 0 && read - lastReportedBytes >= 8 * 1024 * 1024;
        if (reportByPercent || reportByBytes) {
          lastPercent = percent;
          lastReportedBytes = read;
          progress?.call(
            '  $label 已下载 ${formatSize(read)}'
            '${total > 0 ? " / ${formatSize(total)}（$percent%）" : ""}',
          );
        }
      }
    } finally {
      await sink.flush();
      await sink.close();
    }

    progress?.call('  $label 下载完成（${formatSize(read)}）。');
  }

  /// Formats a byte count the same way the C# controller does.
  static String formatSize(int bytes) {
    if (bytes < 1024) {
      return '$bytes B';
    }
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024.0 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024.0 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  static Future<void> _runNpm(
    String nodeExe,
    String workingDirectory,
    List<String> npmArguments,
    void Function(String message)? progress,
    String description, {
    required int timeoutMinutes,
  }) async {
    final String nodeDir = p.dirname(nodeExe);
    final String npmCli =
        p.join(nodeDir, 'node_modules', 'npm', 'bin', 'npm-cli.js');
    if (File(npmCli).existsSync()) {
      await _runProcess(
        nodeExe,
        <String>[npmCli, ...npmArguments],
        workingDirectory,
        nodeDir,
        null,
        progress,
        description,
        timeoutMinutes: timeoutMinutes,
      );
      return;
    }

    final String? npmCmd = _findInPath('npm.cmd');
    if (npmCmd == null) {
      throw StateError('未找到 npm（npm-cli.js 与 npm.cmd 均不可用）。');
    }
    final String commandLine = <String>[
      _quote(npmCmd),
      ...npmArguments.map(_quote),
    ].join(' ');
    await _runCmd(
      commandLine,
      workingDirectory,
      nodeDir,
      null,
      progress,
      description,
      timeoutMinutes: timeoutMinutes,
    );
  }

  static Future<void> _runProcess(
    String fileName,
    List<String> args,
    String workingDirectory,
    String? pathPrefix,
    String? dshHome,
    void Function(String message)? progress,
    String description, {
    required int timeoutMinutes,
  }) async {
    final Process process = await _startProcess(
      fileName,
      args,
      workingDirectory,
      pathPrefix,
      dshHome,
    );
    await _runProcessCore(process, progress, description, timeoutMinutes);
  }

  static Future<void> _runCmd(
    String commandLine,
    String workingDirectory,
    String? pathPrefix,
    String? dshHome,
    void Function(String message)? progress,
    String description, {
    required int timeoutMinutes,
  }) async {
    final String comspec = Platform.environment['ComSpec'] ?? 'cmd.exe';
    final Process process = await _startProcess(
      comspec,
      <String>['/d', '/s', '/c', commandLine],
      workingDirectory,
      pathPrefix,
      dshHome,
    );
    await _runProcessCore(process, progress, description, timeoutMinutes);
  }

  static Future<Process> _startProcess(
    String fileName,
    List<String> args,
    String workingDirectory,
    String? pathPrefix,
    String? dshHome,
  ) {
    final Map<String, String> environment =
        Map<String, String>.from(Platform.environment);

    if (pathPrefix != null && pathPrefix.trim().isNotEmpty) {
      final String currentPath = _environmentValue(environment, 'PATH') ?? '';
      String prefix = pathPrefix.trim();
      while (prefix.endsWith(';')) {
        prefix = prefix.substring(0, prefix.length - 1);
      }
      _setEnvironmentValue(environment, 'PATH', '$prefix;$currentPath');
    }

    if (dshHome != null && dshHome.trim().isNotEmpty) {
      _setEnvironmentValue(environment, 'DSH_HOME', dshHome);
    }

    return Process.start(
      fileName,
      args,
      workingDirectory: workingDirectory,
      environment: environment,
      includeParentEnvironment: false,
      runInShell: false,
    );
  }

  static Future<void> _runProcessCore(
    Process process,
    void Function(String message)? progress,
    String description,
    int timeoutMinutes,
  ) async {
    final List<String> tail = <String>[];
    void onLine(String line) {
      if (line.trim().isEmpty) {
        return;
      }
      final String trimmed = _trimRight(line);
      tail.add(trimmed);
      while (tail.length > 60) {
        tail.removeAt(0);
      }
      progress?.call('  $trimmed');
    }

    final Future<void> outDone = process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .forEach(onLine);
    final Future<void> errDone = process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .forEach(onLine);

    int exitCode;
    try {
      exitCode = await process.exitCode
          .timeout(Duration(minutes: timeoutMinutes));
    } on TimeoutException {
      _killTree(process.pid);
      try {
        await Future.wait<void>(<Future<void>>[outDone, errDone])
            .timeout(const Duration(seconds: 5));
      } catch (_) {
        // Best effort.
      }
      throw StateError('$description 已取消或超时。');
    }

    try {
      await Future.wait<void>(<Future<void>>[outDone, errDone]);
    } catch (_) {
      // Stream decoding problems must not mask the exit code.
    }

    if (exitCode != 0) {
      final String detail =
          tail.isNotEmpty ? '\n${tail.join('\n')}' : '';
      throw StateError('$description 失败（退出码 $exitCode）。$detail');
    }
  }

  static void _killTree(int pid) {
    try {
      Process.runSync('taskkill', <String>['/PID', '$pid', '/T', '/F']);
    } catch (_) {
      // Best effort.
    }
  }

  static String _quote(String value) =>
      '"${value.replaceAll('"', r'\"')}"';

  static String _trimRight(String value) {
    int end = value.length;
    while (end > 0 &&
        (value[end - 1] == ' ' ||
            value[end - 1] == '\t' ||
            value[end - 1] == '\r' ||
            value[end - 1] == '\n')) {
      end--;
    }
    return value.substring(0, end);
  }

  static String _trimTrailingSlash(String value) {
    String result = value;
    while (result.endsWith('/')) {
      result = result.substring(0, result.length - 1);
    }
    return result;
  }

  static String _fullPath(String value) => p.normalize(p.absolute(value));

  static String? _environmentValue(Map<String, String> env, String name) {
    for (final MapEntry<String, String> entry in env.entries) {
      if (entry.key.toLowerCase() == name.toLowerCase()) {
        return entry.value;
      }
    }
    return null;
  }

  static void _setEnvironmentValue(
    Map<String, String> env,
    String name,
    String value,
  ) {
    for (final String key in env.keys.toList()) {
      if (key.toLowerCase() == name.toLowerCase()) {
        env[key] = value;
        return;
      }
    }
    env[name] = value;
  }

  static String get _localApplicationData {
    final String? local = Platform.environment['LOCALAPPDATA'];
    if (local != null && local.isNotEmpty) {
      return local;
    }
    return p.join(DshConfig.userProfile, 'AppData', 'Local');
  }

  static String get _applicationData {
    final String? roaming = Platform.environment['APPDATA'];
    if (roaming != null && roaming.isNotEmpty) {
      return roaming;
    }
    return p.join(DshConfig.userProfile, 'AppData', 'Roaming');
  }

  static String _newGuid() {
    final Random random = Random();
    final StringBuffer buffer = StringBuffer();
    for (int i = 0; i < 32; i++) {
      buffer.write(random.nextInt(16).toRadixString(16));
    }
    return buffer.toString();
  }

  static String _sanitizeProfile(String? value) {
    final String profile = (value ?? '').trim();
    if (!_isSafeSegment(profile)) {
      return 'web';
    }
    return profile;
  }

  static bool _isSafeSegment(String value) {
    if (value.trim().isEmpty || value == '.' || value == '..') {
      return false;
    }
    if (value.contains('/') || value.contains(r'\') || value.contains(':')) {
      return false;
    }
    if (value.contains('<') ||
        value.contains('>') ||
        value.contains('"') ||
        value.contains('|') ||
        value.contains('?') ||
        value.contains('*')) {
      return false;
    }
    for (int code = 0; code < 0x20; code++) {
      if (value.contains(String.fromCharCode(code))) {
        return false;
      }
    }
    return true;
  }

  // ---------------------------------------------------------------------
  // Minimal semver range support for Node engines fields
  // ---------------------------------------------------------------------

  static final RegExp _comparatorRegex = RegExp(
    r'^(>=|<=|>|<|=|\^|~)?v?(\d+)(?:\.(\d+|x|X|\*))?(?:\.(\d+|x|X|\*))?$',
  );

  static bool _matchesComparator(SemVer version, String token) {
    final RegExpMatch? match = _comparatorRegex.firstMatch(token);
    if (match == null) {
      return false;
    }

    final String op = match.group(1) ?? '';
    final int major = int.parse(match.group(2)!);
    final String? minorGroup = match.group(3);
    final String? patchGroup = match.group(4);
    final bool minorWildcard =
        minorGroup == null || _isWildcard(minorGroup);
    final bool patchWildcard =
        patchGroup == null || _isWildcard(patchGroup);
    final int minor = minorWildcard ? 0 : int.parse(minorGroup);
    final int patch = patchWildcard ? 0 : int.parse(patchGroup);
    final SemVer baseVersion = SemVer(major, minor, patch);
    final int comparison = version.compareTo(baseVersion);

    switch (op) {
      case '>=':
        return comparison >= 0;
      case '>':
        return comparison > 0;
      case '<=':
        return comparison <= 0;
      case '<':
        return comparison < 0;
      case '=':
      case '':
        if (minorWildcard) {
          return version.major == major;
        }
        if (patchWildcard) {
          return version.major == major && version.minor == minor;
        }
        return comparison == 0;
      case '^':
        if (comparison < 0) {
          return false;
        }
        if (major > 0) {
          return version < SemVer(major + 1, 0, 0);
        }
        if (minor > 0) {
          return version < SemVer(0, minor + 1, 0);
        }
        return version < SemVer(0, 0, patch + 1);
      case '~':
        return comparison >= 0 && version < SemVer(major, minor + 1, 0);
      default:
        return false;
    }
  }

  static bool _isWildcard(String value) =>
      value == 'x' || value == 'X' || value == '*';
}

class _DshPackageInfo {
  const _DshPackageInfo(this.version, this.nodeRange);

  final String version;
  final String? nodeRange;
}

class _NodeTarget {
  const _NodeTarget(this.version, this.isLts);

  final String version;
  final bool isLts;
}

class _DshCommandTarget {
  const _DshCommandTarget({
    required this.fileName,
    this.prefixArguments = const <String>[],
    this.shimPath,
    this.scriptPath,
    required this.nodeExe,
    required this.display,
  });

  final String fileName;
  final List<String> prefixArguments;
  final String? shimPath;
  final String? scriptPath;
  final String nodeExe;
  final String display;
}

/// Wraps an [http.Client] so every request has a hard timeout.
class _TimeoutClient extends http.BaseClient {
  _TimeoutClient(this._inner, this._timeout);

  final http.Client _inner;
  final Duration _timeout;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      _inner.send(request).timeout(_timeout);

  @override
  void close() => _inner.close();
}
