import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:dsh_control_flutter/models/dsh_config.dart';
import 'package:dsh_control_flutter/services/config_transfer.dart';
import 'package:path/path.dart' as p;
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory tempRoot;
  late String transferRoot;

  setUp(() {
    tempRoot = Directory.systemTemp.createTempSync('dsh-control-transfer-');
    transferRoot = p.join(tempRoot.path, 'config-transfer');
    Directory(transferRoot).createSync(recursive: true);
  });

  tearDown(() {
    try {
      tempRoot.deleteSync(recursive: true);
    } catch (_) {}
  });

  void writeText(String path, String content) {
    Directory(p.dirname(path)).createSync(recursive: true);
    File(path).writeAsStringSync(content);
  }

  String buildFakeHome(String name) {
    final String fakeHome = p.join(transferRoot, name);
    final String fakeProfile = p.join(fakeHome, 'profiles', 'web');
    writeText(
      p.join(fakeProfile, 'package.json'),
      '''
{
  "name": "dsh-profile-web",
  "dependencies": {
    "@test/plugin": "1.0.0",
    "dsh-ssh-workspace": "0.4.5"
  },
  "dsh": { "profile": { "bundles": ["@test/plugin", "dsh-ssh-workspace"] } }
}
''',
    );
    writeText(p.join(fakeProfile, 'cordis.yml'), 'plugins: {}');
    writeText(
      p.join(fakeProfile, 'node_modules', '@test', 'plugin', 'package.json'),
      '{"name":"@test/plugin","version":"1.0.0"}',
    );
    writeText(
      p.join(fakeProfile, 'node_modules', '@test', 'plugin', 'index.js'),
      'module.exports = {};',
    );
    writeText(
      p.join(fakeProfile, '.plugin-manager', 'state.json'),
      '{"state":"should-not-export"}',
    );
    writeText(
      p.join(fakeProfile, '.dsh-market', 'state.json'),
      '{"state":"should-not-export"}',
    );
    writeText(p.join(fakeHome, 'settings.yaml'), 'theme: dark');
    writeText(p.join(fakeHome, 'dsh-pet', 'main-config.jsonc'), '{"pet":"cat"}');
    writeText(p.join(fakeHome, 'storages', 'workspace.json'), '{"workspace":"a"}');
    writeText(
      p.join(fakeHome, 'storages', 'cua_permissions_123.json'),
      '{"allow":true}',
    );
    Directory(p.join(fakeHome, 'dsh-ssh-workspace')).createSync(recursive: true);
    writeText(p.join(fakeHome, '.env'), 'SECRET=should-not-export');
    writeText(p.join(fakeHome, '.credentials.yaml'), 'token: should-not-export');
    writeText(
      p.join(fakeHome, 'openai-gateway', 'api-key'),
      'sk-should-not-export',
    );
    writeText(p.join(fakeHome, 'sessions', 'session.jsonl'), 'session');
    writeText(p.join(fakeHome, 'attachments', 'image.png'), 'attachment');
    writeText(p.join(fakeHome, 'dsh-video-skin.theme.json'), 'runtime-state');
    return fakeHome;
  }

  List<String> zipNames(String zipPath) {
    final Archive archive =
        ZipDecoder().decodeStream(InputFileStream(zipPath));
    return archive.map((ArchiveFile e) => e.name.replaceAll('\\', '/')).toList();
  }

  test('full export / inspect / import round trip', () async {
    final String fakeHome = buildFakeHome('home-a');

    final DshConfig exportConfig = DshConfig(
      workingDirectory: tempRoot.path,
      dshArgs: <String>['web', '--no-open', '--port', '3201'],
      dshUrl: 'http://127.0.0.1:3201',
    );
    final String exportConfigPath = p.join(transferRoot, 'controller-a.json');
    exportConfig.save(exportConfigPath);

    final String exportZip = p.join(transferRoot, 'out', 'config.zip');
    final ConfigExportOptions options = ConfigExportOptions()
      ..includePlugins = true
      ..includeControllerConfig = true;

    final ConfigExportResult exportResult = await ConfigTransfer.export(
      exportConfig,
      exportConfigPath,
      exportZip,
      options,
      dshHomeOverride: fakeHome,
    );

    expect(File(exportZip).existsSync(), isTrue);
    expect(exportResult.bytes > 0, isTrue);
    expect(exportResult.includesPlugins, isTrue);
    expect(exportResult.includesControllerConfig, isTrue);
    expect(exportResult.fileCount >= 6, isTrue);

    final List<String> names = zipNames(exportZip);
    expect(names, contains('profile/web/package.json'));
    expect(names, contains('profile/web/node_modules/@test/plugin/package.json'));
    expect(names, contains('home/settings.yaml'));
    expect(names, contains('plugin-configs/dsh-pet/main-config.jsonc'));
    expect(names, contains('plugin-configs/dsh-ssh-workspace/'));
    expect(names, contains('dsh-control.json'));
    expect(
      names.any((String n) => n.startsWith('sessions/') || n.startsWith('attachments/')),
      isFalse,
    );
    expect(
      names.any((String n) =>
          n.toLowerCase().endsWith('.env') ||
          n.toLowerCase().endsWith('.credentials.yaml') ||
          n.toLowerCase().endsWith('openai-gateway/api-key')),
      isFalse,
    );
    expect(
      names.any((String n) =>
          n.contains('.plugin-manager') ||
          n.contains('.dsh-market') ||
          n.toLowerCase().endsWith('dsh-video-skin.theme.json')),
      isFalse,
    );

    final ConfigImportPlan plan = await ConfigTransfer.inspect(
      exportZip,
      dshHomeOverride: fakeHome,
    );
    expect(plan.profile, 'web');
    expect(plan.layout, 'config');
    expect(plan.includesPlugins, isTrue);
    expect(plan.includesControllerConfig, isTrue);
    expect(plan.dshHome, fakeHome);
    expect(plan.pluginCount, 2);

    // Target machine.
    final String targetHome = p.join(transferRoot, 'home-b');
    final String targetProfile = p.join(targetHome, 'profiles', 'web');
    writeText(
      p.join(targetProfile, 'package.json'),
      '{"name":"old-profile","dependencies":{}}',
    );
    writeText(p.join(targetProfile, 'old.txt'), 'old-profile-file');
    writeText(
      p.join(targetProfile, 'node_modules', 'old-plugin', 'package.json'),
      '{"name":"old-plugin"}',
    );
    writeText(p.join(targetHome, 'settings.yaml'), 'theme: old');
    writeText(p.join(targetHome, 'dsh-pet', 'main-config.jsonc'), '{"pet":"old"}');
    writeText(p.join(targetHome, 'storages', 'workspace.json'), '{"workspace":"old"}');
    writeText(p.join(targetHome, 'storages', 'keep.json'), '{"keep":true}');

    final DshConfig importConfig = DshConfig(
      workingDirectory: tempRoot.path,
      dshArgs: <String>['web', '--no-open'],
      dshUrl: 'http://127.0.0.1:3080',
    );
    final String importConfigPath = p.join(transferRoot, 'controller-b.json');
    importConfig.save(importConfigPath);
    final String backupDir = p.join(transferRoot, 'backups');

    final ConfigImportResult importResult = await ConfigTransfer.import(
      importConfig,
      importConfigPath,
      exportZip,
      backupDir,
      dshHomeOverride: targetHome,
    );

    expect(importResult.profile, 'web');
    expect(importResult.dshHome, targetHome);
    expect(importResult.controllerConfigApplied, isTrue);
    expect(importResult.restoredPlugins, isTrue);
    expect(importConfig.dshArgs, <String>['web', '--no-open', '--port', '3201']);
    expect(
      File(p.join(targetProfile, 'package.json')).readAsStringSync(),
      contains('@test/plugin'),
    );
    expect(
      File(p.join(targetProfile, 'node_modules', '@test', 'plugin', 'package.json'))
          .existsSync(),
      isTrue,
    );
    expect(
      Directory(p.join(targetProfile, 'node_modules', 'old-plugin')).existsSync(),
      isFalse,
    );
    expect(File(p.join(targetProfile, 'old.txt')).existsSync(), isTrue);
    expect(
      File(p.join(targetHome, 'settings.yaml')).readAsStringSync(),
      'theme: dark',
    );
    expect(
      File(p.join(targetHome, 'dsh-pet', 'main-config.jsonc')).readAsStringSync(),
      '{"pet":"cat"}',
    );
    expect(
      File(p.join(targetHome, 'storages', 'keep.json')).readAsStringSync(),
      '{"keep":true}',
    );

    expect(importResult.backupPath, isNotNull);
    expect(File(importResult.backupPath!).existsSync(), isTrue);
    final List<String> backupNames = zipNames(importResult.backupPath!);
    expect(backupNames, contains('home/settings.yaml'));
    expect(backupNames, contains('profile/web/package.json'));
    expect(backupNames, contains('dsh-control.json'));

    final Archive backupArchive =
        ZipDecoder().decodeStream(InputFileStream(importResult.backupPath!));
    final ArchiveFile settingsEntry = backupArchive.firstWhere(
      (ArchiveFile e) => e.name.replaceAll('\\', '/') == 'home/settings.yaml',
    );
    expect(utf8.decode(settingsEntry.content), 'theme: old');

    // Config-only package: existing node_modules must be left untouched.
    final String configOnlyZip = p.join(transferRoot, 'out', 'config-only.zip');
    final ConfigExportOptions configOnlyOptions = ConfigExportOptions()
      ..includePlugins = false
      ..includeControllerConfig = false;
    final ConfigExportResult configOnlyResult = await ConfigTransfer.export(
      exportConfig,
      exportConfigPath,
      configOnlyZip,
      configOnlyOptions,
      dshHomeOverride: fakeHome,
    );
    expect(configOnlyResult.includesPlugins, isFalse);
    expect(configOnlyResult.includesControllerConfig, isFalse);

    final ConfigImportResult configOnlyImport = await ConfigTransfer.import(
      importConfig,
      importConfigPath,
      configOnlyZip,
      backupDir,
      dshHomeOverride: targetHome,
    );
    expect(configOnlyImport.restoredPlugins, isFalse);
    expect(configOnlyImport.controllerConfigApplied, isFalse);
    expect(
      File(p.join(targetProfile, 'node_modules', '@test', 'plugin', 'package.json'))
          .existsSync(),
      isTrue,
    );
    expect(
      configOnlyImport.warnings.any((String w) => w.contains('不含插件文件')),
      isTrue,
    );
  });

  test('legacy profile layout imports', () async {
    final String legacyZip = p.join(transferRoot, 'out', 'legacy.zip');
    Directory(p.dirname(legacyZip)).createSync(recursive: true);

    final ZipFileEncoder encoder = ZipFileEncoder();
    encoder.create(legacyZip);
    encoder.addArchiveFile(ArchiveFile.string(
      'manifest.json',
      '{"exportedAt":"2026-01-01T00:00:00Z","dsh":{"profile":"web","version":"0.0.0"}}',
    ));
    encoder.addArchiveFile(ArchiveFile.string(
      'web/package.json',
      '{"name":"legacy","dependencies":{"legacy-plugin":"1.0.0"}}',
    ));
    encoder.addArchiveFile(
      ArchiveFile.string('web/cordis.yml', 'plugins: {legacy: {}}'),
    );
    encoder.addArchiveFile(ArchiveFile.string(
      'web/node_modules/legacy-plugin/package.json',
      '{"name":"legacy-plugin"}',
    ));
    await encoder.close();

    final ConfigImportPlan legacyPlan = await ConfigTransfer.inspect(legacyZip);
    expect(legacyPlan.layout, 'legacy-profile');
    expect(legacyPlan.profile, 'web');
    expect(legacyPlan.includesPlugins, isTrue);

    final String legacyHome = p.join(transferRoot, 'home-c');
    Directory(legacyHome).createSync(recursive: true);

    final DshConfig importConfig = DshConfig(
      workingDirectory: tempRoot.path,
      dshArgs: <String>['web', '--no-open'],
    );
    final String importConfigPath = p.join(transferRoot, 'controller-b.json');
    importConfig.save(importConfigPath);

    await ConfigTransfer.import(
      importConfig,
      importConfigPath,
      legacyZip,
      p.join(transferRoot, 'backups'),
      dshHomeOverride: legacyHome,
    );

    expect(
      File(p.join(legacyHome, 'profiles', 'web', 'package.json')).existsSync(),
      isTrue,
    );
    expect(
      File(p.join(legacyHome, 'profiles', 'web', 'node_modules', 'legacy-plugin',
              'package.json'))
          .existsSync(),
      isTrue,
    );
  });

  test('path traversal entries are rejected and nothing is written', () async {
    final String evilZip = p.join(transferRoot, 'out', 'evil.zip');
    Directory(p.dirname(evilZip)).createSync(recursive: true);

    final ZipFileEncoder encoder = ZipFileEncoder();
    encoder.create(evilZip);
    encoder.addArchiveFile(ArchiveFile.string('../evil.txt', 'evil'));
    await encoder.close();

    await expectLater(
      ConfigTransfer.inspect(evilZip),
      throwsA(isA<ConfigTransferException>()),
    );
    expect(File(p.join(transferRoot, 'evil.txt')).existsSync(), isFalse);
  });

  test('invalid dsh-control.json is rejected during inspect', () async {
    final String badConfigZip = p.join(transferRoot, 'out', 'bad-config.zip');
    Directory(p.dirname(badConfigZip)).createSync(recursive: true);

    final ZipFileEncoder encoder = ZipFileEncoder();
    encoder.create(badConfigZip);
    encoder.addArchiveFile(
      ArchiveFile.string('dsh-control.json', '{ not valid json'),
    );
    await encoder.close();

    await expectLater(
      ConfigTransfer.inspect(badConfigZip),
      throwsA(isA<ConfigTransferException>()),
    );
  });
}
