# 仪表盘（控制台）布局调整实施计划

> 状态：仅计划，不含代码实现。
> 关联文件：`lib/ui/main_form.dart`、`lib/ui/main_form_model.dart`（只读其现有 `can*` / 状态接口，不改逻辑）、`test/widget_test.dart`、`test/main_form_actions_test.dart`、`README.md`。

---

## 1. 需求拆解与术语对齐

原始需求：
> 仪表盘所有元素置顶显示，仪表盘上不显示工作目录板块，DSH服务控制（重启、停止、打开页面）放在仪表盘右上方，和“开启DSH”统计，不需要在仪表盘上

按现有代码结构，将需求拆解为四项可执行改动：

| 需求原话 | 对应代码现状 | 落地解释 |
| --- | --- | --- |
| **仪表盘所有元素置顶显示** | `_DashboardPage` 目前包在 `SingleChildScrollView` 里（`lib/ui/main_form.dart:318`），下方有卡片占位并随内容滚动 | 去掉仪表盘的滚动容器，改为固定在可视区顶部自上而下排列的非滚动布局（顶对齐 `Column`）。精简卡片后内容总高约 330px，在最小窗口 `960×660` 下也远低于可用高度，置顶后下方留白即可，不出现滚动条，也不让底部卡片把上方元素往下推。 |
| **仪表盘上不显示工作目录板块** | 底部 `_ActionsGrid` 左半是一张 `caption: '工作目录'` 的 `_GroupCard`（`main_form.dart:516-531`） | 删除这张「工作目录」卡片板块（含其中的「在资源管理器中打开」按钮在仪表盘的入口）。头部 `_HeaderCard` 里的状态信息（工作目录小胶囊 `DshPill` 和 `工作目录：…` 文本）属于概览文字，**默认保留**（若后续要求连文字也不显示，按 §5.4 可选项处理）。 |
| **DSH服务控制（重启、停止、打开页面）放在仪表盘右上方，和“开启DSH”统计** | `_HeaderCard` 右侧目前只有一个 `DshPrimaryButton`（`main_form.dart:425-432`），停止态文字为「开启 DSH」，非停止态为「关闭 DSH」 | 把「开启 / 停止」和「重启 DSH」「打开页面」合并成**同一个控制按钮组**，统一放在 `_HeaderCard` 右侧（即仪表盘右上角）。「统计」按语境理解为「统一 / 同一组」的语音转写误识别。 |
| **不需要在仪表盘上** | 原 `_ActionsGrid` 右半是一张 `caption: '服务'` 的 `_GroupCard`（`main_form.dart:533-566`），含「重启 DSH」「打开页面」「隐藏到托盘」「退出并关闭 DSH」 | 移入右上角的按钮不再在下方「服务」卡片里重复出现；整张「服务」卡片连同左侧「工作目录」卡片一起从仪表盘移除（`_ActionsGrid` 整体下线）。剩下的「隐藏到托盘」「退出并关闭 DSH」在「设置」页已有相同按钮，功能不丢失（见 §5 入口核对表）。 |

### 1.1 关于「停止」按钮文案的约定

- 现有代码里停止服务的按钮文案是 **「关闭 DSH」**，并且和「开启 DSH」共用一个随状态互斥切换的主按钮：
  - `model.state == DshState.stopped` → 文案「开启 DSH」，`icon: Icons.play_arrow_rounded`。
  - 其余状态 → 文案「关闭 DSH」，`icon: Icons.stop_rounded`（图标本身就是停止符）。
- **默认方案**：沿用这个互斥主按钮作为「开启 / 停止」，右上角按钮组共 **3 个按钮**，**不再单独新增一个独立的「停止 DSH」按钮**。原因：
  1. 若同时存在「关闭 DSH」和「停止 DSH」，功能完全重复且共用 `model.stopDsh()`，界面冗余。
  2. 现有 `widget_test.dart`、`main_form_actions_test.dart` 以及托盘菜单的语义都围绕「开启 DSH / 关闭 DSH」这一状态主按钮设计，沿用改动最小、行为最稳定。
