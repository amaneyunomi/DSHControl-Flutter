import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;

import '../models/dsh_config.dart';

/// Mirrors the C# `InvalidDataException` used by ConfigTransfer for every
/// rejected package.
class ConfigTransferException implements Exception {
  ConfigTransferException(this.message, [this.cause]);

  final String message;
  final Object? cause;

  @override
  String toString() => message;
}

/// Mirrors the C# `DirectoryNotFoundException` thrown when the profile
/// directory is missing during export.
class ProfileDirectoryNotFoundException implements Exception {
  ProfileDirectoryNotFoundException(this.message);

  final String message;

  @override
  String toString() => message;
}

class ConfigExportOptions {
  /// Include profiles\<profile>\node_modules so plugins can be restored offline.
  bool includePlugins = true;

  /// Include the controller's dsh-control.json in the package.
  bool includeControllerConfig = true;
}

class ConfigExportResult {
  ConfigExportResult({
    required this.path,
    required this.bytes,
    required this.fileCount,
    required this.includesPlugins,
    required this.includesControllerConfig,
    required this.profile,
    List<String>? warnings,
  }) : warnings = warnings ?? <String>[];

  final String path;
  final int bytes;
  final int fileCount;
  final bool includesPlugins;
  final bool includesControllerConfig;
  final String profile;
  final List<String> warnings;
}

class ConfigImportPlan {
  ConfigImportPlan({
    required this.archivePath,
    required this.profile,
    required this.includesPlugins,
    required this.includesControllerConfig,
    required this.layout,
    required this.dshHome,
    required this.exportedAt,
    required this.dshVersion,
    required this.pluginCount,
    required this.fileCount,
    required this.entryCount,
    required this.uncompressedBytes,
  });

  final String archivePath;
  final String profile;
  final bool includesPlugins;
  final bool includesControllerConfig;
  final String layout;

  /// DSH home the package will target; null when the package has no controller config.
  final String? dshHome;
  final String? exportedAt;
  final String? dshVersion;
  final int pluginCount;
  final int fileCount;
  final int entryCount;
  final int uncompressedBytes;
}

class ConfigImportResult {
  ConfigImportResult({
    required this.archivePath,
    required this.profile,
    required this.dshHome,
    required this.restoredPlugins,
    required this.controllerConfigApplied,
    required this.backupPath,
    required this.filesRestored,
    List<String>? warnings,
  }) : warnings = warnings ?? <String>[];

  final String archivePath;
  final String profile;
  final String dshHome;
  final bool restoredPlugins;
  final bool controllerConfigApplied;
  final String? backupPath;
  final int filesRestored;
  final List<String> warnings;
}

/// Exports and imports the DSH configuration as a portable .zip package.
/// Only configuration files are handled; sessions, attachments and secret files
/// (.env, .credentials.yaml, openai-gateway/api-key) are never exported or imported.
class ConfigTransfer {
  static const int maxEntries = 250000;
  static const int maxUncompressedBytes = 8 * 1024 * 1024 * 1024;

  static const List<String> _profileConfigFiles = <String>[
    'package.json',
    'cordis.yml',
    'cordis.patch.yml',
    'pnpm-workspace.yaml',
    'pnpm-lock.yaml',
  ];

  static const List<String> _pluginConfigFiles = <String>[
    'dsh-pet/main-config.jsonc',
    'our-free-model/settings.json',
    'dsh-windows-mcp.settings.json',
    'dsh-windows-mcp.versions.json',
    'storages/ssh_ops_settings.json',
    'storages/workspace.json',
  ];

  static const List<String> _pluginConfigDirectories = <String>[
    'dsh-ssh-workspace',
  ];

  static const Set<String> _ignoredProfileFiles = <String>{
    'composed-config.yml',
    'dump-config.stderr.log',
  };

  static const Set<String> _sensitiveDshHomePaths = <String>{
    '.env',
    '.credentials.yaml',
    'openai-gateway/api-key',
  };

  static const Set<String> _knownTopLevelDirectories = <String>{
    'profile',
    'home',
    'plugin-configs',
    'secrets',
  };

  static final Random _random = Random();

  /// Returns the DSH home directory used by the given controller configuration.
  ///
  /// [dshHomeOverride] replaces the `DSH_HOME` environment variable, which
  /// cannot be mutated from Dart at runtime.
  static String getDshHome(DshConfig config, {String? dshHomeOverride}) {
    final String configured = config.dshHome.trim();
    if (configured.isNotEmpty) {
      return _fullPath(configured);
    }

    final String env = (dshHomeOverride ?? Platform.environment['DSH_HOME'] ?? '').trim();
    if (env.isNotEmpty) {
      return _fullPath(env);
    }

    return p.join(DshConfig.userProfile, '.dsh');
  }

