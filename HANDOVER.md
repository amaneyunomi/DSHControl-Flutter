# DSH 控制器 Flutter 版 — 项目交接文档（给 Gemini Helium）

> 交接日期：2026-12-24
> 项目目录：`E:\project\dsh-control-flutter`
> 对标原版：`E:\project\dsh-control`（C# WinForms / .NET 10，不是 IntelliJ/Java 项目）
> 远程仓库：`https://github.com/amaneyunomi/DSHControl-Flutter.git`

---

## 0. 一句话现状与接手第一件事

这是一个**功能已基本对齐 C# WinForms 原版、已在真机/虚拟机做过一轮端到端验证、但仍有大量改动未提交 git** 的 Flutter Windows 桌面项目。

**接手后请按顺序先做这 3 件事：**

1. `cd E:\project\dsh-control-flutter && git status && git diff --stat`：当前 `main` 分支 HEAD 仍停在 `6d06d60 Initial commit`（与 `origin/main` 一致），工作区有 **15 个已跟踪文件被修改（约 +1464 / -291 行）+ 1 个未跟踪测试文件 + 未跟踪的 `HANDOVER.md` 和 `tool/rdp/`**。这些改动包含了配置迁移勾选、部署增强、UI 调整和本轮 bug 修复，**尚未 commit、尚未 push**。请先审阅 diff 并提交推送，避免后续工作丢失或基线混乱。
2. 跑一遍基线确认环境正常：`flutter analyze`（当前 0 issues）、`flutter test`（当前 **68 个测试全部通过**）、`flutter build windows --release`（约 24 秒）。
3. **明确测试分工（重要）**：宿主机（开发机 `E:\project\dsh-control-flutter`）只负责改代码、`flutter analyze` / `flutter test` 和编译 Release；**后续所有真机/端到端/UI 测试都在测试虚拟机 `172.18.10.2` 内运行**，不要在本机跑被测 Release 程序做测试。连接信息、免密凭据、文件传输和自动化部署流程见 **第 7 节**，RDP 点击脚本见 **第 8 节**。
4. 阅读本文第 4 节「核心机制与踩坑记录」和第 7 节「测试环境、虚拟机连接信息与运行安全边界」，尤其是**中文标题必须用原生 C++ 设置、本机 `127.0.0.1:3080` 是宿主自己的 DSH 服务、绝不要在宿主机乱杀 `node.exe`**这几条。

---

## 1. 项目背景与产品行为

### 1.1 做什么

DSH 控制器是一个 Windows 托盘常驻工具，管理本机 DeepSeek Harness（`@deepseek-ai/dsh` CLI 的 `web` 服务）：

- **控制台**：启动/停止/重启 DSH、状态卡片（运行状态/端口/日志行数/开机自启）、打开 Web 页面、在资源管理器打开工作目录、隐藏到托盘、退出并关闭 DSH。
- **外部 DSH 不接管**：如果配置的 `DshUrl`（默认 `http://127.0.0.1:3080`）上已经有别人启动的 DSH 在跑，控制器进入 `DshState.external` 只监控状态，不接管进程；此时 `stop()` 不会杀外部进程（`_session == null` 直接返回）。要启动自己的实例，得先关掉占用 3080 的外部实例或改配置里的 `DshUrl`。
- **DSH 管理**：更改 DSH 默认工作目录（新会话工作区）、一键部署托管运行时（自动下载匹配 Node.js、pnpm、`@deepseek-ai/dsh`，可选装 `dshmarket` 插件市场），部署后把 `NodePath` 和 `DshScriptPath` 写回 `dsh-control.json`。
- **运行日志**：彩色分级显示、`清空日志` 只清界面不清磁盘文件。磁盘日志在 `%LOCALAPPDATA%\DshControl\logs\dsh-control-yyyyMMdd.log`。
- **设置**：深色 / 浅色 / 跟随系统（切换有渐变过渡）；开机自启（写注册表 Run 键，`--autostart`）；导出/导入 `.zip` 配置包（可按 5 组勾选项，插件只导出 npm 包名到 `plugins.json`，导入时调 DSH 命令自动安装，导入前自动备份）。
- **托盘与生命周期**：点窗口 X 隐藏到托盘（DSH 继续跑）；双击托盘图标恢复窗口；托盘菜单有完整的启动/停止/重启/自启/导出/导入/部署/退出命令；单实例运行，重复启动唤醒已有窗口；`--autostart` 参数表示静默启动到托盘并自动启动 DSH。

### 1.2 与 WinForms 原版的对应关系

原版位于 `E:\project\dsh-control`，源码在 `src\DshControl\*.cs`，测试在 `tests\DshControl.Smoke`。Flutter 代码注释里大量保留了 `Program.Main`、`MainForm.InitializeForm` 等原版出处标记，改行为时可对照原版 `.cs` 文件：

