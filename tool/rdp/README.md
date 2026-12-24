# DSH 控制器：RDP 虚拟机自动化测试工具

这些脚本用于通过宿主机（Windows，本地屏幕 2560x1440）上运行的 `mstsc` 全屏 RDP 窗口，
对被测 Windows 虚拟机做无人值守点击、键盘输入、部署和状态回读。
原脚本曾放在 `build/rdp/`（被 `/build/` 忽略、不进 git），现把可复用版本整理到 `tool/rdp/`。

## 脚本

| 文件 | 作用 |
| --- | --- |
| `ui.ps1` | 宿主机侧输入原语：`Click(x,y)`、`DClick`、`RClick`、`KeyTap(vk)`、`Combo(@(vk...))`、`T(text)`（`SendInput` 支持 Unicode 字符，但打英文命令最稳） |
| `focus_rdp.ps1` | `FocusRdp`：动态查找 `mstsc` 主窗口并置前（不再硬编码 hwnd），找不到返回 `$false` |
| `list_rdp.ps1` | 列出宿主机所有 `mstsc` 窗口的 hwnd、标题、矩形坐标 |
| `winlist.ps1` | 在 VM 内运行：枚举 VM 所有可见顶层窗口（pid/标题/矩形）和当前光标，经 `\\tsclient\E\...` 写回宿主机文本文件 |
| `deploy_to_vm.bat` | 在 VM 内运行：结束旧进程 → robocopy 同步 Release 到 `C:\dsh-test`（保留 VM 的 `dsh-control.json`）→ 启动 exe，并回写 SHA256 和日志 |

## 典型流程

1. 宿主机先启动 RDP（需开启驱动器重定向，即 `\\tsclient\E` 在 VM 可见）：
   推荐使用已配好的 `.rdp` 文件（已内置用户名 `Tim Cook`、`drivestoredirect:s:*`、`redirectclipboard:i:1`；密码已存在宿主机凭据管理器 `TERMSRV/172.18.10.2` 里，自动登录）：

   ```powershell
   mstsc E:\project\dsh-control-flutter\tool\rdp\vm.rdp
   ```

   **不建议裸用 `mstsc /v:172.18.10.2`**，因为默认 RDP 设置不保证开启驱动器重定向 `*`，会导致 VM 里看不到 `\\tsclient\E`。`.rdp` 默认全屏（`screen mode id:i:2`），`desktopwidth/desktopheight=1280x800` 仅窗口模式生效；之前全屏会话实测 VM 桌面为 2048x1152，映射到宿主机 2560x1440（坐标换算 `local = vm * 1.25`），重连后请先截图确认实际分辨率。

   > **测试位置约定**：所有被测程序的端到端/UI 测试都在 VM（`172.18.10.2`）内执行；宿主机只负责编译和运行 `flutter test` 等纯测试，不要在宿主机启动 Release 程序跑测试或杀宿主机 `node.exe`。
2. 本机编译：`flutter build windows --release`。
3. 宿主机执行点击与按键（示例）：

   ```powershell
   . .\tool\rdp\focus_rdp.ps1
   . .\tool\rdp\ui.ps1
   if (-not (FocusRdp)) { throw 'cannot focus RDP' }
   # Win+R 在 VM 中运行部署脚本
   Combo @(0x5B,0x52) 1.2
   T 'cmd /c \\tsclient\E\project\dsh-control-flutter\tool\rdp\deploy_to_vm.bat' 0.4
   KeyTap 0x0D 12
   # 截图后裁剪检查
   ```

## 踩过的坑

- **hwnd 会变**：重连 RDP 后 mstsc 句柄会重新分配，因此 `focus_rdp.ps1` 每次动态查找，不要写死。
- **PowerShell 5.1 编码**：无 BOM 的 `.ps1` 在 VM 里按 ANSI 解析，中文会直接乱码。脚本里需要中文时用 `[char]0x63A7` 形式拼接，或者用 `.bat`（ANSI/ASCII 内容）。
- **`FindWindow` 找不到 Flutter 窗口**：实测 `FindWindow('FLUTTER_RUNNER_WIN32_WINDOW', ...)` 返回 0，改用 `EnumWindows` + `GetWindowThreadProcessId` 按进程 ID 枚举稳定可靠。
- **Win+R 输入复杂命令易出错**：包含引号、`&`、管道的长命令不要直接塞进 Win+R，写进 `.bat` 再在 Win+R 里 `cmd /c \\tsclient\...\xxx.bat`，结果输出到 `\\tsclient\E\...` 文件回读。
- **应用窗口会拦截关闭**：点窗口 X 只是隐藏到托盘，旧进程仍占着 exe。`deploy_to_vm.bat` 必须先 `taskkill /f` 再 robocopy，并用 `certutil -hashfile` 比对 `app.so` 哈希确认新代码真的部署上去了。
- **不要在宿主机乱杀 `node.exe`**：宿主机 `127.0.0.1:3080` 跑的是用户自己的 DSH Web GUI 服务。