- **备选方案（若产品坚持要字面显示「停止 DSH」）**：把非停止态主按钮文案从「关闭 DSH」改为「停止 DSH」，同步更新 `widget_test.dart:132`、`main_form_actions_test.dart:185-186` 中的断言；仍保持互斥单主按钮，不并排出现两个停止按钮。除特殊说明外，下文均按默认方案「开启 DSH / 关闭 DSH」描述。

---

## 2. 目标布局结构

### 2.1 改后仪表盘自上而下结构

```
_DashboardPage (固定顶部，不再用 SingleChildScrollView)
└── Padding(padding: EdgeInsets.all(DshTheme.pagePadding))
    └── Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisAlignment: MainAxisAlignment.start)
        ├── _HeaderCard
        │   └── Row
        │       ├── Expanded(左侧信息列：徽章/标题/工作目录胶囊 Wrap + 服务地址 + 工作目录 | 进程 PID)
        │       ├── SizedBox(width: 20)
        │       └── 右上控制按钮组（新增 / 替换原单按钮）
        │           [ 开启 DSH (或 关闭 DSH) ] [ 重启 DSH ] [ 打开页面 ]
        ├── SizedBox(height: DshTheme.gap)
        └── _StatRow（运行状态 / 服务端口 / 日志行数 / 开机自启，保持不变）
```

- 页面顶部原有的外部运行横幅 `DshBanner`（`main_form.dart:95-107`，仅在 `DshState.external` 时出现）位于 `_DashboardPage` 之外、页面栈的更上方，保持不动。
- 按钮视觉风格：
  - 「开启 DSH / 关闭 DSH」：继续用 `DshPrimaryButton`（渐变主色，突出主操作）。
  - 「重启 DSH」：用 `DshGhostButton`，参数 `icon: Icons.refresh_rounded`、`enabled: model.canRestart`、`onTap: () => unawaited(model.restartDsh())`（`unawaited` 来自已有的 `dart:async` import）。
  - 「打开页面」：用 `DshGhostButton`，参数 `icon: Icons.public_rounded`、`accent: true`、`enabled: model.canOpenPage`、`onTap: model.openDshPage`（与原「服务」卡片里的写法一致）。
- 按钮顺序：从左到右依次为 **`开启 DSH（或关闭 DSH）` → `重启 DSH` → `打开页面`**。理由：保留用户原来视线最熟悉的「开启 DSH」最前位置，新增的两个辅助操作排在它右侧，符合「主按钮 + 右侧辅助动作」的工具栏习惯，也让整组自然落在卡片右上方。

---

## 3. 按钮状态矩阵（直接复用 `MainFormModel` 现有 getter，不新增状态逻辑）

`MainFormModel` 中已有的 `can*` 定义（`lib/ui/main_form_model.dart:184-193`）：
- `canStart` = 非 busy/退出中 且 `state == stopped`
- `canStop` = 非 busy/退出中 且 `state ∈ {starting, running}`
- `canRestart` = 非 busy/退出中 且 `state ∈ {starting, running}`
- `canOpenPage` = 非退出中 且 `state ∈ {running, external}`

对照到右上角 3 个按钮的表现：

| 状态 | 主按钮文字 | 主按钮 enabled | 重启 DSH enabled | 打开页面 enabled | 备注 |
| --- | --- | --- | --- | --- | --- |
| `stopped` | 开启 DSH | ✅ | ❌ | ❌ | 默认初始状态 |
| `starting` | 关闭 DSH | ✅ | ✅ | ❌ | 启动中允许立即关闭或重启 |
| `running` | 关闭 DSH | ✅ | ✅ | ✅ | 全部可用 |
| `stopping` | 关闭 DSH | ❌ | ❌ | ❌ | 停止过渡中全锁 |
| `restarting` | 关闭 DSH | ❌ | ❌ | ❌ | `canStop` 只含 `starting`/`running`，**不含 `restarting`**，重启过渡中主按钮同样禁用 |
| `external` | 关闭 DSH | ❌ | ❌ | ✅ | 与现有行为一致：外部进程不由本程序关闭；顶部横幅和右上角各有一个「打开页面」 |