| WinForms 原版 (`src\DshControl\`) | Flutter 对应文件 | 说明 |
| --- | --- | --- |
| `Program.cs` + `MainForm` 构造与初始化 | `lib/main.dart` | `runZonedGuarded`、崩溃日志、命令行解析、单实例、窗口初始化、`_MainWindowListener` |
| `DshConfig.cs` | `lib/models/dsh_config.dart` | `dsh-control.json` 读写，支持去注释解析 |
| 界面主题设置持久化 | `lib/models/ui_settings.dart` | `%LOCALAPPDATA%\DshControl\ui-settings.json`（`{"ThemeMode":"dark"\|"light"\|"system"}`） |
| `DshController.cs` | `lib/services/dsh_controller.dart` | 进程生命周期、就绪探测、URL 解析、日志事件、状态机 |
| `LaunchPlan.cs` | `lib/services/launch_plan.dart` | 解析 `DshScriptPath`（`.js`/`.cmd`/`.ps1`/`.exe`/shim）生成启动命令 |
| `JobObject.cs` | `lib/services/job_object.dart` | Win32 Job Object，`KILL_ON_JOB_CLOSE`，防孤儿 node 进程 |
| `AutoStartManager.cs` | `lib/services/autostart.dart` | 注册表 `HKCU\Software\Microsoft\Windows\CurrentVersion\Run` 值 `DshControl` |
| `DshDeployer.cs` | `lib/services/dsh_deployer.dart` | 托管 Node/pnpm/DSH/dshmarket 下载安装（约 49KB，最大服务模块之一） |
| `ConfigTransfer.cs` + `ConfigExportOptionsDialog` | `lib/services/config_transfer.dart` + `lib/ui/dialogs.dart` | 配置包导出/导入/插件重装（`config_transfer.dart` 约 69KB，含 5 组 `ConfigItemGroup`） |
| `DeployOptionsDialog.cs` | `lib/ui/dialogs.dart`（`DeployOptionsDialog`） | 一键部署确认对话框（Flutter 自绘，含 dshmarket 复选框） |
| `MainForm.cs` | `lib/ui/main_form.dart` + `lib/ui/main_form_model.dart` | 页面 Widget 与业务 ViewModel（`MainFormModel extends ChangeNotifier`） |
| `StatusBadge.cs` | `lib/ui/status_badge.dart` | 状态徽章 |
| 原生消息框 / 文件对话框 | `lib/ui/native_dialogs.dart` | 直接调 Win32 `GetSaveFileNameW`、`GetOpenFileNameW`、`SHBrowseForFolder`、`MessageBoxW`、`ShellExecuteW` |
| 托盘图标与菜单 | `lib/ui/tray.dart` | `tray_manager` + 动态绘制 32x32 状态图标 |

---

## 2. 开发环境与技术栈

- **Flutter**：`3.47.7` stable（revision `abaf9c5237`），**Dart `3.13.5`**（`pubspec.yaml` 要求 `sdk: ^3.13.5`）。目标平台**仅 Windows x64**。
- **关键依赖（`pubspec.yaml`）**：
  - `window_manager: ^0.6.0` —— **重要**：本项目用的是 `package:window_manager/legacy.dart` 的旧版 `windowManager` 顶层对象，不是 0.6 新引入的 multi-window `windowing.dart`。其内部底层是 `nativeapi_flutter-0.5.10` 的纯 Dart FFI 绑定，`generated_plugin_registrant.cc` 的 `RegisterPlugins` 为空，**没有原生 C++ 插件通道**。
  - `tray_manager: ^0.8.3` —— 代码里用的是 `trayManager.trayIcon` 的 `native.TrayIcon` API（监听 `native.TrayIconDoubleClickedEvent`），不是老版 `TrayManager` 实例 API。
  - `win32: ^6.4.0`、`ffi: ^2.2.0` —— `PCWSTR` 在 win32 6.4.0 中是 `extension type const PCWSTR(Pointer<Utf16> _)`，用 `'文本'.toNativeUtf16()` 赋值或包 `PCWSTR(ptr)`；调用 Win32 接口尽量用 `*W` 版本。
  - `http: ^1.7.0`、`archive: ^4.7.1`、`path: ^1.9.1`。
- **版本号两处独立**：`pubspec.yaml` 是 `version: 1.0.0+1`，而界面左下角和「关于」卡片显示的版本号来自 `lib/ui/main_form.dart:14` 硬编码的 `const String kAppVersion = '1.0.0'`（测试断言 `'v1.0.0'`），升版本号时两处都要改。
- **测试**：`flutter_test` + `test`（`test/` 下 13 个测试文件）。`MainFormModel` 通过注入 `DialogHost`（接口在 `lib/ui/dialogs.dart`，默认实现 `NavigatorDialogHost`）隔离对话框，单测里用 fake host。

---

## 3. 架构与关键目录

```
lib/
  main.dart                       入口：runZonedGuarded 建 Zone、ensureInitialized、Semantics、崩溃日志、SingleInstance、首帧后窗口 setup、_MainWindowListener
  models/
    dsh_config.dart               DshConfig（PascalCase JSON 字段，loadOrCreate/parse/normalize/save）
    ui_settings.dart              AppThemeMode { dark, light, system } 持久化
  services/
    dsh_controller.dart           DshController：DshState { stopped, starting, running, stopping, restarting, external }
                                  LogLevel { app, success, warning, error, output, errorOutput }
                                  _startCore/_stopCore/_waitForReady/_isUrlReachable/_killProcessTree，内部 _Mutex 串行化
    launch_plan.dart              LaunchPlan.resolve(config) 解析 node + 脚本 + 包装器命令行
    job_object.dart               JobObject.tryCreateFor(pid/processHandle)：LimitFlags 偏移 16、KillOnJobClose = 0x2000
    autostart.dart                AutoStartManager：buildCommand 生成 "<exe>" --autostart，写 Run 键
    dsh_deployer.dart             DshDeployer：deploy(config, options)、installPluginMarket、installPlugins
                                  marketPackage = 'dshmarket'，环境变量 DSH_CONTROL_RUNTIME_ROOT 可覆盖默认 %LOCALAPPDATA%\DshControl\runtime
    config_transfer.dart          ConfigTransfer：getDshHome、getProfileName、scanExportItems、export、inspect、import
                                  安全上限 maxEntries=250000、maxUncompressedBytes=8GB
                                  排除 .env / .credentials.yaml / 会话 / 附件等敏感或大体积数据
                                  备份目录 %LOCALAPPDATA%\DshControl\backups
    single_instance.dart          SingleInstance（Win32 Mutex + Event，见 4.2）
  ui/
    main_form_model.dart          MainFormModel（约 1176 行，业务中枢）：所有按钮/托盘动作的最终实现，日志缓冲与落盘
    main_form.dart                4 个页面 DshPage（控制台/DSH管理/运行日志/设置）+ 侧边栏 _Sidebar
    dialogs.dart                  ExportOptionsDialog / ImportOptionsDialog / DeployOptionsDialog（自绘勾选列表）
    native_dialogs.dart           Win32 原生文件/目录/消息框 + ShellExecuteW（注意 filter 要把 `|` 转成 `\u0000` 再加 `\u0000\u0000`）
    tray.dart                     TrayHost：init/applyState/updateMenu/destroy，双击托盘图标回调显示窗口
    theme.dart / widgets.dart     DshPalette（dark/light ThemeExtension）、DshTheme 尺寸常量、自绘按钮/复选框组件
    log_panel.dart / status_badge.dart / format.dart
test/                             13 个测试文件（共 68 个用例）
windows/runner/                   C++ Win32 壳：main.cpp、flutter_window.cpp、win32_window.cpp、CMakeLists.txt
tool/rdp/                         本次整理入库的 RDP 自动化测试脚本（原散落于被 gitignore 的 build/rdp/）
```

### 3.1 `dsh-control.json` 字段与读取规则

`DshConfig`（`lib/models/dsh_config.dart`）共 6 个键，**落盘为 PascalCase**，与 C# 版互通：

| JSON 键 | Dart 字段 | 默认值与 normalize 规则 |
| --- | --- | --- |
| `WorkingDirectory` | `workingDirectory` | 默认空，空时回退 `USERPROFILE`（新配置首次创建即写入 `USERPROFILE`） |
| `DshArgs` | `dshArgs` | 默认 `['web', '--no-open']`；过滤空白项，全空时回退默认 |
| `DshUrl` | `dshUrl` | 默认 `http://127.0.0.1:3080`；非 http/https 或无 host 时强制回退默认 |
| `NodePath` | `nodePath` | 可空；空则自动探测 node.exe |
| `DshScriptPath` | `dshScriptPath` | 可空；支持 `lib\bin.js` / `dsh.cmd` / `dsh.exe` / `dsh.ps1` 等 |
| `DshHome` | `dshHome` | 可空；非空则作为子进程 `DSH_HOME` 环境变量覆盖 |

- 默认路径：`p.join(p.dirname(Platform.resolvedExecutable), 'dsh-control.json')`——即 **exe 所在目录**，不是当前工作目录（`dsh_config.dart:36-37`）。可用命令行 `--config <路径>` 覆盖。
- 兼容解析：读键名不区分大小写；自动剥离 `//`、`/* */` 注释和 JSON 尾逗号（`_stripJsonComments`，`dsh_config.dart:159-202`）。

### 3.2 当前「控制台」（仪表盘）页面结构与重复入口

> 后续布局调整计划已单独写在仓库根目录 **`plan.md`**，改动前先读它。本节记录改动前的现状。

`_DashboardPage`（`lib/ui/main_form.dart:311-332`）目前是 `SingleChildScrollView`，自上而下三块：

1. `_HeaderCard`（336-437）：左侧依次是徽章/标题/工作目录 `DshPill` 组成的 `Wrap`、大字 `服务地址：...`、底部行 `工作目录：... | 进程 PID：...`；右侧只有一个 `DshPrimaryButton`：停止态显示「开启 DSH」，其余状态显示「关闭 DSH」。
2. `_StatRow`（440-501）：4 个等宽 `DshStatTile`——运行状态、服务端口、日志行数（`model.lines.length`，含已清空占位提示）、开机自启。
3. `_ActionsGrid`（505-571）+ `_GroupCard`（574-595，**`_GroupCard` 仅被 `_ActionsGrid` 使用**）：
   - 左卡 `caption: '工作目录'`：只有一个按钮「在资源管理器中打开」。
   - 右卡 `caption: '服务'`：四个按钮「重启 DSH」「打开页面」「隐藏到托盘」「退出并关闭 DSH」。

**重复/备用的功能入口（删仪表盘卡片时功能不会丢，核对用）**：

- 「隐藏到托盘」和「退出并关闭 DSH」：在「设置」页「窗口」卡片完整保留（`main_form.dart:833-846`）；窗口右上角 X 按钮同样触发 `hideToTray`；退出在托盘菜单也有。
- 「在资源管理器中打开」（工作目录）：「DSH管理」页工作目录卡片（`main_form.dart:641-648`）有同名按钮，「设置」页「路径」卡片的工作目录行（780-788）点击也可打开，托盘菜单也有对应项。
- 「打开页面」：外部 DSH（`DshState.external`）时，页面顶部横幅 `DshBanner`（`main_form.dart:98-106`）自带一个「打开页面」按钮——若右上角再加「打开页面」，external 状态下屏幕上会同时存在两个「打开页面」文本（widget 测试断言 `findsOneWidget` 时要注意区分状态）。
- 托盘菜单项（`TrayMenuState`，`main_form_model.dart:205-220`）：有启动/停止/重启、开机自启、打开/更改工作目录、导出/导入、一键部署、退出等命令，**没有「打开页面」菜单项**。

---

## 4. 核心机制与踩坑记录（改动这些地方前必读）

### 4.1 窗口标题中文乱码（本轮已修复）

- **症状**：英文 Windows 上标题显示 `DSH ???`。
- **根因**：`windowManager.setTitle(...)`（`window_manager` legacy → `nativeapi_flutter`）内部用 ANSI `SetWindowTextA` 语义传字符串，非 GBK 代码页下中文变 `?`。另外不要用 `win32.FindWindow` 找 `'FLUTTER_RUNNER_WIN32_WINDOW'`——实测它在该环境返回 hwnd=0（PowerShell `FindWindowW` 同样返回 0，但按 pid `EnumWindows` 能找到）。
- **当前实现（正确做法）**：标题在原生层一次写好，Dart 不再调用 `setTitle`：
  - `windows/runner/main.cpp`：`window.Create(L"DSH 控制器", origin, size)`
  - `windows/runner/CMakeLists.txt`：`target_compile_options(${BINARY_NAME} PRIVATE "/utf-8")`（确保 MSVC 把 UTF-8 源文件里的 `L"..."` 编译为正确 UTF-16）
- 如果以后需要动态改标题，用 `SetWindowTextW(hwnd, ...)`，不要走 `windowManager.setTitle`。

### 4.2 单实例激活失效（本轮已修复）

- **症状**：隐藏到托盘后再运行一次 exe，新进程退出但旧窗口没弹出来。
- **根因**：`lib/services/single_instance.dart` 里 `OpenEventW` 的 FFI 签名误写为 4 参数 `int Function(int, int, int, Pointer<Utf16>)`（多塞了一个参数），导致调用时 `lpName` 错位成了 NULL，`_openEvent` 永远返回 0。
- **当前实现**：`OpenEventW` 原生签名只有 3 个参数 `(DWORD dwDesiredAccess, BOOL bInheritHandle, LPCWSTR lpName)`，Dart 对应：
  `static final int Function(int, int, Pointer<Utf16>) _openEvent`
  调用：`_openEvent(_eventModifyState /* 0x0002 */, 0, name)`。
- **配套机制（别破坏）**：
  - Mutex：`Local\DshControl.SingleInstance`（`CreateMutexW(nullptr, 1, name)`，返回非 0 后看 `GetLastError()==183` 判断是否已存在）。
  - Event：`Local\DshControl.Activate`（`CreateEventW(nullptr, 0, 0, ...)` 自动重置；主实例用 300ms `Timer.periodic` 调 `WaitForSingleObject(_event, 0)` 轮询触发 `showFromTray`）。
  - 细节陷阱：必须先解析好 `_getLastError` 函数指针再调 `CreateMutexW`——FFI 懒加载 `lookupFunction` 自身会调 kernel32 把线程 last-error 清零（代码 60-63 行注释已写明）。

### 4.3 启动顺序与 Zone

- **Zone mismatch 白屏**：Flutter binding 必须在 `runZonedGuarded` 的同一个 Zone 里 `ensureInitialized()` 并 `runApp`（`lib/main.dart:56-61` 注释详细解释了原因）。改 `main` 结构时不要把 `ensureInitialized` 挪到 `runZonedGuarded` 外面。启动时还会调用 `SemanticsBinding.instance.ensureSemantics()` 保持语义树开启，供 Windows 讲述人 / UI Automation 读取控件（改 main 别误删）。
- **首帧后才动窗口尺寸/隐藏**：引擎拿到 view 之前 `setSize`/`hide` 会导致 Flutter view 尺寸为 0、白屏。因此 `main.dart` 里用 `addPostFrameCallback` 等 `firstFrame.future` 完成后才执行 `_applyWindowSetup` 和 `setPreventClose(true)`。
- **`--autostart` 多次 hide**：Windows runner 首帧渲染时仍会 show 一次窗口，所以 `--autostart` 下除了 setup 里 hide，还在 150ms / 600ms / 1500ms 定时补 `windowManager.hide()`（`_autostartHideDelays`）。不要为了“干净”删掉这些延迟隐藏。
- **关闭窗口 ≠ 退出程序**：`setPreventClose(true)` 拦截关闭，`_MainWindowListener.onWindowClose()` 转调 `model.hideToTray()`。真正退出走 `MainFormModel.exitApp()`：`controller.stop()` → `shutdown()`（释放托盘、单实例、JobObject 等）→ `windowManager.destroy()` → `exit(0)`。

### 4.4 进程树清理、原生对话框与日志上限

- `DshController` 启动子进程后会创建 `JobObject`（`job_object.dart` 私有常量 `_jobObjectLimitKillOnJobClose = 0x2000`，`JOBOBJECT_EXTENDED_LIMIT_INFORMATION` 结构长度 `_extendedLimitInfoSize = 144`，`LimitFlags` 偏移 `_limitFlagsOffset = 16`）绑定 DSH 进程；停止时优先 `job.terminate()`，否则 `_killProcessTree(pid)`，等待 8 秒未退出再强杀一次，再等 3 秒。这样 `node` 派生的子进程不会残留。公开构造入口是 `static JobObject? tryCreateFor(...)`（`job_object.dart:58`）。
- `NativeDialogs._nativeFilter` 把 WinForms 风格 `"DSH 配置包 (*.zip)|*.zip"` 用 `|` 拆成 Win32 `\0` 分隔格式，改这个函数时注意末尾双 NUL。`GetSaveFileNameW` / `GetOpenFileNameW` 的 `OPENFILENAME` 和各字符串缓冲区都用 `calloc` 分配并在 `finally` 中 `calloc.free` 释放。
- 日志内存与落盘（`main_form_model.dart:304-350`）：
  - 内存显示行列表 `_lines`：累计字符长度 `_logLength > 300000` 时触发 `_trimLog()`，删掉开头约 1/4 字符量的行，防止 node 狂刷日志撑爆内存——所以界面「日志行数」统计的是裁剪后的行数，不是进程累计输出行数。
  - 磁盘日志：UTF-8 无 BOM 追加写 `%LOCALAPPDATA%\DshControl\logs\dsh-control-yyyyMMdd.log`（按天分文件，写失败静默忽略）。「清空日志」（`clearLog`）只清 `_lines` 并追加一条提示，不删磁盘日志文件。

### 4.5 一键部署的下载源与网络要求

- Node 版本索引：拉取 `https://nodejs.org/dist/index.json`（`dsh_deployer.dart:590`），并根据 `@deepseek-ai/dsh` 的 `engines.node` 范围做兼容筛选（`isNodeVersionCompatible`，185 行）。
- Node 安装包镜像按序回退（`dsh_deployer.dart:743-745`）：`https://nodejs.org/dist` → `https://npmmirror.com/mirrors/node` → `https://mirrors.ustc.edu.cn/node`。
- DSH 最新版本号查询固定打官方 registry：`https://registry.npmjs.org/@deepseek-ai%2Fdsh/latest`（`dsh_deployer.dart:561`），**不走 npmmirror 镜像**——国内网络如果访问不了官方 npm registry，部署会在查版本这一步失败；插件安装（`dshmarket` 或导入时按包名装插件）同样走本机 DSH/npm 环境配置。
- 部署根目录默认 `%LOCALAPPDATA%\DshControl\runtime`，环境变量 `DSH_CONTROL_RUNTIME_ROOT` 可改到测试目录，避免覆盖现有可用运行时。

### 4.6 单元测试测不到的 FFI 签名问题

`OpenEventW` 这种原生 FFI 参数个数写错，`flutter analyze` 和 `flutter test`（68 个全过）都不会报错，只在真实 Windows 运行特定分支时暴露。**凡是改过 `job_object.dart`、`single_instance.dart`、`native_dialogs.dart`、`autostart.dart` 的原生调用签名，必须真机/VM 冒烟一次**，别只看单测绿。

---

## 5. 本轮已完成验证（含 VM 端到端结果）

测试机：局域网 Windows VM `172.18.10.2`（en-US 系统、界面中文，用户 `Tim Cook`），Release 部署在 `C:\dsh-test`，运行时位于 `C:\Users\Tim Cook\AppData\Local\DshControl\runtime`（Node v26.15.1 + `@deepseek-ai/dsh` 已就位）。当前仓库 `app.so` 与 VM 部署版 SHA256 一致（`fa6f5ac9...`）。

> 2026-12-24 08:46 在本机再次复跑验证：`flutter analyze` → `No issues found!`；`flutter test` → `+68: All tests passed!`。未提交的 15 个改动文件里包含 `README.md`（已同步改为「DSH管理」页名、按项勾选导入导出、`plugins.json` 只存包名并按包名安装插件的说明）。

| 功能点 | 结果 |
| --- | --- |
| 窗口标题显示「DSH 控制器」 | ✅ 已修复并截图确认 |
| 开启 DSH（原未运行时启动） | ✅ node 子进程启动，`http://127.0.0.1:3080` 就绪，徽章变「运行中」显示 PID |
| 重启 DSH / 关闭 DSH | ✅ 重启后 PID 变化；关闭后回到「未运行」 |
| 打开页面 | ✅ 系统默认浏览器（Chrome）打开带 token 的 Web UI |
| 隐藏到托盘（按钮 & 窗口 X） | ✅ 窗口消失，控制器进程与 DSH 均继续运行 |
| 托盘双击恢复窗口 | ✅ 显示窗口，气泡提示「DSH 控制器 · 运行中」 |
| 重复运行第二个实例唤出已隐藏窗口 | ✅ 修复 `OpenEventW` 后验证通过 |
| `--autostart` 启动 | ✅ 窗口保持隐藏，同时自动拉起 DSH |
| 退出并关闭 DSH | ✅ 控制器 `dsh_control_flutter.exe` 与其托管的 `node.exe` 全部退出；注册表 Run 项不被残留写入 |
| 运行日志与清空日志 | ✅ 清空后显示「日志显示已清空（日志文件保留）」，仅留这一条新记录 |
| 主题：深色 / 浅色 / 跟随系统 | ✅ 三档切换即时生效 |
| 开机自启勾选/取消 | ✅ 注册表 `HKCU\...\Run` 的 `DshControl = "...\dsh_control_flutter.exe" --autostart` 正确写入和删除 |
| 更改工作目录 / 在资源管理器中打开 | ✅ 分别弹出 Win32 Browse For Folder 和打开资源管理器对应目录 |
| 一键部署 DSH / 导出配置 / 导入配置 | ⚠️ 对话框均正常弹出（含勾选项、Win32 原生保存/打开框，默认文件名 `dsh-config-web-yyyyMMdd-HHmmss.zip`），但**未执行真实下载安装和 zip 落盘导入** |

---

## 6. 未完成与未验证清单（后续工作重点候选）

1. **配置导入/导出端到端未真跑**：`ConfigTransfer` 的 zip 生成、`inspect`、`import`、插件按包名自动安装虽然有较充分单测（`test/config_transfer_test.dart` 扩了 300+ 行），但没在 VM 上做「导出 → 改配置 → 导入还原」全链路验收。
2. **一键部署 & 安装 dshmarket 未做全新机实测**：只点了对话框没点「开始部署」。部署逻辑要联网拉 Node 发行版和 npm 包，建议用临时环境变量 `DSH_CONTROL_RUNTIME_ROOT` 指向空目录做一次干净安装验收，避免弄坏现有可用 runtime。
3. **托盘右键菜单未验证到**：自动化右击收在托盘溢出面板里的图标时，点击经常穿透到后面的 Chrome 页面弹出浏览器右键菜单，所以**「托盘右键菜单各项命令（启动/停止/部署/退出等）」还没实机点过**（菜单构建代码在 `lib/ui/tray.dart` + `MainFormModel.handleTrayCommand`）。托盘左键双击已验证可用。
4. **被 `taskkill /f` 强杀后托盘留幽灵图标**：这是 Windows 资源管理器自身行为（进程没机会 `NIM_DELETE`），正常点「退出」不会残留，无需当 bug 修，测试时别看花眼。
5. **未提交代码未推送远端**：见第 0 节，优先级最高。

---

## 7. 测试环境、虚拟机连接信息与运行安全边界（2026-12-24 08:50 复核）

> **给 Helium 的硬性规则**：之后的**测试工作一律在虚拟机 `172.18.10.2` 内运行**——凡是要启动被测 `dsh_control_flutter.exe`、拉起/停止/重启 DSH、验证开机自启、单实例、托盘、配置导入导出、一键部署等测试，全部在 VM 里做。
> 宿主机（开发机 `E:\project\dsh-control-flutter`）**只用于**编辑代码、`flutter analyze`、`flutter test` 和 `flutter build windows --release` 编译产物；**不要在宿主机本机启动 Release 程序做端到端测试**。

### 7.1 宿主机（开发机 `E:\project\dsh-control-flutter`）安全边界

- **本机 `127.0.0.1:3080` 正在跑一个外部 DSH 服务**：进程是 `node.exe`，命令行为 `"node" "C:\Users\kawai\AppData\Roaming\npm\\node_modules\@deepseek-ai\dsh\lib\bin.js" web`，打开页面 Chrome 标题为 `DSHControl — DeepSeek Harness`。**这就是宿主机用户正在使用的 DSH Web GUI（也很可能就是承载你 Gemini 会话的服务）——千万不要在本机用 `taskkill /f /im node.exe` 或杀掉监听 3080 的 PID！**
- 本机还开着一个 `dsh_control_flutter.exe`（截至 08:50 实测 PID 3468 仍在运行，路径 `E:\project\dsh-control-flutter\build\windows\x64\runner\Release\dsh_control_flutter.exe`，08:35 启动，窗口标题 `DSH 控制器`）。它读取同目录 `dsh-control.json`（`WorkingDirectory=C:\Users\kawai`，`DshUrl=http://127.0.0.1:3080`），处于**外部监控（external）状态**（`DshController` 不持有 `_session`，点停止/退出不会杀外部 3080 的进程）。它是宿主机现有的常驻实例，不需要动它，也不要把它当测试实例去点。
- 本机 UI 设置：`%LOCALAPPDATA%\DshControl\ui-settings.json` 当前为 `{"ThemeMode":"dark"}`。
- 万一用户明确要求在宿主机临时验证（非默认情况），也必须用 `--config` 指定独立配置文件并把 `DshUrl` 改成非 3080 端口（例如 `http://127.0.0.1:13080`）：`dsh_control_flutter.exe --config C:\path\to\test-config.json`，验证完立即退出并清理自启注册表。

### 7.2 测试虚拟机（VM）连接信息

| 项目 | 值 | 说明 |
| --- | --- | --- |
| 虚拟化平台 | **Hyper-V**（宿主机本地虚拟机） | 宿主机有 `vmwp.exe` 工作进程在运行；宿主机网卡 `vEthernet (NAT Network)` IP 为 `172.18.10.1`，VM 在 `172.18.10.x` 子网（VMware Workstation 目录虽存在，但这台不是 VMware 机器） |
| Guest IP / 主机名 | **`172.18.10.2`** | 网段内地址；NAT 下 IP 通常固定，重连后若不通用 `ping 172.18.10.2` 先确认 |
| RDP 端口 | **`3389`**（默认） | 2026-12-24 08:49 实测 ping 与 TCP 3389 均通 |
| 操作系统与语言 | Windows x64，**英文系统（en-US）**，中文显示正常 | 界面按钮、命令提示符等英文环境（VM 内跑的 Flutter 应用本身是中文界面，`.ps1` 中文乱码坑见下文） |
| 登录用户名 | **`Tim Cook`** | 本地账户，用户目录 `C:\Users\Tim Cook` |
| 登录密码 | **已保存在宿主机凭据管理器，免密自动登录** | `cmdkey /list:TERMSRV/172.18.10.2` 显示 `Type: Domain Password`、`User: Tim Cook`（Windows 凭据管理器只显示用户名不显示明文密码）。无需向用户索要明文密码；只有提示凭据错误时才请用户更新该凭据 |
| RDP 连接配置文件（必用） | **`E:\project\dsh-control-flutter\tool\rdp\vm.rdp`** | 本轮已从 `build\rdp\vm.rdp`（原件仍在，`build/` 被 gitignore）复制一份到 `tool/rdp/` 供版本管理 |

`vm.rdp` 完整内容（关键在 `drivestoredirect:s:*` 和 `username`）：

```ini
full address:s:172.18.10.2
username:s:Tim Cook
prompt for credentials:i:0
authentication level:i:0
enablecredsspsupport:i:1
drivestoredirect:s:*
redirectclipboard:i:1
screen mode id:i:2
use multimon:i:0
desktopwidth:i:1280
desktopheight:i:800
```

**连接方式与注意点：**

- 在**宿主机** PowerShell 启动连接：

  ```powershell
  Start-Process mstsc -ArgumentList 'E:\project\dsh-control-flutter\tool\rdp\vm.rdp'
  Start-Sleep -Seconds 8
  powershell -ExecutionPolicy Bypass -File E:\project\dsh-control-flutter\tool\rdp\list_rdp.ps1
  ```

- **优先用 `.rdp` 文件连接，不要裸跑 `mstsc /v:172.18.10.2`**：`vm.rdp` 里配好了 `drivestoredirect:s:*`（驱动器重定向，让 VM 能通过 `\\tsclient\E\...`、`\\tsclient\C\...` 直接读写宿主机 E/C 盘）和 `redirectclipboard:i:1`（剪贴板共享）。裸 `mstsc /v:` 使用默认 RDP 设置，若默认未重定向驱动器，`deploy_to_vm.bat` 和文件回读全部失效。万一不通过 `.rdp` 连，必须在 mstsc「显示选项 → 本地资源 → 本地设备和资源」里勾选驱动器。
- 默认账户信息存在凭据管理器里，配合 `prompt for credentials:i:0` 会直接进桌面；若弹出确认证书指纹窗口，点「是/连接」。
- **分辨率与坐标换算**：
  - `screen mode id:i:2` 表示默认全屏。`desktopwidth:1280 / desktopheight:800` 只在窗口模式生效。
  - 上一轮全屏实测：宿主机屏幕 `2560x1440`（125% DPI 缩放），VM 桌面为 `2048x1152`，映射到宿主机屏幕坐标 `local = vm * 1.25`。重连后先用截图核对 VM 实际分辨率再按比例换算。
  - 如果全屏显示异常，按 `Ctrl+Alt+Break` 在全屏与窗口模式之间切换；窗口模式下用 `list_rdp.ps1` 查到的 `mstsc` 窗口 `Rect`（左/上角）加内部画面偏移来计算点击坐标。
- **hwnd 会变**：每次重连 mstsc 主窗口句柄都会变，自动化点击前先调用 `tool/rdp/focus_rdp.ps1` 里的 `FocusRdp` 动态查找并前台化，不要写死 hwnd，也不要让焦点落在宿主机其他窗口上误输入（输入前先确认焦点在 RDP 内）。

### 7.3 标准测试流程（宿主机编译 → VM 内部署与测试）

1. **宿主机编译**：在 `E:\project\dsh-control-flutter` 执行 `flutter analyze`、`flutter test`、`flutter build windows --release`（产物在 `build\windows\x64\runner\Release\`）。
2. **宿主机确认 RDP 已连上**：运行 `tool\rdp\list_rdp.ps1` 确认有标题为 `172.18.10.2 - 远程桌面连接`（或类似）的可见 `mstsc` 窗口；没有就按 7.2 启动连接。
3. **把新 Release 部署进 VM（在 VM 内执行，不要宿主机直接 robocopy 到 C:）**：
   在宿主机用 `ui.ps1` / `focus_rdp.ps1` 向 RDP 窗口发送 `Win+R`，输入下面这条**纯 ASCII、无引号**命令后回车：

   ```text
   cmd /c \\tsclient\E\project\dsh-control-flutter\tool\rdp\deploy_to_vm.bat
   ```

   示例代码（宿主机侧执行）：

   ```powershell
   . .\tool\rdp\focus_rdp.ps1
   . .\tool\rdp\ui.ps1
   if (-not (FocusRdp)) { throw 'cannot focus RDP' }
   Combo @(0x5B,0x52) 1.2
   T 'cmd /c \\tsclient\E\project\dsh-control-flutter\tool\rdp\deploy_to_vm.bat' 0.4
   KeyTap 0x0D 12
   ```

   该 `.bat` **是在 VM 里运行的**，内部依次：
   - `taskkill /f /im dsh_control_flutter.exe` 结束 VM 内旧控制器（点 X 只是隐藏到托盘，必须先 taskkill 才能覆盖 exe）；
   - `robocopy` 从 `\\tsclient\E\project\dsh-control-flutter\build\windows\x64\runner\Release` 同步到 **VM 的 `C:\dsh-test`**，带 `/XF dsh-control.json` **保护 VM 已有的 `dsh-control.json` 不被覆盖**；
   - 用 `certutil -hashfile` 把 VM 的 `C:\dsh-test\data\app.so` 和宿主机源 `data\app.so` 的 SHA256 都写进 `build\deploy_to_vm.log`（放在 VM 里也能读到的 `\\tsclient\E\...`），最后启动 `C:\dsh-test\dsh_control_flutter.exe`。
   - **部署后务必在宿主机读 `build\deploy_to_vm.log`**：确认 `DONE`、两个 SHA256 一致、robocopy 退出码正常，再开始 UI 测试，避免测到旧二进制。
4. **VM 内路径速查**：
   - 测试程序与配置：`C:\dsh-test\dsh_control_flutter.exe`、`C:\dsh-test\dsh-control.json`（其中 `WorkingDirectory=C:\Users\Tim Cook`，`NodePath`/`DshScriptPath` 指向 `%LOCALAPPDATA%\DshControl\runtime` 下路径）。
   - 托管运行时（Node / pnpm / DSH）：`C:\Users\Tim Cook\AppData\Local\DshControl\runtime`。
   - 磁盘日志：`C:\Users\Tim Cook\AppData\Local\DshControl\logs\dsh-control-yyyyMMdd.log`。
   - UI 设置文件：`C:\Users\Tim Cook\AppData\Local\DshControl\ui-settings.json`（当前主题「跟随系统」）。
   - 开机自启注册表：`HKCU\Software\Microsoft\Windows\CurrentVersion\Run` 的 `DshControl`（上次测试已清理为关闭状态）。**测开机自启后记得关回去**，否则 VM 重启后会自动拉起 DSH 干扰其他测试。
5. **在 VM 内执行自定义测试脚本的方法**：
   - 把 `.bat` 或 `.ps1` 写到宿主机项目 `build\` 下（ASCII 或带 UTF-8 BOM），然后在 RDP 里通过 Win+R 运行 `cmd /c \\tsclient\E\project\dsh-control-flutter\build\xxx.bat`。
   - **输出重定向到 `\\tsclient\E\project\dsh-control-flutter\build\xxx_result.txt`**，这样宿主机直接读文件就能拿到 VM 内执行结果（比 OCR 截图读文字可靠得多）。
   - 用 `tool/rdp/winlist.ps1`（在 VM 内运行）枚举 VM 所有可见顶层窗口的 pid/标题/矩形，写回宿主机文件，用来精确定位窗口按钮或检查是否有隐藏弹窗。
   - 测试脚本里要执行 `taskkill`、注册表操作或 `netstat` 时，**先确认脚本确实是在 VM 里跑的**（`\\tsclient\...` 路径 + 输出里写 `hostname` / `echo %CD%` 双重确认），杜绝把杀进程脚本误跑到宿主机本地 PowerShell。
6. **VM 内进程清理边界**：
   - VM 是隔离测试机，测试产生的 `dsh_control_flutter.exe` 和它的子 `node.exe` 可以在 **VM 内** 随意结束，不用担心影响宿主机用户的 DSH。
   - 但清理脚本里仍建议按 `ExecutablePath` / `CommandLine` 过滤属于 `C:\dsh-test` 或 `C:\Users\Tim Cook\AppData\Local\DshControl\runtime` 的进程再杀，不要习惯性无差别 `taskkill /f /im node.exe`。
   - 从宿主机探测 VM 的 3080 端口可能不通（DshUrl 默认 `http://127.0.0.1:3080` 只绑 VM 回环），**判断 VM 里 DSH 是否就绪应在 VM 内测 `http://127.0.0.1:3080` 或用 `netstat -ano | findstr :3080`**。2026-12-24 08:50 从宿主机探测 `172.18.10.2:3080` 为 False（VM 内 DSH 当前未对外监听）。

### 7.4 VM 当前状态快照（截至 2026-12-24 08:50）

- 宿主机当前**没有运行 `mstsc` 进程**（上一会话的 RDP 窗口已关闭），但 VM 本身**在线**：08:49 实测 `172.18.10.2` ping 通、TCP 3389 通，`vmwp.exe` 在跑。直接用 7.2 的命令 `Start-Process mstsc` 打开 `.rdp` 即可连入桌面。
- 若之后发现 ping/3389 不通（VM 被关机/暂停/睡眠）：当前非管理员 PowerShell 跑 `Get-VM` 会报权限不足，无法直接用 PowerShell cmdlet 查 VM 名或开机。此时让用户在**管理员 PowerShell / Hyper-V 管理器**里启动该 VM（`vmwp.exe` 消失即表示 VM 被关机）。
- VM 断开前最后已知状态：`C:\dsh-test` 里是上一轮的 Release 版本；VM 的 `dsh-control.json` 完好；VM 的开机自启已关闭；最后有一个 `--autostart` 启动的控制器进程（当时 PID 3604）和 `node.exe`（当时 PID 7144）在运行（现在是否还在跑以连接后实测为准）；C 盘/桌面留有历史测试导出的 `dsh-config-web.zip`、`dsh-config-full.zip`，属于无害遗留文件。

---

## 8. RDP 自动化测试工具箱（`tool/rdp/`）

原脚本都在 `build/rdp/`（受 `.gitignore` 的 `/build/` 影响不进版本库，重装或换机即丢）。本轮已把通用、好用的版本复制到 `tool/rdp/` 并修正了硬编码 hwnd 的问题：

- `tool/rdp/ui.ps1`：宿主机输入原语（`Click`、`DClick`、`RClick`、`KeyTap`、`Combo`、`T`）。
- `tool/rdp/focus_rdp.ps1`：自动查找 `mstsc` 主窗口并前台化（`FocusRdp`），不写死 hwnd。
- `tool/rdp/list_rdp.ps1`：列出 mstsc 窗口 hwnd / 标题 / 矩形。
- `tool/rdp/winlist.ps1`：在 VM 内枚举窗口标题和矩形写回 `\\tsclient\E\project\dsh-control-flutter\build\rdp\*.txt`。
- `tool/rdp/deploy_to_vm.bat`：在 VM 内执行——`taskkill` 旧控制器 → `robocopy` 同步本地 Release 到 `C:\dsh-test`（`/XF dsh-control.json` 保护 VM 配置）→ 启动 → 回写两边 `app.so` SHA256 供核对。
- `tool/rdp/vm.rdp`：VM `172.18.10.2` 的连接配置文件（含 `username: Tim Cook`、`drivestoredirect:s:*`、剪贴板重定向，配合凭据管理器免密登录）。
- `tool/rdp/README.md`：详细用法与踩坑说明（坐标比例、编码、UNC 路径）。

`build/rdp/` 下还留有当时的截图（`shot_*.png`）、`update4.bat`、各种 `*_dump.bat` 等一次性排查脚本，属于一次性产物，不必入库。

---

## 9. 建议下一步路线图（按优先级）

- **P0 — 代码入库**：审阅 `git diff`（区分早期未提交的配置迁移/UI 工作与本轮 bugfix），更新/核实 `README.md`，提交并 push 到 `origin/main`。同时把 `pubspec.yaml` 里的 `description: "A new Flutter project."` 改成正式描述。
  另有已写好的仪表盘布局调整实施计划 `plan.md`（仪表盘元素置顶不滚动、去掉「工作目录」板块、服务控制三按钮统一到右上角），若用户安排先做这项，按计划执行并在 VM 内验证布局截图。
- **P1 — 补齐真机 E2E 缺口（全部在 VM `172.18.10.2` 内执行，连接与部署见第 7 节）**：
  1. 托盘右键菜单及其全部菜单项（建议顺便检查 `lib/ui/tray.dart` 的菜单项 ID 与 `TrayCommand` 映射是否一一对应）。
  2. 配置导出 → 勾选子集导入 → 校验 `dsh-control.json` / profile 文件恢复 / 备份目录生成。
  3. 干净目录一键部署（设 `DSH_CONTROL_RUNTIME_ROOT` 到隔离目录）+ 安装 `dshmarket`。
- **P2 — 测试与健壮性**：
  - 给 `SingleInstance` 补一个仅 Windows 运行的集成测试（起两个进程验证激活事件确实能送达），防止 FFI 签名类回归。
  - 配置导入时若插件 npm 安装失败的日志可读性与用户提示核对。
  - 检查窗口最小尺寸（`_minimumSize = 960x660`）下各页面（尤其 `DSH管理`、`设置` 卡片较多时）是否有滚动溢出——`设置` 页底部的「关于」卡片在 1080x800 初始窗口下需要往下滚动才能看全（如果这符合设计则保留，之前实测是能正常滚到的）。

---

## 附录：可直接发给 Gemini Helium 的开场提示词

```text
请接手 E:\project\dsh-control-flutter（DSH 控制器的 Flutter Windows 版，对标 E:\project\dsh-control 的 C# WinForms 原版）。
先完整阅读仓库根目录的 HANDOVER.md 和 README.md，然后执行 git status / git diff --stat 查看当前大量未提交改动，跑 flutter analyze 和 flutter test 确认基线（交接时为 0 issues、68 tests passed）。
特别注意：
1) 工作区未提交改动尚未 push 到 origin/main，请先整理提交推送；
2) 之后的测试工作全部在测试虚拟机内运行（Hyper-V VM 172.18.10.2，RDP 3389，用户 Tim Cook，密码已存宿主机凭据管理器；连接用 tool\rdp\vm.rdp，编译与部署测试流程严格按 HANDOVER.md 第 7 节执行）。本机 127.0.0.1:3080 是用户正在用的外部 DSH 服务，不要在宿主机本机启动被测 Release 程序做测试，绝不要在本机 taskkill node.exe；
3) 窗口标题必须在原生 C++（windows/runner/main.cpp）设置并用 CMake 的 /utf-8 编译，禁止改用 windowManager.setTitle（会 ANSI 乱码）。
确认基线无误后，按 HANDOVER.md 第 9 节优先级继续开发，先向我汇报你确认到的仓库状态和计划做的第一项任务。
```
