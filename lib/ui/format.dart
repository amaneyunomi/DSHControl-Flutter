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
  String targetHome,
) {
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
  line('文件数：${plan.fileCount}（解压后约 ${formatSize(plan.uncompressedBytes)}）');
  line(
    plan.includesPlugins
        ? '包含插件文件（node_modules），清单中的依赖数：${plan.pluginCount}'
        : '不含插件文件，清单中的依赖数：${plan.pluginCount}',
  );
  line(
    plan.includesControllerConfig
        ? '包含控制器配置（dsh-control.json），导入后会更新本程序的启动配置。'
        : '不含控制器配置，将保留本程序当前的启动配置。',
  );
  if (plan.layout == 'legacy-profile') {
    line('检测到旧格式配置包（profile 文件位于压缩包根目录），将按兼容模式导入。');
  }
  if (!plan.includesControllerConfig &&
      plan.profile.toLowerCase() != currentProfile.toLowerCase()) {
    line(
      '注意：配置包的 profile 为 “${plan.profile}”，当前控制器使用的是 “$currentProfile”，'
      '导入将无法进行，请先调整控制器配置。',
    );
  }

  return buffer.toString().trimRight();
}