实现时不要改这些 `can*` 逻辑（它们在托盘菜单里被共用，`main_form_model.dart:205-220`），只把右上角按钮的 `enabled` 绑定到同样的 getter 即可。主按钮的 `enabled` / `onTap` 写法完全照搬现在 `_HeaderCard` 425–432 行的三元表达式。

---

## 4. 具体代码修改步骤（按文件）

### 4.1 `lib/ui/main_form.dart`

1. **改造 `_DashboardPage.build`（311–332 行）**
   - 删除外层的 `SingleChildScrollView`。
   - 改为顶层 `Padding`（`padding: const EdgeInsets.all(DshTheme.pagePadding)`），内部放 `Column`（`crossAxisAlignment: CrossAxisAlignment.stretch`，保持默认顶部对齐 `MainAxisAlignment.start`）。
   - `children` 只保留三项：`_HeaderCard(model: model)`、`const SizedBox(height: DshTheme.gap)`、`_StatRow(model: model)`。去掉原来的 `_ActionsGrid` 和其上方的 `SizedBox(height: DshTheme.gap)`。
   - 更新类上方 doc comment（309–310 行）：说明控制台现在只由头部服务卡片（含右上角控制按钮组）和统计卡片行组成，固定顶部显示，不滚动；日志在「运行日志」页，工作目录和窗口操作分别在其他页。

2. **改造 `_HeaderCard.build` 右侧按钮区域（334–436 行）**
   - 更新类注释（334–335 行）为：右侧是统一的 DSH 服务控制按钮组（开启/关闭、重启、打开页面）。
   - 将右侧单个 `DshPrimaryButton`（425–432 行）替换为一个横向按钮组容器：
     - 推荐用 `Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [...])`，并确保 `Wrap` 收缩宽度（`Wrap` 在 `Row` 非 `Expanded` 位置天然按内容宽度布局，无需 `Expanded`）。或者使用 `Row(mainAxisSize: MainAxisSize.min, children: [...])` 并在相邻按钮间加 `const SizedBox(width: 10)`。
     - **垂直对齐**：确认 `DshPrimaryButton` 与 `DshGhostButton` 渲染高度一致（若两者高度不同，外层按钮组用 `CrossAxisAlignment.center` / `WrapCrossAlignment.center` 居中，或将整组通过外层 `Row` 的 `crossAxisAlignment: CrossAxisAlignment.center` 与左侧信息列对齐；若要更贴「右上角」视觉效果，可给按钮组外层加 `Padding` 或让左侧信息列与按钮组顶部对齐 `CrossAxisAlignment.start`——推荐按钮组在卡片内垂直居中偏上即可，保持卡片整体协调，最重要的是水平方向紧贴卡片右端）。**本计划固定采用：水平方向贴右（`Row` 中左侧 `Expanded` 自然把按钮组推到最右），垂直方向与卡片内容居中对齐，按钮之间互相垂直居中对齐。**
     - 3 个子项顺序与属性：
       1. `DshPrimaryButton`：`text: stopped ? '开启 DSH' : '关闭 DSH'`、`icon: stopped ? Icons.play_arrow_rounded : Icons.stop_rounded`、`enabled: stopped ? model.canStart : model.canStop`、`onTap` 逻辑不变（`stopped` 调 `model.startDsh()`，否则 `model.stopDsh()`，包 `unawaited`）。
       2. `DshGhostButton`：「重启 DSH」（参数见 §2.1）。
       3. `DshGhostButton`：「打开页面」（参数见 §2.1）。

3. **删除 `_ActionsGrid` 与 `_GroupCard` 两个私有类（503–595 行）**
   - 已用全局搜索确认 `_ActionsGrid` 只在 `_DashboardPage` 第 327 行使用一次，`_GroupCard` 只在 `_ActionsGrid` 内部（517、534 行）使用。
   - 必须连同类定义一起删除——Flutter/Dart 分析器对未引用的私有类会报 `unused_element` lint，不删会导致 `flutter analyze` 失败。
   - 删除后检查 `lib/ui/main_form.dart` 顶部的 import 是否仍有使用（`dart:async` 仍被右上角 `unawaited(...)` 使用，保留；`log_panel.dart`、`status_badge.dart`、`theme.dart`、`widgets.dart` 均仍被其他页面使用，保留）。

