# DSH 控制器

DSH 控制器是一个用 Flutter 编写的 Windows 桌面程序，用于管理本机的 DeepSeek Harness（DSH）服务。它提供启动、停止、重启 DSH，查看运行日志，一键部署运行环境，安装插件市场，以及导入导出配置等功能。

本项目是原 WinForms 版 DSH 控制器的 Flutter 重写版本，配置文件格式和命令行参数与原版保持兼容。

## 功能

### 控制台

- 启动、停止、重启 DSH。
- 显示当前状态、进程 ID、服务地址和工作目录。
- 开启/关闭、重启和打开页面按钮集中在控制台右上角的服务卡片内；仪表盘固定顶部展示统计卡片，不滚动，也不显示工作目录板块和重复的服务卡片。工作目录的更改与资源管理器打开入口位于「DSH管理」页和「设置」页。
- 如果配置地址上已有外部启动的 DSH，程序只监控状态，不接管该进程。

### DSH管理

- 更改 DSH 的默认工作目录（新会话的默认工作区），或在资源管理器中打开当前工作目录。
- 在托管目录（默认 `%LOCALAPPDATA%\DshControl\runtime`）准备 Node.js、pnpm 和 `@deepseek-ai/dsh`。
- 可选择同时安装 DSH 插件市场 `dshmarket`。
- 完成后自动把 Node 路径和 DSH 脚本路径写回 `dsh-control.json`。

### 运行日志

- 显示完整运行日志，可清空界面显示，日志文件保留。
- 日志文件按天写入 `%LOCALAPPDATA%\DshControl\logs\dsh-control-yyyyMMdd.log`。

### 设置

- 外观：深色、浅色、跟随系统，切换时整窗颜色渐变。
- 开机自启：登录 Windows 时自动启动本程序并启动 DSH。
- 路径：查看配置文件位置，打开工作目录。
- 配置迁移：导出、导入 `.zip` 配置包，可按项勾选需要导出或导入的配置。
- 窗口：隐藏到托盘，退出并关闭 DSH。

### 托盘与后台

- 关闭窗口时隐藏到系统托盘，DSH 继续运行；双击托盘图标恢复主窗口。
- 右键托盘菜单可控制 DSH 的开启、关闭、重启，切换开机自启，打开或更改工作目录，执行一键部署、安装插件市场、配置迁移，以及退出程序。
- 单实例运行，重复启动会唤醒已运行的实例。
- 退出时结束托管的 DSH 进程树。

## 环境要求

- Windows 10 或 Windows 11（x64）
- Flutter SDK（Dart `^3.13.5`）
- 运行 DSH 需要 Node.js；如果本机没有合适版本，可以在“DSH管理”中一键部署自动安装

## 构建

```powershell
flutter pub get
flutter run -d windows
flutter build windows --release
```

release 产物位于 `build\windows\x64\runner\Release\dsh_control_flutter.exe`，分发时需要包含整个 release 目录。

## 使用

1. 运行 `dsh_control_flutter.exe`。首次启动会在程序同目录生成 `dsh-control.json`。
2. 如果本机尚未安装 DSH，先进入“DSH管理”页面。
3. 回到“控制台”点击“开启 DSH”，就绪后点击“打开页面”在浏览器中访问 Web UI。

命令行参数：

| 参数 | 说明 |
| --- | --- |
| `--config <路径>` | 使用指定的配置文件，默认为程序同目录下的 `dsh-control.json` |
| `--autostart` | 启动后隐藏到托盘，用于 Windows 开机自启 |

## 配置文件

`dsh-control.json` 位于程序同目录，字段如下：

| 字段 | 说明 | 默认值 |
| --- | --- | --- |
| `WorkingDirectory` | DSH 的启动工作目录 | 当前用户主目录 |
| `DshArgs` | 启动 DSH 使用的参数 | `["web", "--no-open"]` |
| `DshUrl` | DSH Web UI 地址 | `http://127.0.0.1:3080` |
| `NodePath` | 指定 `node.exe`，留空自动查找 | 空 |
| `DshScriptPath` | 指定 DSH 启动脚本（`lib\bin.js`、`dsh.cmd`、`dsh.exe`、`dsh.ps1`），留空自动查找 | 空 |
| `DshHome` | 指定 DSH_HOME，留空使用默认位置 | 空 |

配置包说明：

- 导出和导入时可按项勾选配置（Profile 配置文件、插件清单、全局设置、插件配置、控制器配置）；不包含会话、附件和 `.env`、`.credentials.yaml` 等密钥文件。
- 导出插件时只输出已安装插件的 npm 包名（`plugins.json`），不打包 `node_modules`；导入时勾选插件会按 npm 包名自动调用 DSH 安装插件（需要网络连接与可用的 DSH/Node.js 环境）。
- 导入确认摘要会按实际勾选项提示是否更新控制器配置（未勾选 `dsh-control.json` 时保留本机当前配置）。
- 导入前会自动停止 DSH 并备份当前配置；单个插件安装失败不会中断其余配置的导入，完成后会弹出警告并列出失败包名，详情见运行日志。

## 环境变量

| 变量 | 说明 |
| --- | --- |
| `DSH_HOME` | DSH 数据目录，配置文件中未指定 `DshHome` 时生效 |
| `DSH_CONTROL_RUNTIME_ROOT` | 覆盖托管运行时目录，默认 `%LOCALAPPDATA%\DshControl\runtime` |

## 程序数据

| 内容 | 位置 |
| --- | --- |
| 控制器配置 | 程序同目录 `dsh-control.json` |
| 界面设置 | `%LOCALAPPDATA%\DshControl\ui-settings.json` |
| 运行日志 | `%LOCALAPPDATA%\DshControl\logs\dsh-control-yyyyMMdd.log` |
| 配置备份 | `%LOCALAPPDATA%\DshControl\backups\pre-import-yyyyMMdd-HHmmss.zip` |
| 崩溃日志 | 程序同目录 `dsh-control-crash.log` |

## 开发

项目使用 Flutter 的 Windows 桌面目标，主要依赖 `window_manager`、`tray_manager`、`win32`、`ffi`、`http`、`archive`、`path`。

```powershell
flutter analyze
flutter test
flutter build windows --release
```

开发注意事项：

- 当前测试套件共 72 个用例（包含仅 Windows 运行的 `SingleInstance` 双进程激活集成测试）。
- 中文窗口标题在原生层 `windows/runner/main.cpp` 中设置，并由 `windows/runner/CMakeLists.txt` 启用 `/utf-8` 编译；请勿改用 `windowManager.setTitle`（非 GBK 代码页下会出现 ANSI 乱码）。
- 详细的踩坑记录、架构对照与 Hyper-V 虚拟机端到端测试流程见 [HANDOVER.md](HANDOVER.md)。

目录结构：

```
lib/
  main.dart       程序入口、单实例、窗口初始化、崩溃日志
  models/         控制器配置与界面设置
  services/       DSH 进程控制、部署、配置导入导出、启动计划、开机自启等
  ui/             界面、主题、托盘、对话框
test/             单元测试、界面测试与 Windows 集成测试
tool/rdp/         Hyper-V 虚拟机 RDP 自动化部署与测试脚本
windows/          Windows 平台工程
```
