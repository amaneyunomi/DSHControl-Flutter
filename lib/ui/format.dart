import '../services/config_transfer.dart';

/// Port of `MainForm.FormatSize`.
String formatSize(int bytes) {
  if (bytes < 1024) {
    return '$bytes B';
  }
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

/// Port of `MainForm.BuildImportSummary`.
String buildImportSummary(
  ConfigImportPlan plan,
  String currentProfile,
  String targetHome, {
  Set<String>? selectedItems,
}) {
  final StringBuffer buffer = StringBuffer();
  void line(String text) {
    buffer.write(text);
    buffer.write('\n');
  }

  line('配置包：${plan.archivePath}');
  line('Profile：${plan.profile}');
  line('目标 DSH_HOME：$targetHome');
  final String? dshVersion = plan.dshVersion;
  if (dshVersion != null && dshVersion.isNotEmpty) {
    line('DSH 版本：$dshVersion');
  }
  final String? exportedAt = plan.exportedAt;
  if (exportedAt != null && exportedAt.isNotEmpty) {
    line('导出时间：$exportedAt');
  }
  final List<ConfigMigrationItem> selected = plan.items
      .where(
        (ConfigMigrationItem item) =>
            selectedItems == null || selectedItems.contains(item.id),
      )
      .toList();
  line('将导入 ${selected.length} / ${plan.items.length} 项配置：');
  for (final ConfigItemGroup group in ConfigItemGroup.values) {
    final List<ConfigMigrationItem> groupItems = selected
        .where((ConfigMigrationItem item) => item.group == group)
        .toList();
    if (groupItems.isEmpty) {
      continue;
    }
    line('  ${group.title}：${groupItems.map((i) => i.label).join("、")}');
  }
  line('文件数：${plan.fileCount}（解压后约 ${formatSize(plan.uncompressedBytes)}）');
  line(
    selected.any((i) => i.id == 'plugins')
        ? '插件：${plan.pluginPackages.length} 个 npm 包（${plan.pluginPackages.join("、")}），导入时自动安装'
        : '插件：不导入（配置包中记录 ${plan.pluginPackages.length} 个 npm 包）',
  );
  final bool controllerSelected =
      plan.includesControllerConfig &&
      selected.any((i) => i.id == 'dsh-control.json');
  line(
    controllerSelected
        ? '包含控制器配置（dsh-control.json），导入后会更新本程序的启动配置。'
        : plan.includesControllerConfig
        ? '未勾选控制器配置，将保留本程序当前的启动配置。'
        : '不含控制器配置，将保留本程序当前的启动配置。',
  );
  if (plan.layout == 'legacy-profile') {
    line('检测到旧格式配置包（profile 文件位于压缩包根目录），将按兼容模式导入。');
  }
  if (!controllerSelected &&
      plan.profile.toLowerCase() != currentProfile.toLowerCase()) {
    line(
      '注意：配置包的 profile 为 “${plan.profile}”，当前控制器使用的是 “$currentProfile”，'
      '导入将无法进行，请先调整控制器配置。',
    );
  }

  return buffer.toString().trimRight();
}