4. **（可选，默认不做）彻底隐藏头部的工作目录文字**
   - 若验收时认为「不显示工作目录板块」也包括头部里的文字，则删除 `_HeaderCard` 里的 `DshPill`（374–378 行）和底部行的 `工作目录：${model.workingDirectoryText}` 与分隔符 `Text('  |  ')`（406–415 行），只保留 `进程 PID：...`。
   - 注意这会连带修改 `widget_test.dart:112` 和 `:114` 的断言（见 §6）。默认方案只删卡片板块，保留这两处头部概览文字。

### 4.2 `README.md`（同步文档，基于当前未提交版本追加修改）

- `README.md` 已有未提交改动（把「一键部署」页改名为「DSH管理」、补了勾选导入导出说明），**直接在其工作区现状上修改，不要 checkout 覆盖**。
- 找到「### 控制台」小节（当前文件约 9–15 行）：
  - 保留「启动、停止、重启 DSH」「显示当前状态、进程 ID、服务地址和工作目录」「外部 DSH 只监控不接管」的描述。
  - 补一句新布局说明：开启/关闭、重启和打开页面按钮集中在控制台右上角的服务卡片内，仪表盘固定顶部展示统计卡片，不显示工作目录板块和重复的服务卡片；工作目录的更改与资源管理器打开入口位于「DSH管理」页和「设置」页。
  - 顺带核对「### 设置」小节里「窗口：隐藏到托盘，退出并关闭 DSH」的描述（本就存在，无需改）。

---

## 5. 功能入口保留核对（确保删掉仪表盘卡片后功能不丢）

| 功能 | 改后入口（仪表盘内） | 仪表盘外备用入口（已存在，不用新增） |
| --- | --- | --- |
| 开启 / 停止（关闭）DSH | 右上角主按钮 | 托盘右键菜单的启动/停止项（`main_form_model.dart:205-210`） |
| 重启 DSH | 右上角「重启 DSH」 | 托盘菜单重启项 |
| 打开页面 | 右上角「打开页面」 | `external` 状态时顶部横幅 `DshBanner` 的「打开页面」（`main_form.dart:101`） |
| 隐藏到托盘 | 不再单独显示 | 窗口右上角 X 关闭按钮（`main.dart` 的 `onWindowClose` → `model.hideToTray()`）、「设置」页「窗口」卡片「隐藏到托盘」（`main_form.dart:833-839`） |
| 退出并关闭 DSH | 不再单独显示 | 「设置」页「窗口」卡片「退出并关闭 DSH」（`main_form.dart:840-846`）、托盘菜单退出项 |
| 在资源管理器中打开工作目录 | 不再单独显示 | 「DSH管理」页「工作目录」卡片的「在资源管理器中打开」（`main_form.dart:641-648`）、「设置」页「路径」卡片点击工作目录路径行（`main_form.dart:780-788`）、托盘菜单 |
| 更改工作目录 | 仪表盘原本就没有 | 「DSH管理」页「更改工作目录…」 |

结论：**不丢失任何既有功能，也不需要为了删掉卡片往别的页面补新按钮。**

---

## 6. 测试修改与新增计划

### 6.1 修改 `test/widget_test.dart`（约 109–149 行）

当前测试 `'dashboard ...'`（起始约 85 行，`surface` 为 `1080×720`，默认停止态 `stopped`）中断言了旧卡片的存在，需要改：

| 行号（当前） | 原断言 | 改为 |
| --- | --- | --- |
| 128 | `expect(find.text('工作目录'), findsOneWidget);` | `expect(find.text('工作目录'), findsNothing);`（精确匹配卡片标题 `'工作目录'`；`find.text` 精确匹配不会把 `'工作目录：C:\work'` 算进来） |
| 129 | `expect(find.text('服务'), findsOneWidget);` | `expect(find.text('服务'), findsNothing);` |
| 130 | `expect(find.text('在资源管理器中打开'), findsOneWidget);` | `expect(find.text('在资源管理器中打开'), findsNothing);`（或把仪表盘上的期望移入后续「切到 DSH管理页后存在」的分支） |
| 131–132 | 开启 DSH 1 个、关闭 DSH 0 个 | **保持不变** |
| 133 | 重启 DSH 1 个 | **保持不变**（移到右上角后依然只有 1 个） |
| 134 | 打开页面 1 个 | **保持不变**（默认 `stopped` 状态无顶部横幅，所以全页只有右上角这 1 个） |
| 135 | `expect(find.text('隐藏到托盘'), findsOneWidget);` | 改为 `findsNothing`（仪表盘不再有；第 205 行切到设置页后仍断言 `findsOneWidget`，可验证未误删设置页按钮） |
| 136 | `expect(find.text('退出并关闭 DSH'), findsOneWidget);` | 改为 `findsNothing`（同理，第 206 行在设置页仍断言存在） |

