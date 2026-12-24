import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;

import '../models/dsh_config.dart';
import 'dsh_deployer.dart';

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

/// Groups of selectable migration items, in display order.
enum ConfigItemGroup {
  profile('Profile 配置'),
  plugins('插件'),
  homeSettings('全局设置'),
  pluginConfigs('插件配置'),
  controllerConfig('控制器配置');

  const ConfigItemGroup(this.title);

  final String title;
}

/// One selectable configuration item in an export or import package.
///
/// [id] is the item's stable identifier: the archive entry name
/// (`profile/<profile>/<file>`, `home/settings.yaml`, `plugin-configs/<path>`,
/// `dsh-control.json`) or `plugins` for the npm package name list.
class ConfigMigrationItem {
  const ConfigMigrationItem({
    required this.id,
    required this.label,
    required this.group,
    this.detail,
    this.size = 0,
    this.isDirectory = false,
  });

  final String id;
  final String label;
  final ConfigItemGroup group;
  final String? detail;
  final int size;
  final bool isDirectory;
}

/// Selected items for export; a null [selectedItems] means every available item.
class ConfigExportOptions {
  ConfigExportOptions({Iterable<String>? selectedItems})
      : selectedItems = selectedItems == null
            ? null
            : Set<String>.unmodifiable(selectedItems);

  final Set<String>? selectedItems;

  bool includes(String itemId) =>
      selectedItems == null || selectedItems!.contains(itemId);
}

/// Selected items for import; a null [selectedItems] means every item in the package.
class ConfigImportOptions {
  ConfigImportOptions({Iterable<String>? selectedItems})
      : selectedItems = selectedItems == null
            ? null
            : Set<String>.unmodifiable(selectedItems);

  final Set<String>? selectedItems;

  bool includes(String itemId) =>
      selectedItems == null || selectedItems!.contains(itemId);
}

/// Installs plugins by npm package name. Injected in tests.
typedef PluginInstaller = Future<PluginInstallOutcome> Function(
  DshConfig config, {
  required String profile,
  required String dshHome,
  required List<String> packages,
  void Function(String message)? progress,
});

class ConfigExportResult {
  ConfigExportResult({
    required this.path,
    required this.bytes,
    required this.fileCount,
    required this.includesPlugins,
    required this.includesControllerConfig,
    required this.profile,
    List<String>? pluginPackages,
    List<String>? warnings,
  })  : pluginPackages = pluginPackages ?? <String>[],
        warnings = warnings ?? <String>[];

