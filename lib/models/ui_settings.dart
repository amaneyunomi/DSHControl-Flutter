import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// 外观主题模式：深色 / 浅色 / 跟随系统。
enum AppThemeMode { dark, light, system }

/// 界面外观设置的持久化（与控制器配置分开存放，保持配置文件的可移植性）。
///
/// JSON 形状：`{"ThemeMode": "dark" | "light" | "system"}`。
/// 任何读取失败（文件缺失、无法读取、JSON 非法、取值未知）都回退到深色，
/// 并且任何方法都不会抛出异常。
class UiSettings {
  const UiSettings._();

  /// 配置文件默认位置：`%LOCALAPPDATA%\DshControl\ui-settings.json`。
  static String get defaultPath {
    final String? localAppData = Platform.environment['LOCALAPPDATA'];
    final String base = (localAppData != null && localAppData.isNotEmpty)
        ? localAppData
        : Directory.systemTemp.path;
    return p.join(base, 'DshControl', 'ui-settings.json');
  }

  /// 同步读取外观设置；任何异常都回退到 [AppThemeMode.dark]。
  static AppThemeMode load([String? path]) {
    final String target = path ?? defaultPath;
    try {
      final File file = File(target);
      if (!file.existsSync()) {
        return AppThemeMode.dark;
      }
      final String raw = file.readAsStringSync();
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return AppThemeMode.dark;
      }
      return parseMode(decoded['ThemeMode']);
    } catch (_) {
      return AppThemeMode.dark;
    }
  }

  /// 写入外观设置；目录不存在时创建，IO 错误一律吞掉。
  static void save(AppThemeMode mode, [String? path]) {
    final String target = path ?? defaultPath;
    try {
      final File file = File(target);
      final Directory dir = file.parent;
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
      file.writeAsStringSync('${jsonEncode(<String, String>{'ThemeMode': mode.name})}\n');
    } catch (_) {
      // 外观设置写不进去不影响使用，下次启动回退到深色。
    }
  }

  /// 把存储里的字符串解析成枚举；未知取值回退到深色。
  static AppThemeMode parseMode(Object? value) {
    for (final AppThemeMode mode in AppThemeMode.values) {
      if (mode.name == value) {
        return mode;
      }
    }
    return AppThemeMode.dark;
  }
}