另外检查 `widget_test.dart:176-235` 切换页面的测试：
- 第 179 行 `expect(find.text('服务地址：'), findsNothing)` 等切走断言不受影响。
- 确认没有其他地方断言仪表盘存在 `SingleChildScrollView` 或 `'工作目录'` 卡片标题。

### 6.2 新增布局断言（加在 `test/widget_test.dart`）

在默认控制台测试里补充以下针对性断言，防止后续回归：

1. **仪表盘不滚动（所有元素置顶）**：
   - 用 `tester.widgetList<SingleChildScrollView>(find.byType(SingleChildScrollView))` 或直接检查 `_StatRow` 的底部坐标小于可视高度且未被包裹滚动（因为 `_Sidebar` / `AnimatedSwitcher` 不使用 `SingleChildScrollView`，但设置页等切过去才会有；稳妥做法是检查仪表盘区域首个卡片 `_HeaderCard` 顶部 y 坐标紧贴页面顶部 padding，且 `tester` 在 `1080×720` 下不需要 `ensureVisible` 就能点到三个右上角按钮）。
   - 更简单的稳定写法：断言 `find.widgetWithText(DshPrimaryButton, '开启 DSH')`（或对应文本）的 `tester.getTopLeft(...)` 的 y 坐标小于 `100`（位于顶部头部卡内），且 `重启 DSH`、`打开页面` 的 `getCenter(...).dy` 与主按钮中心 y 接近（同一行，误差几像素内）。
2. **按钮在右上而非下方卡片**：
   - 断言三个按钮中心的 x 坐标都大于 `服务端口` 统计卡或 `服务地址：` 文本的 x 坐标（即在页面右半部）。
   - 断言主按钮、「重启 DSH」、「打开页面」三者从左到右 x 坐标依次递增（保证排列顺序）。

### 6.3 检查 `test/main_form_actions_test.dart`（163–191 行）

- 现有流程：点「开启 DSH」→ 断言 `startCalls == 1` → 点「重启 DSH」→ 断言 `restartCalls == 1` → 点「关闭 DSH」→ 断言 `stopCalls == 1`。
- 因为三个按钮**都还在仪表盘上**，且该测试在 `main_form_actions_test.dart:125` 把 `physicalSize` 设成了 `Size(1080, 720)`，按钮在首屏无需滚动即可点到，所以原流程逻辑上应当直接通过。
- 保留现有的 `tester.ensureVisible(find.text('重启 DSH'))` / `ensureVisible(find.text('关闭 DSH'))` 调用无害（在非滚动视图下 `ensureVisible` 是安全的 no-op；但若遇到非 Scrollable 祖先也可保留，Flutter 对无 Scrollable 时不会报错）。实现时跑一次确认；若报错再去掉这两行 `ensureVisible`。
- 如将主按钮非停止态文案改为「停止 DSH」（§1.1 备选），同步改 185 行查找文本与 186 行注释。

### 6.4 最小窗口与双主题测试（现有覆盖，需确保通过）

- `test/widget_test.dart:339-361`「the layout fits the minimum window size」（`960×660`）和 `:363-416`「every page builds at 1080x720 / 960x660 in dark/light palette」都会调用 `tester.takeException()`，任何 `RenderFlex` 横向溢出（`A RenderFlex overflowed by ... pixels`）都会直接让测试失败。
- 在 `960×660` 下计算：可用宽 = 960 - 侧边栏 132 - 页面左右 padding - 卡片左右 padding 40 ≈ **750px**；右侧 3 按钮总宽约 330–360px，留给左侧 `Expanded` 文本列约 370–400px，文本列内 `Wrap` 与 `Flexible`/`ellipsis` 会自动折行或省略，不会溢出。**但若实现时不小心给按钮组外面套了固定宽度 `SizedBox` 或没让左侧列保持 `Expanded`，就会在这里溢出失败——这是本次改动最需要盯住的测试。**