  final String path;
  final int bytes;
  final int fileCount;
  final bool includesPlugins;
  final bool includesControllerConfig;
  final String profile;
  final List<String> pluginPackages;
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
    required this.items,
    List<String>? pluginPackages,
  }) : pluginPackages = pluginPackages ?? <String>[];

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
  final List<ConfigMigrationItem> items;
  final List<String> pluginPackages;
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
    List<String>? installedPlugins,
    Map<String, String>? pluginInstallErrors,
    List<String>? warnings,
  })  : installedPlugins = installedPlugins ?? <String>[],
        pluginInstallErrors = pluginInstallErrors ?? <String, String>{},
        warnings = warnings ?? <String>[];

  final String archivePath;
  final String profile;
  final String dshHome;
  final bool restoredPlugins;
  final bool controllerConfigApplied;
  final String? backupPath;
  final int filesRestored;
  final List<String> installedPlugins;
  final Map<String, String> pluginInstallErrors;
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
    ConfigImportOptions? options,
    void Function(String message)? progress,
    String? dshHomeOverride,
    PluginInstaller? pluginInstaller,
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

      final Set<String> selectedIds = analysis.items
          .map((ConfigMigrationItem item) => item.id)
          .where((String id) => options?.includes(id) ?? true)
          .toSet();
      if (selectedIds.isEmpty) {
        throw ConfigTransferException('未选择任何要导入的配置项。');
      }

      final bool controllerSelected = analysis.importedController != null &&
          selectedIds.contains('dsh-control.json');
      final DshConfig targetConfig =
          controllerSelected ? analysis.importedController! : _cloneConfig(config);
      final String targetHome =
          getDshHome(targetConfig, dshHomeOverride: dshHomeOverride);
      final String profile = analysis.profile;
      final String targetProfileDir = p.join(targetHome, 'profiles', profile);
      final String nodeModulesItemId = 'profile/$profile/node_modules';
      final bool legacyPluginsSelected =
          selectedIds.contains(nodeModulesItemId);
      final bool pluginsSelected =
          selectedIds.contains('plugins') && analysis.pluginPackages.isNotEmpty;

      if (!controllerSelected &&
          !_equalsIgnoreCase(profile, getProfileName(config))) {
        throw ConfigTransferException(
          '配置包的 profile 为 "$profile"，与当前控制器使用的 profile "${getProfileName(config)}" 不一致。'
          '请先调整 dsh-control.json 的 DshArgs，或使用包含控制器配置的配置包。',
        );
      }

      if (controllerSelected) {
        final String configuredProfile =
            getProfileName(analysis.importedController!);
        if (!_equalsIgnoreCase(configuredProfile, profile)) {
          warnings.add(
            '控制器配置使用的 profile 为 "$configuredProfile"，与配置包中的 profile "$profile" 不一致。',
          );
        }
      }

      if (analysis.pluginPackages.isNotEmpty && !pluginsSelected) {
        warnings.add(
          '配置包包含 ${analysis.pluginPackages.length} 个插件（npm 包名），但未选择导入插件，已安装的插件保持不变。',
        );
      } else if (analysis.includesPlugins &&
          !legacyPluginsSelected &&
          !pluginsSelected) {
        warnings.add(
          '未选择导入旧格式插件文件（node_modules），已安装的插件目录保持不变。',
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
        final Set<String> backupIds = scanExportItems(
          config,
          configPath: configPath,
          dshHomeOverride: dshHomeOverride,
        )
            .where(
              (ConfigMigrationItem item) =>
                  item.group != ConfigItemGroup.plugins,
            )
            .map((ConfigMigrationItem item) => item.id)
            .toSet();
        final ConfigExportOptions backupOptions =
            ConfigExportOptions(selectedItems: backupIds);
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
        final List<_PlannedEntry> selectedEntries = analysis.entries
            .where(
              (_PlannedEntry e) =>
                  selectedIds.contains(_itemIdForEntry(profile, e)),
            )
            .toList();
        final int totalFiles =
            selectedEntries.where((_PlannedEntry e) => !e.isDirectory).length;
        int extractedFiles = 0;
        int processedEntries = 0;
        for (final _PlannedEntry item in selectedEntries) {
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
        if (controllerSelected) {
          config.copyFrom(analysis.importedController!);
          config.save(configPath);
          controllerApplied = true;
        }

        // 5. Install plugins from the npm package name list.
        final List<String> installedPlugins = <String>[];
        final Map<String, String> pluginInstallErrors = <String, String>{};
        if (pluginsSelected) {
          Directory(targetProfileDir).createSync(recursive: true);
          progress?.call(
            '正在安装插件（共 ${analysis.pluginPackages.length} 个 npm 包）…',
          );
          final PluginInstaller installer =
              pluginInstaller ?? _installPluginsWithDsh;
          PluginInstallOutcome outcome;
          try {
            outcome = await installer(
              config,
              profile: profile,
              dshHome: targetHome,
              packages: analysis.pluginPackages,
              progress: progress,
            );
          } on Object catch (error) {
            outcome = PluginInstallOutcome(
              installed: const <String>[],
              failures: <String, String>{
                for (final String package in analysis.pluginPackages)
                  package: _errorMessage(error),
              },
            );
          }
          installedPlugins.addAll(outcome.installed);
          pluginInstallErrors.addAll(outcome.failures);
          if (installedPlugins.isNotEmpty) {
            progress?.call('已安装插件：${installedPlugins.join("、")}');
          }
          for (final MapEntry<String, String> failure
              in pluginInstallErrors.entries) {
            warnings.add('插件 ${failure.key} 安装失败：${failure.value}');
          }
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
          installedPlugins: installedPlugins,
          pluginInstallErrors: pluginInstallErrors,
          warnings: warnings,
        );
      } finally {
        _tryDeleteDirectory(stagingRoot);
      }
    } finally {
      opened.close();
    }
  }

  static Future<PluginInstallOutcome> _installPluginsWithDsh(
    DshConfig config, {
    required String profile,
    required String dshHome,
    required List<String> packages,
    void Function(String message)? progress,
  }) {
    return DshDeployer.installPlugins(
      config,
      packages,
      profile: profile,
      dshHome: dshHome,
      progress: progress,
    );
  }

  // ---------------------------------------------------------------------------
  // Export
  // ---------------------------------------------------------------------------

  /// Lists every configuration item that can currently be exported.
  static List<ConfigMigrationItem> scanExportItems(
    DshConfig config, {
    String? configPath,
    String? dshHomeOverride,
  }) {
    final String dshHome = getDshHome(config, dshHomeOverride: dshHomeOverride);
    final String profile = getProfileName(config);
    final String profileDir = p.join(dshHome, 'profiles', profile);
    final List<ConfigMigrationItem> items = <ConfigMigrationItem>[];

    if (Directory(profileDir).existsSync()) {
      for (final String file in _profileConfigFiles) {
        final File source = File(p.join(profileDir, file));
        if (source.existsSync()) {
          items.add(ConfigMigrationItem(
            id: 'profile/$profile/$file',
            label: file,
            group: ConfigItemGroup.profile,
            size: source.lengthSync(),
          ));
        }
      }

      final List<String> packages = _readPluginNames(profileDir);
      if (packages.isNotEmpty) {
        items.add(ConfigMigrationItem(
          id: 'plugins',
          label: '插件（npm 包名）',
          group: ConfigItemGroup.plugins,
          detail: _pluginListDetail(packages),
        ));
      }
    }

    final File settings = File(p.join(dshHome, 'settings.yaml'));
    if (settings.existsSync()) {
      items.add(ConfigMigrationItem(
        id: 'home/settings.yaml',
        label: 'settings.yaml',
        group: ConfigItemGroup.homeSettings,
        size: settings.lengthSync(),
      ));
    }

    for (final String relative in _pluginConfigFiles) {
      final File source = File(
        p.joinAll(<String>[dshHome, ...p.posix.split(relative)]),
      );
      if (source.existsSync()) {
        items.add(ConfigMigrationItem(
          id: 'plugin-configs/$relative',
          label: relative,
          group: ConfigItemGroup.pluginConfigs,
          size: source.lengthSync(),
        ));
      }
    }

    final Directory storagesDir = Directory(p.join(dshHome, 'storages'));
    if (storagesDir.existsSync()) {
      final List<FileSystemEntity> entries =
          storagesDir.listSync(followLinks: false)
            ..sort(
              (FileSystemEntity a, FileSystemEntity b) =>
                  a.path.toLowerCase().compareTo(b.path.toLowerCase()),
            );
      for (final FileSystemEntity entity in entries) {
        if (entity is! File) {
          continue;
        }
        final String name = p.basename(entity.path);
        if (name.startsWith('cua_permissions_') && name.endsWith('.json')) {
          items.add(ConfigMigrationItem(
            id: 'plugin-configs/storages/$name',
            label: 'storages/$name',
            group: ConfigItemGroup.pluginConfigs,
            size: entity.lengthSync(),
          ));
        }
      }
    }

    for (final String relativeDir in _pluginConfigDirectories) {
      final Directory sourceDir = Directory(p.join(dshHome, relativeDir));
      if (!sourceDir.existsSync()) {
        continue;
      }
      final List<String> files = _enumerateFilesSafely(sourceDir.path)
        ..sort(
          (String a, String b) => a.toLowerCase().compareTo(b.toLowerCase()),
        );
      if (files.isEmpty) {
        items.add(ConfigMigrationItem(
          id: 'plugin-configs/$relativeDir',
          label: relativeDir,
          group: ConfigItemGroup.pluginConfigs,
          detail: '空目录',
          isDirectory: true,
        ));
        continue;
      }
      for (final String file in files) {
        final String relative = _toPosix(p.relative(file, from: sourceDir.path));
        items.add(ConfigMigrationItem(
          id: 'plugin-configs/$relativeDir/$relative',
          label: '$relativeDir/$relative',
          group: ConfigItemGroup.pluginConfigs,
          size: File(file).lengthSync(),
        ));
      }
    }

    if (configPath != null) {
      final File controller = File(configPath);
      if (controller.existsSync()) {
        items.add(ConfigMigrationItem(
          id: 'dsh-control.json',
          label: 'dsh-control.json',
          group: ConfigItemGroup.controllerConfig,
          size: controller.lengthSync(),
        ));
      }
    }

    return items;
  }

  static String _pluginListDetail(List<String> packages) {
    const int maxShown = 5;
    final String shown = packages.take(maxShown).join('、');
    return packages.length <= maxShown
        ? '共 ${packages.length} 个：$shown'
        : '共 ${packages.length} 个：$shown 等';
  }

  static List<String> _readPluginNames(String profileDir) {
    final Set<String> names = <String>{};
    for (final _PluginManifestEntry plugin in _readPlugins(profileDir)) {
      if (plugin.source == 'dependency' && _isValidPackageName(plugin.name)) {
        _addIgnoreCase(names, plugin.name);
      }
    }
    return names.toList();
  }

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
    final List<ConfigMigrationItem> available = scanExportItems(
      config,
      configPath: configPath,
      dshHomeOverride: dshHomeOverride,
    );
    final Set<String> selectedIds = available
        .where((ConfigMigrationItem item) => options.includes(item.id))
        .map((ConfigMigrationItem item) => item.id)
        .toSet();
    if (selectedIds.isEmpty && requireProfileDirectory) {
      throw ConfigTransferException('未选择任何要导出的配置项。');
    }

    final List<_ZipItem> items = <_ZipItem>[];
    final List<String> emptyDirectories = <String>[];
    final List<String> pluginPackages = <String>[];

    for (final ConfigMigrationItem item in available) {
      if (!selectedIds.contains(item.id)) {
        continue;
      }
      switch (item.group) {
        case ConfigItemGroup.profile:
          items.add(_ZipItem(
            p.join(profileDir, item.label),
            item.id,
            large: false,
          ));
          break;
        case ConfigItemGroup.homeSettings:
          items.add(_ZipItem(
            p.join(dshHome, 'settings.yaml'),
            item.id,
            large: false,
          ));
          break;
        case ConfigItemGroup.pluginConfigs:
          if (item.isDirectory) {
            emptyDirectories.add(item.id);
          } else {
            items.add(_ZipItem(
              p.joinAll(<String>[dshHome, ...p.posix.split(item.label)]),
              item.id,
              large: false,
            ));
          }
          break;
        case ConfigItemGroup.plugins:
          if (pluginPackages.isEmpty) {
            pluginPackages.addAll(_readPluginNames(profileDir));
          }
          break;
        case ConfigItemGroup.controllerConfig:
          break;
      }
    }

    final bool includesPlugins = pluginPackages.isNotEmpty;
    final bool includesController = selectedIds.contains('dsh-control.json') &&
        File(configPath).existsSync();
    final int fileCount = items.length +
        (includesController ? 1 : 0) +
        (includesPlugins ? 1 : 0) +
        2;
    final String manifestJson = _buildManifest(
      profile: profile,
      dshVersion: _tryGetDshVersion(config),
      includesPlugins: includesPlugins,
      includesController: includesController,
      fileCount: fileCount,
      plugins: pluginPackages,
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
      final int total = items.length +
          (includesController ? 1 : 0) +
          (includesPlugins ? 1 : 0);
      if (includesController) {
        await encoder.addFile(
          File(configPath),
          'dsh-control.json',
          DeflateLevel.defaultCompression,
        );
        written++;
        _reportExportProgress(progress, written, total);
      }
      if (includesPlugins) {
        final String pluginsJson =
            const JsonEncoder.withIndent('  ').convert(<String, Object?>{
          'plugins': pluginPackages,
        });
        encoder.addArchiveFile(
          ArchiveFile.string('plugins.json', pluginsJson)
            ..lastModTime = _nowSeconds(),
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
        pluginPackages: pluginPackages,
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
    sb.writeln('包含插件清单（plugins.json，仅 npm 包名）：${includesPlugins ? "是" : "否"}');
    sb.writeln('包含控制器配置（dsh-control.json）：${includesController ? "是" : "否"}');
    sb.writeln();
    sb.writeln('恢复方法：打开 DSHControl，点击“导入配置…”，选择本 zip 文件。');
    sb.writeln('导入前程序会备份当前配置；DSH 正在运行时，会先停止并在导入完成后重新启动。');
    sb.writeln('导入时如选择了插件清单，会按 npm 包名自动安装插件（需要网络与可用的 DSH/Node.js 环境）。');
    sb.writeln();
    sb.writeln('包含内容：');
    sb.writeln('  profile/<profile>/         profile 配置（package.json、cordis*.yml、pnpm 配置与锁文件）');
    sb.writeln('  plugins.json               已安装插件的 npm 包名清单（仅当导出时勾选）');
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
    required List<String> plugins,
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
      'pluginCount': plugins.length,
      'plugins': plugins,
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
    final Set<String> manifestPlugins = <String>{};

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
      }
      final Object? pluginArray = _tryGetProperty(root, 'plugins');
      if (pluginArray is List) {
        for (final Object? element in pluginArray) {
          if (element is String && _isValidPackageName(element)) {
            _addIgnoreCase(manifestPlugins, element.trim());
          } else if (element is Map) {
            final Map<String, dynamic> plugin = _stringKeyed(element);
            final Object? name = _tryGetProperty(plugin, 'name');
            final Object? source = _tryGetProperty(plugin, 'source');
            if (name is String &&
                _isValidPackageName(name) &&
                !(source is String && source == 'builtin')) {
              _addIgnoreCase(manifestPlugins, name.trim());
            }
          }
        }
        manifestPluginCount ??= pluginArray.length;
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
    final List<String> pluginListPackages = <String>[];

    for (final _NormalizedEntry item in normalizedEntries) {
      final String normalized = item.name;

      if (_equalsIgnoreCase(normalized, 'plugins.json')) {
        pluginListPackages.addAll(_readPluginList(item.entry));
        continue;
      }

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

    List<String> pluginPackages = pluginListPackages;
    if (pluginPackages.isEmpty && !hasNodeModules && manifestPlugins.isNotEmpty) {
      pluginPackages = List<String>.from(manifestPlugins);
    }

    bool includesPlugins = manifestIncludesPlugins ?? hasNodeModules;
    if (hasNodeModules || pluginPackages.isNotEmpty) {
      includesPlugins = true;
    }

    int pluginCount = pluginPackages.isNotEmpty
        ? pluginPackages.length
        : (manifestPluginCount ?? 0);
    if (pluginCount == 0 && profilePackageJsonEntry != null) {
      pluginCount = _tryCountDependencies(archive, profilePackageJsonEntry);
    }

    final Map<String, ConfigMigrationItem> itemMap =
        <String, ConfigMigrationItem>{};
    for (final _PlannedEntry entry in planned) {
      final String id = _itemIdForEntry(profile, entry);
      if (id == 'profile/$profile/node_modules') {
        itemMap.putIfAbsent(
          id,
          () => ConfigMigrationItem(
            id: id,
            label: 'node_modules（旧格式插件文件）',
            group: ConfigItemGroup.plugins,
            detail: '旧版配置包内附带的已安装插件文件',
            isDirectory: true,
          ),
        );
        continue;
      }
      itemMap.putIfAbsent(
        id,
        () => ConfigMigrationItem(
          id: id,
          label: entry.relativePath,
          group: _groupForKind(entry.kind),
          size: entry.isDirectory ? 0 : entry.entry.size,
          isDirectory: entry.isDirectory,
        ),
      );
    }
    if (pluginPackages.isNotEmpty) {
      itemMap['plugins'] = ConfigMigrationItem(
        id: 'plugins',
        label: '插件（npm 包名）',
        group: ConfigItemGroup.plugins,
        detail: _pluginListDetail(pluginPackages),
      );
    }
    if (includesController) {
      itemMap['dsh-control.json'] = const ConfigMigrationItem(
        id: 'dsh-control.json',
        label: 'dsh-control.json',
        group: ConfigItemGroup.controllerConfig,
      );
    }
    final List<ConfigMigrationItem> items = itemMap.values.toList()
      ..sort((ConfigMigrationItem a, ConfigMigrationItem b) {
        final int byGroup = a.group.index.compareTo(b.group.index);
        if (byGroup != 0) {
          return byGroup;
        }
        return a.id.toLowerCase().compareTo(b.id.toLowerCase());
      });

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
      items: items,
      pluginPackages: pluginPackages,
    );
  }

  static ConfigItemGroup _groupForKind(_EntryKind kind) {
    switch (kind) {
      case _EntryKind.profile:
        return ConfigItemGroup.profile;
      case _EntryKind.homeSettings:
        return ConfigItemGroup.homeSettings;
      case _EntryKind.pluginConfig:
        return ConfigItemGroup.pluginConfigs;
    }
  }

  static String _itemIdForEntry(String profile, _PlannedEntry entry) {
    switch (entry.kind) {
      case _EntryKind.profile:
        if (_isTopLevelNodeModules(entry.relativePath)) {
          return 'profile/$profile/node_modules';
        }
        return 'profile/$profile/${_toPosix(entry.relativePath)}';
      case _EntryKind.homeSettings:
        return 'home/settings.yaml';
      case _EntryKind.pluginConfig:
        return 'plugin-configs/${_toPosix(entry.relativePath)}';
    }
  }

  static final RegExp _packageNamePattern =
      RegExp(r'^(@[A-Za-z0-9][A-Za-z0-9._-]*/)?[A-Za-z0-9][A-Za-z0-9._-]*$');

  static bool _isValidPackageName(String value) =>
      _packageNamePattern.hasMatch(value.trim()) && !value.contains('..');

  static List<String> _readPluginList(ArchiveFile entry) {
    final Set<String> packages = <String>{};
    try {
      final Object? document =
          jsonDecode(_stripJsonComments(_decodeText(entry.content)));
      Object? list;
      if (document is List) {
        list = document;
      } else if (document is Map) {
        list = _tryGetProperty(_stringKeyed(document), 'plugins');
      }
      if (list is! List) {
        throw const FormatException('缺少 plugins 数组');
      }
      for (final Object? element in list) {
        String? name;
        if (element is String) {
          name = element;
        } else if (element is Map) {
          final Object? value = _tryGetProperty(_stringKeyed(element), 'name');
          name = value is String ? value : null;
        }
        if (name == null || !_isValidPackageName(name)) {
          throw FormatException('无效的插件包名：$element');
        }
        _addIgnoreCase(packages, name.trim());
      }
    } on ConfigTransferException {
      rethrow;
    } catch (ex) {
      throw ConfigTransferException(
        '配置包中的 plugins.json 无法解析：${_errorMessage(ex)}',
        ex,
      );
    }
    return packages.toList();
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
    required this.items,
    required this.pluginPackages,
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
  final List<ConfigMigrationItem> items;
  final List<String> pluginPackages;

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
        items: items,
        pluginPackages: pluginPackages,
      );
}