  /// Best-effort profile name from DshArgs (`--profile <name>`, `--profile=<name>`,
  /// or the first positional argument).
  static String getProfileName(DshConfig config) {
    final List<String> args = config.dshArgs;
    for (int i = 0; i < args.length; i++) {
      final String arg = args[i];
      if (_equalsIgnoreCase(arg, '--profile') && i + 1 < args.length) {
        return _sanitizeProfile(args[i + 1]);
      }
      if (_startsWithIgnoreCase(arg, '--profile=')) {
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

  static String getBackupDirectory() {
    final String localAppData =
        Platform.environment['LOCALAPPDATA'] ?? DshConfig.userProfile;
    return p.join(localAppData, 'DshControl', 'backups');
  }

  static Future<ConfigExportResult> export(
    DshConfig config,
    String configPath,
    String archivePath,
    ConfigExportOptions options, {
    void Function(String message)? progress,
    String? dshHomeOverride,
  }) {
    return _exportCore(
      config,
      configPath,
      archivePath,
      options,
      requireProfileDirectory: true,
      progress: progress,
      dshHomeOverride: dshHomeOverride,
    );
  }

  /// Reads the package metadata without modifying any files.
  static Future<ConfigImportPlan> inspect(
    String archivePath, {
    String fallbackProfile = 'web',
    String? dshHomeOverride,
  }) async {
    final String fullPath = _fullPath(archivePath);
    final _OpenedArchive opened = _openArchive(fullPath);
    try {
      final _ArchiveAnalysis analysis = _analyzeArchive(
        opened.archive,
        fallbackProfile,
        readControllerConfig: true,
        dshHomeOverride: dshHomeOverride,
      );
      return analysis.toPlan(fullPath);
    } finally {
      opened.close();
    }
  }

  /// Imports a configuration package. The current configuration is backed up to
  /// [backupDirectory] before any file is overwritten.
  static Future<ConfigImportResult> import(
    DshConfig config,
    String configPath,
    String archivePath,
    String backupDirectory, {
    void Function(String message)? progress,
    String? dshHomeOverride,
  }) async {
    final String fullPath = _fullPath(archivePath);
    final _OpenedArchive opened = _openArchive(fullPath);

    try {
      progress?.call('正在校验配置包…');
      final _ArchiveAnalysis analysis = _analyzeArchive(
        opened.archive,
        getProfileName(config),
        readControllerConfig: true,
        dshHomeOverride: dshHomeOverride,
      );
      final List<String> warnings = <String>[];

      final DshConfig targetConfig =
          analysis.importedController ?? _cloneConfig(config);
      final String targetHome =
          getDshHome(targetConfig, dshHomeOverride: dshHomeOverride);
      final String profile = analysis.profile;
      final String targetProfileDir = p.join(targetHome, 'profiles', profile);

      if (analysis.importedController == null &&
          !_equalsIgnoreCase(profile, getProfileName(config))) {
        throw ConfigTransferException(
          '配置包的 profile 为 "$profile"，与当前控制器使用的 profile "${getProfileName(config)}" 不一致。'
          '请先调整 dsh-control.json 的 DshArgs，或使用包含控制器配置的配置包。',
        );
      }

      if (analysis.importedController != null) {
        final String configuredProfile =
            getProfileName(analysis.importedController!);
        if (!_equalsIgnoreCase(configuredProfile, profile)) {
          warnings.add(
            '控制器配置使用的 profile 为 "$configuredProfile"，与配置包中的 profile "$profile" 不一致。',
          );
        }
      }

      if (!analysis.includesPlugins) {
        warnings.add(
          '配置包不含插件文件（node_modules），已安装的插件目录保持不变；如插件清单有变化，请在导入后重新安装插件。',
        );
      }

      // Back up before changing anything on disk. A fresh machine without a
      // profile directory is fine: the backup then contains only the controller config.
      String? backupPath;
      if (backupDirectory.trim().isNotEmpty) {
        progress?.call('正在备份当前配置…');
        Directory(backupDirectory).createSync(recursive: true);
        backupPath = _makeUniquePath(
          p.join(backupDirectory, 'pre-import-${_timestamp()}.zip'),
        );
        final ConfigExportOptions backupOptions = ConfigExportOptions()
          ..includePlugins = false
          ..includeControllerConfig = true;
        await _exportCore(
          config,
          configPath,
          backupPath,
          backupOptions,
          requireProfileDirectory: false,
          progress: null,
          dshHomeOverride: dshHomeOverride,
        );
      }

      Directory(targetHome).createSync(recursive: true);
      final String stagingRoot =
          p.join(targetHome, '.dshcontrol-import-${_guid()}');
      Directory(stagingRoot).createSync(recursive: true);
      final String stagingProfile = p.join(stagingRoot, 'profile');
      final String stagingHome = p.join(stagingRoot, 'home');
      final String stagingPluginConfigs = p.join(stagingRoot, 'plugin-configs');

      try {
        // 1. Extract into a staging directory first, so path/zip errors do not
        // touch live files.
        final int totalFiles =
            analysis.entries.where((_PlannedEntry e) => !e.isDirectory).length;
        int extractedFiles = 0;
        int processedEntries = 0;
        for (final _PlannedEntry item in analysis.entries) {
          processedEntries++;

          String dest;
          switch (item.kind) {
            case _EntryKind.profile:
              dest = _safeCombine(stagingProfile, item.relativePath);
              break;
            case _EntryKind.homeSettings:
              dest = _safeCombine(stagingHome, 'settings.yaml');
              break;
            case _EntryKind.pluginConfig:
              dest = _safeCombine(stagingPluginConfigs, item.relativePath);
              break;
          }

          if (item.isDirectory) {
            Directory(dest).createSync(recursive: true);
          } else {
            Directory(p.dirname(dest)).createSync(recursive: true);
            final Uint8List bytes = item.entry.content;
            await File(dest).writeAsBytes(bytes, flush: true);
            extractedFiles++;
          }

          if (totalFiles > 0 &&
              (processedEntries % 500 == 0 || extractedFiles == totalFiles)) {
            progress?.call('正在解压：$extractedFiles / $totalFiles 个文件…');
          }
        }

        progress?.call('正在应用配置…');

        // 2. Apply the profile configuration and installed plugins.
        bool restoredPlugins = false;
        if (Directory(stagingProfile).existsSync()) {
          Directory(targetProfileDir).createSync(recursive: true);
          _copyDirectory(stagingProfile, targetProfileDir,
              (String relative) => !_isTopLevelNodeModules(relative));

          final String stagedNodeModules = p.join(stagingProfile, 'node_modules');
          if (Directory(stagedNodeModules).existsSync()) {
            final String targetNodeModules = p.join(targetProfileDir, 'node_modules');
            final String oldNodeModules =
                '$targetNodeModules.dshcontrol-old-${_guid().substring(0, 8)}';
            bool movedOld = false;
            try {
              if (Directory(targetNodeModules).existsSync()) {
                Directory(targetNodeModules).renameSync(oldNodeModules);
                movedOld = true;
              }
              Directory(stagedNodeModules).renameSync(targetNodeModules);
              restoredPlugins = true;
            } catch (_) {
              if (movedOld &&
                  !Directory(targetNodeModules).existsSync() &&
                  Directory(oldNodeModules).existsSync()) {
                try {
                  Directory(oldNodeModules).renameSync(targetNodeModules);
                } catch (_) {
                  // Best effort; the original error is more important.
                }
              }
              rethrow;
            }

            if (movedOld) {
              progress?.call('正在清理旧插件文件…');
              try {
                Directory(oldNodeModules).deleteSync(recursive: true);
              } catch (ex) {
                warnings.add(
                  '旧插件目录未能删除，可稍后手动清理：$oldNodeModules（${_errorMessage(ex)}）',
                );
              }
            }
          }
        }

        // 3. Global settings and plugin-owned configuration files.
        final String stagedSettings = p.join(stagingHome, 'settings.yaml');
        if (File(stagedSettings).existsSync()) {
          File(stagedSettings).copySync(p.join(targetHome, 'settings.yaml'));
        }

        if (Directory(stagingPluginConfigs).existsSync()) {
          _copyDirectory(stagingPluginConfigs, targetHome, (_) => true);
        }

        // 4. Apply the controller configuration last, once all DSH files are in place.
        bool controllerApplied = false;
        if (analysis.importedController != null) {
          config.copyFrom(analysis.importedController!);
          config.save(configPath);
          controllerApplied = true;
        }

        progress?.call('导入完成。');
        return ConfigImportResult(
          archivePath: fullPath,
          profile: profile,
          dshHome: targetHome,
          restoredPlugins: restoredPlugins,
          controllerConfigApplied: controllerApplied,
          backupPath: backupPath,
          filesRestored: extractedFiles,
          warnings: warnings,
        );
      } finally {
        _tryDeleteDirectory(stagingRoot);
      }
    } finally {
      opened.close();
    }
  }

  // ---------------------------------------------------------------------------
  // Export
  // ---------------------------------------------------------------------------

  static Future<ConfigExportResult> _exportCore(
    DshConfig config,
    String configPath,
    String zipPath,
    ConfigExportOptions options, {
    required bool requireProfileDirectory,
    void Function(String message)? progress,
    String? dshHomeOverride,
  }) async {
    final String fullZipPath = _fullPath(zipPath);
    final String directory = p.dirname(fullZipPath);
    if (directory.isNotEmpty) {
      Directory(directory).createSync(recursive: true);
    }

    final String dshHome = getDshHome(config, dshHomeOverride: dshHomeOverride);
    final String profile = getProfileName(config);
    final String profileDir = p.join(dshHome, 'profiles', profile);
    final bool profileExists = Directory(profileDir).existsSync();
    if (!profileExists && requireProfileDirectory) {
      throw ProfileDirectoryNotFoundException(
        '未找到 DSH profile 配置目录：$profileDir。请确认 DSH 已初始化，并检查 dsh-control.json 的 DshArgs 与 DshHome。',
      );
    }

    progress?.call('正在扫描配置…');
    final List<String> warnings = <String>[];
    final List<_ZipItem> items = <_ZipItem>[];

    if (profileExists) {
      for (final String file in _profileConfigFiles) {
        final String source = p.join(profileDir, file);
        if (File(source).existsSync()) {
          items.add(_ZipItem(source, 'profile/$profile/$file', large: false));
        }
      }
    }

    final String nodeModulesDir = p.join(profileDir, 'node_modules');
    final bool includesPlugins =
        options.includePlugins && Directory(nodeModulesDir).existsSync();
    if (includesPlugins) {
      for (final String file in _enumerateFilesSafely(nodeModulesDir)) {
        final String relative = _toPosix(p.relative(file, from: nodeModulesDir));
        items.add(_ZipItem(
          file,
          'profile/$profile/node_modules/$relative',
          large: true,
        ));
      }
    } else if (options.includePlugins) {
      warnings.add('未找到已安装插件目录（$nodeModulesDir），配置包仅包含配置文件。');
    }

    final String settingsPath = p.join(dshHome, 'settings.yaml');
    if (File(settingsPath).existsSync()) {
      items.add(_ZipItem(settingsPath, 'home/settings.yaml', large: false));
    }

    for (final String relative in _pluginConfigFiles) {
      final String source = p.joinAll(p.posix.split(relative));
      final String resolved = p.join(dshHome, source);
      if (File(resolved).existsSync()) {
        items.add(_ZipItem(resolved, 'plugin-configs/$relative', large: false));
      }
    }

    final String storagesDir = p.join(dshHome, 'storages');
    if (Directory(storagesDir).existsSync()) {
      final List<FileSystemEntity> storageEntries =
          Directory(storagesDir).listSync(followLinks: false);
      for (final FileSystemEntity entity in storageEntries) {
        if (entity is! File) {
          continue;
        }
        final String name = p.basename(entity.path);
        if (name.startsWith('cua_permissions_') && name.endsWith('.json')) {
          items.add(_ZipItem(
            entity.path,
            'plugin-configs/storages/$name',
            large: false,
          ));
        }
      }
    }

    final List<String> emptyDirectories = <String>[];
    for (final String relativeDir in _pluginConfigDirectories) {
      final String sourceDir = p.join(dshHome, relativeDir);
      if (!Directory(sourceDir).existsSync()) {
        continue;
      }

      bool any = false;
      for (final String file in _enumerateFilesSafely(sourceDir)) {
        any = true;
        final String relative = _toPosix(p.relative(file, from: sourceDir));
        items.add(_ZipItem(
          file,
          'plugin-configs/$relativeDir/$relative',
          large: false,
        ));
      }
      if (!any) {
        emptyDirectories.add('plugin-configs/$relativeDir');
      }
    }

    final bool includesController =
        options.includeControllerConfig && File(configPath).existsSync();
    if (options.includeControllerConfig && !includesController) {
      warnings.add('未找到控制器配置文件：$configPath');
    }

    final List<_PluginManifestEntry> plugins =
        profileExists ? _readPlugins(profileDir) : <_PluginManifestEntry>[];
    final int fileCount = items.length + (includesController ? 1 : 0) + 2;
    final String manifestJson = _buildManifest(
      profile: profile,
      dshVersion: _tryGetDshVersion(config),
      includesPlugins: includesPlugins,
      includesController: includesController,
      fileCount: fileCount,
      plugins: plugins,
    );

    final String tempPath = '$fullZipPath.tmp-${_guid()}';
    try {
      final ZipFileEncoder encoder = ZipFileEncoder();
      encoder.create(tempPath, level: DeflateLevel.defaultCompression);

      encoder.addArchiveFile(
        ArchiveFile.string('manifest.json', manifestJson)
          ..lastModTime = _nowSeconds(),
      );
      encoder.addArchiveFile(
        ArchiveFile.string(
          'README.txt',
          _buildReadme(profile, includesPlugins, includesController),
        )..lastModTime = _nowSeconds(),
      );

      int written = 0;
      final int total = items.length + (includesController ? 1 : 0);
      if (includesController) {
        await encoder.addFile(
          File(configPath),
          'dsh-control.json',
          DeflateLevel.defaultCompression,
        );
        written++;
        _reportExportProgress(progress, written, total);
      }

      for (final _ZipItem item in items) {
        await encoder.addFile(
          File(item.sourcePath),
          item.entryName,
          item.large ? DeflateLevel.bestSpeed : DeflateLevel.defaultCompression,
        );
        written++;
        _reportExportProgress(progress, written, total);
      }

      for (final String name in emptyDirectories) {
        encoder.addArchiveFile(
          ArchiveFile.directory(name)..lastModTime = _nowSeconds(),
        );
      }

      await encoder.close();

      final File target = File(fullZipPath);
      if (target.existsSync()) {
        target.deleteSync();
      }
      File(tempPath).renameSync(fullZipPath);
      progress?.call('导出完成。');

      return ConfigExportResult(
        path: fullZipPath,
        bytes: File(fullZipPath).lengthSync(),
        fileCount: fileCount,
        includesPlugins: includesPlugins,
        includesControllerConfig: includesController,
        profile: profile,
        warnings: warnings,
      );
    } catch (_) {
      try {
        final File temp = File(tempPath);
        if (temp.existsSync()) {
          temp.deleteSync();
        }
      } catch (_) {
        // Preserve the original exception.
      }
      rethrow;
    }
  }

  static void _reportExportProgress(
    void Function(String message)? progress,
    int written,
    int total,
  ) {
    if (total > 0 && (written % 500 == 0 || written == total)) {
      progress?.call('正在写入配置包：$written / $total 个文件…');
    }
  }

  static String _buildReadme(
    String profile,
    bool includesPlugins,
    bool includesController,
  ) {
    final StringBuffer sb = StringBuffer();
    sb.writeln('DSH 配置包（由 DSHControl 导出）');
    sb.writeln();
    sb.writeln('Profile：$profile');
    sb.writeln('包含已安装插件文件（node_modules）：${includesPlugins ? "是" : "否"}');
    sb.writeln('包含控制器配置（dsh-control.json）：${includesController ? "是" : "否"}');
    sb.writeln();
    sb.writeln('恢复方法：打开 DSHControl，点击“导入配置…”，选择本 zip 文件。');
    sb.writeln('导入前程序会备份当前配置；DSH 正在运行时，会先停止并在导入完成后重新启动。');
    sb.writeln();
    sb.writeln('包含内容：');
    sb.writeln('  profile/<profile>/         profile 配置（package.json、cordis*.yml、pnpm 配置与锁文件）');
    sb.writeln('  profile/<profile>/node_modules/  已安装插件文件（仅当导出时勾选且存在）');
    sb.writeln('  home/settings.yaml         全局设置');
    sb.writeln('  plugin-configs/            插件各自的配置文件（按 DSH_HOME 下的相对路径存放）');
    sb.writeln('  dsh-control.json           控制器配置（仅当导出时勾选）');
    sb.writeln('  manifest.json              导出清单');
    sb.writeln();
    sb.writeln('不包含：会话记录（sessions/）、附件（attachments/）、缓存/日志，以及密钥文件');
    sb.writeln('（.env、.credentials.yaml、openai-gateway/api-key 等）。迁移到其他机器后需要重新填写密钥。');
    return sb.toString();
  }

  static String _buildManifest({
    required String profile,
    required String? dshVersion,
    required bool includesPlugins,
    required bool includesController,
    required int fileCount,
    required List<_PluginManifestEntry> plugins,
  }) {
    final Map<String, Object?> manifest = <String, Object?>{
      'formatVersion': 1,
      'generator': 'DshControl',
      'exportedAt': DateTime.now().toIso8601String(),
      'profile': profile,
      'dshVersion': ?dshVersion,
      'includesPlugins': includesPlugins,
      'includesControllerConfig': includesController,
      'fileCount': fileCount,
      'pluginCount': plugins.where((_PluginManifestEntry e) => e.source == 'dependency').length,
      'plugins': plugins
          .map((_PluginManifestEntry e) => <String, Object?>{
                'name': e.name,
                if (e.specifier != null) 'specifier': e.specifier,
                if (e.installedVersion != null)
                  'installedVersion': e.installedVersion,
                'enabledInProfile': e.enabledInProfile,
                'source': e.source,
              })
          .toList(),
    };
    return const JsonEncoder.withIndent('  ').convert(manifest);
  }

  // ---------------------------------------------------------------------------
  // Analysis
  // ---------------------------------------------------------------------------

  static _ArchiveAnalysis _analyzeArchive(
    Archive archive,
    String fallbackProfile, {
    required bool readControllerConfig,
    String? dshHomeOverride,
  }) {
    if (archive.length > maxEntries) {
      throw ConfigTransferException(
        '配置包包含过多文件（${archive.length} 个），已拒绝导入。',
      );
    }

    int totalBytes = 0;
    for (final ArchiveFile entry in archive) {
      if (entry.size > 0) {
        totalBytes += entry.size;
        if (totalBytes > maxUncompressedBytes) {
          throw ConfigTransferException('配置包解压后的体积超过 8 GB 限制，已拒绝导入。');
        }
      }
    }

    final Object? manifest = _readManifest(archive);
    String? manifestProfile;
    bool? manifestIncludesPlugins;
    String? exportedAt;
    String? dshVersion;
    int? manifestPluginCount;
    int manifestFormat = 1;

    if (manifest != null) {
      if (manifest is! Map) {
        throw ConfigTransferException('配置包中的 manifest.json 格式无效。');
      }
      final Map<String, dynamic> root = _stringKeyed(manifest);

      final Object? formatElement = _tryGetProperty(root, 'formatVersion');
      if (formatElement is int) {
        manifestFormat = formatElement;
        if (manifestFormat > 1) {
          throw ConfigTransferException(
            '配置包格式版本 $manifestFormat 高于本程序支持的版本（1），请升级 DSHControl。',
          );
        }
      }

      final Object? profileElement = _tryGetProperty(root, 'profile');
      if (profileElement is String) {
        manifestProfile = profileElement;
      } else {
        final Object? dshElement = _tryGetProperty(root, 'dsh');
        if (dshElement is Map) {
          final Map<String, dynamic> dsh = _stringKeyed(dshElement);
          final Object? legacyProfile = _tryGetProperty(dsh, 'profile');
          if (legacyProfile is String) {
            manifestProfile = legacyProfile;
          }
          final Object? legacyVersion = _tryGetProperty(dsh, 'version');
          if (legacyVersion is String) {
            dshVersion = legacyVersion;
          }
        }
      }

      final Object? pluginsElement = _tryGetProperty(root, 'includesPlugins');
      if (pluginsElement is bool) {
        manifestIncludesPlugins = pluginsElement;
      }

      final Object? versionElement = _tryGetProperty(root, 'dshVersion');
      if (versionElement is String) {
        dshVersion = versionElement;
      }

      final Object? exportedElement = _tryGetProperty(root, 'exportedAt');
      if (exportedElement is String) {
        exportedAt = exportedElement;
      }

      final Object? pluginCountElement = _tryGetProperty(root, 'pluginCount');
      if (pluginCountElement is int) {
        manifestPluginCount = pluginCountElement;
      } else {
        final Object? pluginArray = _tryGetProperty(root, 'plugins');
        if (pluginArray is List) {
          manifestPluginCount = pluginArray.length;
        }
      }
    }

    final List<_NormalizedEntry> normalizedEntries = <_NormalizedEntry>[];
    final Set<String> configProfiles = <String>{};
    final Set<String> legacyProfiles = <String>{};

    for (final ArchiveFile entry in archive) {
      final String normalized = _normalizeEntryName(entry.name);
      final bool isDirectory = _isDirectoryEntry(entry);
      normalizedEntries.add(_NormalizedEntry(entry, normalized, isDirectory));

      final List<String> parts = normalized.split('/');
      if (parts.length >= 3 && _equalsIgnoreCase(parts[0], 'profile')) {
        _addIgnoreCase(configProfiles, parts[1]);
      } else if (parts.length >= 2 &&
          !_containsIgnoreCase(_knownTopLevelDirectories, parts[0]) &&
          (_equalsIgnoreCase(parts[1], 'package.json') ||
              _equalsIgnoreCase(parts[1], 'cordis.yml') ||
              _equalsIgnoreCase(parts[1], 'cordis.patch.yml') ||
              _equalsIgnoreCase(parts[1], 'node_modules'))) {
        _addIgnoreCase(legacyProfiles, parts[0]);
      }
    }

    String? manifestProfileSanitized;
    if (manifestProfile != null && manifestProfile.trim().isNotEmpty) {
      if (!_isSafeSegment(manifestProfile)) {
        throw ConfigTransferException('配置包中的 profile 名称无效：$manifestProfile');
      }
      manifestProfileSanitized = manifestProfile;
    }

    String profile;
    if (manifestProfileSanitized != null &&
        (_containsIgnoreCase(configProfiles, manifestProfileSanitized) ||
            _containsIgnoreCase(legacyProfiles, manifestProfileSanitized) ||
            (configProfiles.isEmpty && legacyProfiles.isEmpty))) {
      profile = manifestProfileSanitized;
    } else if (configProfiles.length == 1) {
      profile = configProfiles.first;
    } else if (legacyProfiles.length == 1) {
      profile = legacyProfiles.first;
    } else if (configProfiles.length > 1) {
      throw ConfigTransferException(
        '配置包中包含多个 profile：${configProfiles.join("、")}，无法确定要导入哪一个。',
      );
    } else if (legacyProfiles.length > 1) {
      throw ConfigTransferException(
        '配置包中包含多个 profile 目录：${legacyProfiles.join("、")}，无法确定要导入哪一个。',
      );
    } else if (manifestProfileSanitized != null) {
      profile = manifestProfileSanitized;
    } else {
      profile = _sanitizeProfile(fallbackProfile);
    }

    if (!_isSafeSegment(profile)) {
      throw ConfigTransferException('配置包中的 profile 名称无效：$profile');
    }

    final bool configLayout = normalizedEntries.any(
      (_NormalizedEntry e) =>
          _startsWithIgnoreCase(e.name, 'profile/$profile/'),
    );
    final String layout =
        configLayout || legacyProfiles.isEmpty ? 'config' : 'legacy-profile';

    final List<_PlannedEntry> planned = <_PlannedEntry>[];
    bool hasNodeModules = false;
    bool includesController = false;
    String? profilePackageJsonEntry;

    for (final _NormalizedEntry item in normalizedEntries) {
      final String normalized = item.name;

      if (_equalsIgnoreCase(normalized, 'manifest.json') ||
          _equalsIgnoreCase(normalized, 'README.txt') ||
          _equalsIgnoreCase(normalized, 'README.md') ||
          _equalsIgnoreCase(normalized, 'secrets/README.txt')) {
        continue;
      }

      if (_equalsIgnoreCase(normalized, 'dsh-control.json')) {
        includesController = true;
        continue;
      }

      late _EntryKind kind;
      late String relative;

      if (layout == 'config') {
        final String profilePrefix = 'profile/$profile/';
        if (_startsWithIgnoreCase(normalized, profilePrefix)) {
          relative = normalized.substring(profilePrefix.length);
          if (relative.isEmpty || _isIgnoredProfileRelativePath(relative)) {
            continue;
          }
          kind = _EntryKind.profile;
        } else if (_equalsIgnoreCase(normalized, 'home/settings.yaml')) {
          relative = 'settings.yaml';
          kind = _EntryKind.homeSettings;
        } else if (_startsWithIgnoreCase(normalized, 'plugin-configs/')) {
          relative = normalized.substring('plugin-configs/'.length);
          if (relative.isEmpty || _isSensitiveDshHomePath(relative)) {
            continue;
          }
          kind = _EntryKind.pluginConfig;
        } else {
          continue;
        }
      } else {
        final String legacyPrefix = '$profile/';
        if (_startsWithIgnoreCase(normalized, legacyPrefix)) {
          relative = normalized.substring(legacyPrefix.length);
          if (relative.isEmpty || _isIgnoredProfileRelativePath(relative)) {
            continue;
          }
          kind = _EntryKind.profile;
        } else {
          continue;
        }
      }

      if (kind == _EntryKind.profile) {
        if (_equalsIgnoreCase(relative, 'node_modules') ||
            _startsWithIgnoreCase(relative, 'node_modules/')) {
          hasNodeModules = true;
        }
        if (_equalsIgnoreCase(relative, 'package.json')) {
          profilePackageJsonEntry = normalized;
        }
      }

      planned.add(_PlannedEntry(
        entry: item.entry,
        kind: kind,
        relativePath: relative,
        isDirectory: item.isDirectory,
      ));
    }

    DshConfig? importedController;
    if (readControllerConfig) {
      ArchiveFile? controllerEntry;
      for (final ArchiveFile entry in archive) {
        if (_equalsIgnoreCase(_normalizeEntryName(entry.name), 'dsh-control.json')) {
          controllerEntry = entry;
          break;
        }
      }
      if (controllerEntry != null) {
        try {
          final Uint8List bytes = controllerEntry.content;
          importedController = DshConfig.parse(_decodeText(bytes));
        } catch (ex) {
          throw ConfigTransferException(
            '配置包中的控制器配置（dsh-control.json）无法解析：${_errorMessage(ex)}',
            ex,
          );
        }
      }
    }

    bool includesPlugins = manifestIncludesPlugins ?? hasNodeModules;
    if (!includesPlugins && hasNodeModules) {
      includesPlugins = true;
    }

    int pluginCount = manifestPluginCount ?? 0;
    if (pluginCount == 0 && profilePackageJsonEntry != null) {
      pluginCount = _tryCountDependencies(archive, profilePackageJsonEntry);
    }

    final int fileCount = planned.where((_PlannedEntry e) => !e.isDirectory).length;
    return _ArchiveAnalysis(
      profile: profile,
      layout: layout,
      includesPlugins: includesPlugins,
      includesControllerConfig: includesController,
      exportedAt: exportedAt,
      dshVersion: dshVersion,
      pluginCount: pluginCount,
      fileCount: fileCount,
      entryCount: archive.length,
      uncompressedBytes: totalBytes,
      importedController: importedController,
      dshHome: importedController == null
          ? null
          : getDshHome(importedController, dshHomeOverride: dshHomeOverride),
      entries: planned,
      formatVersion: manifestFormat,
    );
  }

  static _OpenedArchive _openArchive(String path) {
    final File file = File(path);
    if (!file.existsSync()) {
      throw ConfigTransferException('找不到配置包文件。');
    }
    final InputFileStream input = InputFileStream(path);
    try {
      final Archive archive = ZipDecoder().decodeStream(input);
      return _OpenedArchive(archive, input);
    } catch (ex) {
      input.closeSync();
      throw ConfigTransferException(
        '所选文件不是有效的 zip 配置包：${_errorMessage(ex)}',
        ex,
      );
    }
  }

  static Object? _readManifest(Archive archive) {
    ArchiveFile? entry;
    for (final ArchiveFile candidate in archive) {
      if (_equalsIgnoreCase(_normalizeEntryName(candidate.name), 'manifest.json')) {
        entry = candidate;
        break;
      }
    }
    if (entry == null) {
      return null;
    }

    try {
      return jsonDecode(_stripJsonComments(_decodeText(entry.content)));
    } catch (ex) {
      throw ConfigTransferException(
        '配置包中的 manifest.json 无法解析：${_errorMessage(ex)}',
        ex,
      );
    }
  }

  static int _tryCountDependencies(Archive archive, String entryName) {
    try {
      ArchiveFile? entry;
      for (final ArchiveFile candidate in archive) {
        if (_equalsIgnoreCase(_normalizeEntryName(candidate.name), entryName)) {
          entry = candidate;
          break;
        }
      }
      if (entry == null) {
        return 0;
      }

      final Object? document = jsonDecode(_decodeText(entry.content));
      if (document is Map) {
        final Object? dependencies = _tryGetProperty(_stringKeyed(document), 'dependencies');
        if (dependencies is Map) {
          return dependencies.length;
        }
      }
    } catch (_) {
      // A malformed package.json is reported by DSH itself; the preview simply shows 0.
    }
    return 0;
  }

  static String _normalizeEntryName(String name) {
    final String normalized = name.replaceAll('\\', '/');
    if (normalized.isEmpty) {
      throw ConfigTransferException('配置包中包含空路径。');
    }
    if (normalized.startsWith('/') || normalized.contains(':')) {
      throw ConfigTransferException('配置包中包含不安全的绝对路径：$name');
    }

    final List<String> parts = normalized
        .split('/')
        .where((String part) => part.isNotEmpty)
        .toList();
    if (parts.isEmpty) {
      throw ConfigTransferException('配置包中包含无效路径。');
    }
    if (parts.any((String part) => part == '..' || part == '.')) {
      throw ConfigTransferException('配置包中包含不安全的路径：$name');
    }
    return parts.join('/');
  }

  static bool _isDirectoryEntry(ArchiveFile entry) {
    final String name = entry.name;
    if (name.endsWith('/') || name.endsWith('\\')) {
      return true;
    }
    final int index = name.lastIndexOf('/');
    final String base = index < 0 ? name : name.substring(index + 1);
    if (base.isEmpty) {
      return true;
    }
    return !entry.isFile;
  }

  static bool _isIgnoredProfileRelativePath(String relative) {
    if (_ignoredProfileFiles.any((String f) => _equalsIgnoreCase(f, relative))) {
      return true;
    }
    if (_equalsIgnoreCase(relative, '.plugin-manager') ||
        _startsWithIgnoreCase(relative, '.plugin-manager/') ||
        _equalsIgnoreCase(relative, '.dsh-market') ||
        _startsWithIgnoreCase(relative, '.dsh-market/')) {
      return true;
    }
    return false;
  }

  static bool _isSensitiveDshHomePath(String relative) {
    final String normalized =
        relative.replaceAll('\\', '/').replaceFirst(RegExp(r'^/+'), '');
    return _containsIgnoreCase(_sensitiveDshHomePaths, normalized);
  }

  static bool _isTopLevelNodeModules(String relativePath) {
    final String normalized = relativePath.replaceAll('\\', '/');
    return _equalsIgnoreCase(normalized, 'node_modules') ||
        _startsWithIgnoreCase(normalized, 'node_modules/');
  }

  static String _safeCombine(String root, String relative) {
    final String rootFull = _fullPath(root);
    final String combined =
        _fullPath(p.join(rootFull, relative.replaceAll('/', p.separator)));
    final String prefix =
        rootFull.endsWith(p.separator) ? rootFull : '$rootFull${p.separator}';
    if (!_startsWithIgnoreCase(combined, prefix) &&
        !_equalsIgnoreCase(combined, rootFull)) {
      throw ConfigTransferException('配置包中的路径越出了目标目录：$relative');
    }
    return combined;
  }

  static void _copyDirectory(
    String source,
    String destination,
    bool Function(String relative) include,
  ) {
    Directory(destination).createSync(recursive: true);
    final Directory sourceDir = Directory(source);
    final List<FileSystemEntity> entities =
        sourceDir.listSync(recursive: true, followLinks: false);

    for (final FileSystemEntity entity in entities) {
      if (entity is! Directory) {
        continue;
      }
      final String relative = p.relative(entity.path, from: source);
      if (!include(relative)) {
        continue;
      }
      Directory(p.join(destination, relative)).createSync(recursive: true);
    }

    for (final FileSystemEntity entity in entities) {
      if (entity is! File) {
        continue;
      }
      final String relative = p.relative(entity.path, from: source);
      if (!include(relative)) {
        continue;
      }
      final String target = p.join(destination, relative);
      Directory(p.dirname(target)).createSync(recursive: true);
      File(entity.path).copySync(target);
    }
  }

  static List<String> _enumerateFilesSafely(String directory) {
    final List<String> files = <String>[];
    try {
      final List<FileSystemEntity> entities =
          Directory(directory).listSync(recursive: true, followLinks: false);
      for (final FileSystemEntity entity in entities) {
        if (entity is File) {
          files.add(entity.path);
        }
      }
    } catch (_) {
      // Ignore inaccessible directories, like the C# EnumerationOptions do.
    }
    return files;
  }

  static List<_PluginManifestEntry> _readPlugins(String profileDir) {
    final List<_PluginManifestEntry> plugins = <_PluginManifestEntry>[];
    final String packagePath = p.join(profileDir, 'package.json');
    if (!File(packagePath).existsSync()) {
      return plugins;
    }

    try {
      final Object? decoded =
          jsonDecode(_stripJsonComments(File(packagePath).readAsStringSync()));
      if (decoded is! Map) {
        return plugins;
      }
      final Map<String, dynamic> root = _stringKeyed(decoded);
      final Set<String> bundles = <String>{};
      final Object? dsh = _tryGetProperty(root, 'dsh');
      if (dsh is Map) {
        final Object? profile = _tryGetProperty(_stringKeyed(dsh), 'profile');
        if (profile is Map) {
          final Object? bundleArray =
              _tryGetProperty(_stringKeyed(profile), 'bundles');
          if (bundleArray is List) {
            for (final Object? bundle in bundleArray) {
              if (bundle is String && bundle.trim().isNotEmpty) {
                bundles.add(bundle);
              }
            }
          }
        }
      }

      final Object? dependencies = _tryGetProperty(root, 'dependencies');
      if (dependencies is Map) {
        for (final MapEntry<String, dynamic> dependency
            in _stringKeyed(dependencies).entries) {
          plugins.add(_PluginManifestEntry(
            name: dependency.key,
            specifier: dependency.value is String ? dependency.value as String : null,
            installedVersion:
                _tryReadInstalledVersion(profileDir, dependency.key),
            enabledInProfile: _containsIgnoreCase(bundles, dependency.key),
            source: 'dependency',
          ));
        }
      }

      for (final String bundle in bundles) {
        final bool exists =
            plugins.any((_PluginManifestEntry e) => _equalsIgnoreCase(e.name, bundle));
        if (!exists) {
          plugins.add(_PluginManifestEntry(
            name: bundle,
            enabledInProfile: true,
            source: 'builtin',
          ));
        }
      }
    } catch (_) {
      // The manifest is informational; an invalid package.json must not break export.
    }

    return plugins;
  }

  static String? _tryReadInstalledVersion(String profileDir, String packageName) {
    try {
      final String packageJson = p.join(
        profileDir,
        'node_modules',
        p.joinAll(packageName.split('/')),
        'package.json',
      );
      if (!File(packageJson).existsSync()) {
        return null;
      }
      final Object? decoded =
          jsonDecode(_stripJsonComments(File(packageJson).readAsStringSync()));
      if (decoded is! Map) {
        return null;
      }
      final Object? version = _tryGetProperty(_stringKeyed(decoded), 'version');
      return version is String ? version : null;
    } catch (_) {
      return null;
    }
  }

  static String? _tryGetDshVersion(DshConfig config) {
    try {
      final List<String> candidates = <String>[];
      if (config.dshScriptPath.trim().isNotEmpty) {
        String dir = p.dirname(_fullPath(config.dshScriptPath));
        for (int i = 0; i < 5 && dir.isNotEmpty; i++) {
          candidates.add(p.join(dir, 'package.json'));
          final String parent = p.dirname(dir);
          if (parent == dir) {
            break;
          }
          dir = parent;
        }
      }

      final String appData =
          Platform.environment['APPDATA'] ?? DshConfig.userProfile;
      candidates.add(p.join(
        appData,
        'npm',
        'node_modules',
        '@deepseek-ai',
        'dsh',
        'package.json',
      ));

      final String? dshCmd = _findInPath('dsh.cmd');
      if (dshCmd != null) {
        candidates.add(p.join(
          p.dirname(dshCmd),
          'node_modules',
          '@deepseek-ai',
          'dsh',
          'package.json',
        ));
      }

      final Set<String> seen = <String>{};
      for (final String candidate in candidates) {
        if (!seen.add(candidate.toLowerCase())) {
          continue;
        }
        if (!File(candidate).existsSync()) {
          continue;
        }
        final Object? decoded =
            jsonDecode(_stripJsonComments(File(candidate).readAsStringSync()));
        if (decoded is! Map) {
          continue;
        }
        final Map<String, dynamic> root = _stringKeyed(decoded);
        final Object? name = _tryGetProperty(root, 'name');
        final Object? version = _tryGetProperty(root, 'version');
        if (name is String &&
            _equalsIgnoreCase(name, '@deepseek-ai/dsh') &&
            version is String) {
          return version;
        }
      }
    } catch (_) {
      // Version information is optional.
    }
    return null;
  }

  static String? _findInPath(String fileName) {
    final String path = Platform.environment['PATH'] ?? '';
    if (path.isEmpty) {
      return null;
    }
    for (final String rawDirectory in path.split(Platform.isWindows ? ';' : ':')) {
      final String directory = rawDirectory.trim().replaceAll('"', '');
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

  static String _makeUniquePath(String path) {
    if (!File(path).existsSync()) {
      return path;
    }
    final String directory = p.dirname(path);
    final String stem = p.basenameWithoutExtension(path);
    final String extension = p.extension(path);
    for (int i = 1;; i++) {
      final String candidate = p.join(directory, '$stem-$i$extension');
      if (!File(candidate).existsSync()) {
        return candidate;
      }
    }
  }

  static DshConfig _cloneConfig(DshConfig source) {
    final DshConfig clone = DshConfig();
    clone.copyFrom(source);
    return clone;
  }

  static String _sanitizeProfile(String? value) {
    final String profile = (value ?? '').trim();
    if (!_isSafeSegment(profile)) {
      return 'web';
    }
    return profile;
  }

  static final RegExp _invalidSegmentChars =
      RegExp(r'[\x00-\x1f<>:"/\\|?*]');

  static bool _isSafeSegment(String value) {
    if (value.trim().isEmpty || value == '.' || value == '..') {
      return false;
    }
    if (_invalidSegmentChars.hasMatch(value)) {
      return false;
    }
    return true;
  }

  static void _tryDeleteDirectory(String path) {
    try {
      final Directory directory = Directory(path);
      if (directory.existsSync()) {
        directory.deleteSync(recursive: true);
      }
    } catch (_) {
      // Leftover staging directories are harmless and can be cleaned up manually.
    }
  }

  // ---------------------------------------------------------------------------
  // Small helpers
  // ---------------------------------------------------------------------------

  static String _fullPath(String path) => p.normalize(p.absolute(path));

  static String _toPosix(String path) => path.replaceAll('\\', '/');

  static int _nowSeconds() => DateTime.now().millisecondsSinceEpoch ~/ 1000;

  static String _guid() {
    final StringBuffer buffer = StringBuffer();
    for (int i = 0; i < 32; i++) {
      buffer.write(_random.nextInt(16).toRadixString(16));
    }
    return buffer.toString();
  }

  static String _timestamp() {
    final DateTime now = DateTime.now();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${now.year.toString().padLeft(4, '0')}${two(now.month)}'
        '${two(now.day)}-${two(now.hour)}${two(now.minute)}${two(now.second)}';
  }

  static String _decodeText(List<int> bytes) {
    String text = utf8.decode(bytes, allowMalformed: true);
    if (text.startsWith('\uFEFF')) {
      text = text.substring(1);
    }
    return text;
  }

  static String _errorMessage(Object error) {
    if (error is FileSystemException) {
      return error.message;
    }
    if (error is FormatException) {
      return error.message;
    }
    return error.toString();
  }

  static Map<String, dynamic> _stringKeyed(Map<Object?, Object?> map) {
    final Map<String, dynamic> result = <String, dynamic>{};
    for (final MapEntry<Object?, Object?> entry in map.entries) {
      result[entry.key.toString()] = entry.value;
    }
    return result;
  }

  static Object? _tryGetProperty(Map<String, dynamic> element, String name) {
    for (final MapEntry<String, dynamic> entry in element.entries) {
      if (_equalsIgnoreCase(entry.key, name)) {
        return entry.value;
      }
    }
    return null;
  }

  static bool _equalsIgnoreCase(String a, String b) =>
      a.toLowerCase() == b.toLowerCase();

  static bool _startsWithIgnoreCase(String value, String prefix) =>
      value.length >= prefix.length &&
      _equalsIgnoreCase(value.substring(0, prefix.length), prefix);

  static bool _containsIgnoreCase(Iterable<String> values, String candidate) {
    final String lowered = candidate.toLowerCase();
    for (final String value in values) {
      if (value.toLowerCase() == lowered) {
        return true;
      }
    }
    return false;
  }

  static void _addIgnoreCase(Set<String> values, String candidate) {
    if (!_containsIgnoreCase(values, candidate)) {
      values.add(candidate);
    }
  }

  /// Strips `//` and `/* */` comments plus trailing commas, matching the
  /// tolerant reading the C# JsonDocumentOptions allowed.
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
    return buffer.toString().replaceAll(RegExp(r',(\s*[}\]])'), r'$1');
  }
}

enum _EntryKind { profile, homeSettings, pluginConfig }

class _PlannedEntry {
  _PlannedEntry({
    required this.entry,
    required this.kind,
    required this.relativePath,
    required this.isDirectory,
  });

  final ArchiveFile entry;
  final _EntryKind kind;
  final String relativePath;
  final bool isDirectory;
}

class _NormalizedEntry {
  _NormalizedEntry(this.entry, this.name, this.isDirectory);

  final ArchiveFile entry;
  final String name;
  final bool isDirectory;
}

class _ZipItem {
  _ZipItem(this.sourcePath, this.entryName, {required this.large});

  final String sourcePath;
  final String entryName;
  final bool large;
}

class _PluginManifestEntry {
  _PluginManifestEntry({
    required this.name,
    this.specifier,
    this.installedVersion,
    required this.enabledInProfile,
    required this.source,
  });

  final String name;
  final String? specifier;
  final String? installedVersion;
  final bool enabledInProfile;
  final String source;
}

class _OpenedArchive {
  _OpenedArchive(this.archive, this.input);

  final Archive archive;
  final InputFileStream input;

  void close() {
    try {
      input.closeSync();
    } catch (_) {
      // Nothing useful to do while closing.
    }
  }
}

class _ArchiveAnalysis {
  _ArchiveAnalysis({
    required this.profile,
    required this.layout,
    required this.includesPlugins,
    required this.includesControllerConfig,
    required this.exportedAt,
    required this.dshVersion,
    required this.pluginCount,
    required this.fileCount,
    required this.entryCount,
    required this.uncompressedBytes,
    required this.importedController,
    required this.dshHome,
    required this.entries,
    required this.formatVersion,
  });

  final String profile;
  final String layout;
  final bool includesPlugins;
  final bool includesControllerConfig;
  final String? exportedAt;
  final String? dshVersion;
  final int pluginCount;
  final int fileCount;
  final int entryCount;
  final int uncompressedBytes;
  final int formatVersion;
  final DshConfig? importedController;
  final String? dshHome;
  final List<_PlannedEntry> entries;

  ConfigImportPlan toPlan(String archivePath) => ConfigImportPlan(
        archivePath: archivePath,
        profile: profile,
        includesPlugins: includesPlugins,
        includesControllerConfig: includesControllerConfig,
        layout: layout,
        dshHome: dshHome,
        exportedAt: exportedAt,
        dshVersion: dshVersion,
        pluginCount: pluginCount,
        fileCount: fileCount,
        entryCount: entryCount,
        uncompressedBytes: uncompressedBytes,
      );
}