### 6.5 全量验证命令

- `flutter analyze` —— 必须 `No issues found!`（重点排查 `unused_element`）。
- `flutter test` —— 必须全部通过（当前基线 68 个，新增断言后不少于 68 个）。

---

## 7. 真机手动验收清单（`flutter run -d windows` 或 Release 构建后）

> 在本机测试时务必用 `--config` 指向独立测试配置并把 `DshUrl` 改成非 3080 端口（如 `http://127.0.0.1:13080`），不要干扰本机正在运行的外部 DSH（3080）。

1. **默认停止态**：启动后默认进入控制台；页面无纵向滚动条，内容紧贴顶部；看不到「工作目录」卡片板块，也看不到下方「服务」卡片和「隐藏到托盘」「退出并关闭 DSH」按钮；右上角横排依次显示「开启 DSH」（亮蓝主色可用）、「重启 DSH」（置灰禁用）、「打开页面」（置灰禁用）。
2. **运行态**：开启 DSH 成功后，右上角主按钮变为「关闭 DSH」，「重启 DSH」「打开页面」变为可用；点击「重启 DSH」PID 变化且状态恢复运行；点击「打开页面」浏览器打开对应 URL；点击「关闭 DSH」回到停止态，按钮禁用态随之恢复。
3. **最小窗口 `960×660` 与拉伸窗口**：把窗口拖到最小尺寸，检查右上角 3 个按钮不换行重叠、不溢出卡片边界，左侧「服务地址：...」和工作目录行以省略号截断；切换深色 / 浅色主题确认 3 个按钮样式与卡片对比度正常。
4. **外部 DSH（external）态**：让 `DshUrl` 指向一个外部已运行的 DSH，确认顶部出现「DSH 正由外部进程运行…」横幅，右上角显示「关闭 DSH」（置灰）、「重启 DSH」（置灰）、「打开页面」（可用）。
5. **功能迁移核对**：去「设置」页确认「隐藏到托盘」「退出并关闭 DSH」仍能正常点击使用；去「DSH管理」页确认「更改工作目录…」和「在资源管理器中打开」可用。

---

## 8. 风险与注意事项汇总

1. **私有类残留触发 lint**：删了 `_ActionsGrid` 调用却忘了删 `_ActionsGrid` / `_GroupCard` 类定义，会导致 `flutter analyze` 报 `unused_element`。两者必须一起删。
2. **横幅并存导致 `findsOneWidget` 误伤**：右上角新增「打开页面」后，在 `external` 状态下屏幕上有两个「打开页面」（顶部横幅一个 + 右上角一个）。现有测试默认都是 `stopped` 或 `running` 非 external 态，不会冲突；若日后为 external 态写测试，请用位置过滤或 `findsNWidgets(2)`，不要想当然写 `findsOneWidget`。
3. **`restarting` 状态禁用差异**：右上角主按钮直接沿用现有的 `stopped ? model.canStart : model.canStop` 绑定即可，不要改成「非 stopped 就 canStop=true」，否则会改变托盘和主窗口在重启过渡态的锁逻辑。
4. **不要顺手改工作目录管理逻辑**：本次只是从仪表盘移除「工作目录」卡片板块，`MainFormModel.openWorkingDirectory`、`workingDirectoryText` 以及「DSH管理」「设置」页的入口全部保持原样（头部 `DshPill` 和 `工作目录：…` 文本仍在使用 `workingDirectoryText`，不会出现未使用警告）。
5. **提交卫生**：当前工作区本来就有 15 个未提交的已修改文件（含 `main_form.dart`、`README.md`、测试文件）。本次改动叠加在上面之后，提交前用 `git diff lib/ui/main_form.dart test/widget_test.dart` 单独审阅本次布局改动块，避免和之前的配置迁移 diff 混在一起难以回溯。
