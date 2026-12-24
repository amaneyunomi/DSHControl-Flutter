import 'dart:async';

import 'package:flutter/material.dart';

import '../models/ui_settings.dart';
import '../services/dsh_controller.dart';
import 'log_panel.dart';
import 'main_form_model.dart';
import 'status_badge.dart';
import 'theme.dart';
import 'widgets.dart';

/// Version string shown at the bottom of the sidebar.
const String kAppVersion = '1.0.0';

/// The four sidebar pages, in sidebar order.
enum DshPage {
  dashboard('控制台', Icons.dashboard_outlined),
  deploy('DSH管理', Icons.cloud_download_outlined),
  logs('运行日志', Icons.receipt_long_outlined),
  settings('设置', Icons.settings_outlined);

  const DshPage(this.label, this.icon);

  final String label;
  final IconData icon;
}

/// The three options of the 外观 segmented control, in display order.
enum _ThemeOption {
  dark('深色', AppThemeMode.dark),
  light('浅色', AppThemeMode.light),
  system('跟随系统', AppThemeMode.system);

  const _ThemeOption(this.label, this.mode);

  final String label;
  final AppThemeMode mode;
}

/// The controller window: a sidebar plus one of four pages.
///
/// The widget tree is rebuilt from the model whenever the controller state, the
/// busy flag or the log changes; switching pages only swaps the right-hand
/// column, so nothing in the model is lost.
class MainForm extends StatefulWidget {
  const MainForm({super.key, required this.model});

  final MainFormModel model;

  @override
  State<MainForm> createState() => _MainFormState();
}

class _MainFormState extends State<MainForm> {
  DshPage _page = DshPage.dashboard;
  int _previousIndex = 0;

  void _select(DshPage page) {
    if (_page == page) {
      return;
    }
    setState(() {
      _previousIndex = _page.index;
      _page = page;
    });
  }

  @override
  Widget build(BuildContext context) {
    final MainFormModel model = widget.model;
    return ListenableBuilder(
      listenable: model,
      builder: (BuildContext context, Widget? child) {
        final DshPalette p = DshTheme.paletteOf(context);
        return Scaffold(
          backgroundColor: p.page,
          body: MouseRegion(
            // MainForm.SetBusy switches the window to the wait cursor.
            cursor: model.busy ? SystemMouseCursors.wait : MouseCursor.defer,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _Sidebar(
                  model: model,
                  page: _page,
                  onSelect: _select,
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      // AnimatedSize lets the banner grow and shrink instead of
                      // pushing the page down in one jump.
                      AnimatedSize(
                        duration: DshTheme.crossFade,
                        curve: DshTheme.emphasized,
                        child: model.state == DshState.external
                            ? DshBanner(
                                text: 'DSH 正由外部进程运行，控制程序不会接管它',
                                actionLabel: '打开页面',
                                onAction: model.canOpenPage
                                    ? model.openDshPage
                                    : null,
                              )
                            : const SizedBox(width: double.infinity),
                      ),
                      Expanded(child: _buildPage(model)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildPage(MainFormModel model) {
    final Widget page = switch (_page) {
      DshPage.dashboard => _DashboardPage(
        model: model,
      ),
      DshPage.deploy => _DshManagePage(model: model),
      DshPage.logs => _LogsPage(model: model),
      DshPage.settings => _SettingsPage(model: model),
    };
    // Pages are keyed so the switcher can tell one page from the next. The
    // transition is a fade-through: the old page fades out over the first
    // half, then the new page fades in while sliding a few percent sideways,
    // so the two pages never sit half-transparent on top of each other. The
    // direction follows the sidebar order.
    final bool forward = _page.index >= _previousIndex;
    return AnimatedSwitcher(
      duration: DshTheme.pageTransition,
      // The switcher's own curves stay linear: the shaping is done by the
      // intervals below, so the two halves cannot compound into a snap.
      switchInCurve: Curves.linear,
      switchOutCurve: Curves.linear,
      transitionBuilder: (Widget child, Animation<double> animation) {
        // The builder runs once per page, and a page is built while it is the
        // incoming one and then animates out in reverse, so the phase has to
        // be read on every tick instead of when the transition is built.
        return AnimatedBuilder(
          animation: animation,
          child: child,
          builder: (BuildContext context, Widget? page) {
            final double t = animation.value;
            if (animation.status == AnimationStatus.reverse) {
              // 旧页：t 从 1 降到 0，前半段淡出，之后保持透明。
              final double opacity = const Interval(
                0.5,
                1.0,
                curve: DshTheme.exit,
              ).transform(t);
              return Opacity(opacity: opacity.clamp(0.0, 1.0), child: page);
            }
            // 新页：前 40% 保持透明，随后淡入并从侧面滑入。
            final double enter = const Interval(
              0.4,
              1.0,
              curve: DshTheme.emphasized,
            ).transform(t);
            return Opacity(
              opacity: enter.clamp(0.0, 1.0),
              child: FractionalTranslation(
                translation: Offset(
                  (forward ? 0.035 : -0.035) * (1 - enter),
                  0,
                ),
                child: page,
              ),
            );
          },
        );
      },
      child: KeyedSubtree(
        key: ValueKey<DshPage>(_page),
        child: page,
      ),
    );
  }
}

/// The 132 px sidebar: logo chip, app name, status pill, navigation and the
/// version string.
class _Sidebar extends StatelessWidget {
  const _Sidebar({
    required this.model,
    required this.page,
    required this.onSelect,
  });

  final MainFormModel model;
  final DshPage page;
  final ValueChanged<DshPage> onSelect;

  @override
  Widget build(BuildContext context) {
    final DshPalette p = DshTheme.paletteOf(context);
    final StatusBadgeStyle style = model.badgeStyle;
    return Container(
      width: DshTheme.sidebarWidth,
      decoration: BoxDecoration(
        color: p.sidebar,
        border: Border(right: BorderSide(color: p.sidebarBorder)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const SizedBox(height: 22),
          Center(
            child: Container(
              width: DshTheme.chipSize,
              height: DshTheme.chipSize,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: <Color>[
                    p.logoGradientStart,
                    p.logoGradientEnd,
                  ],
                ),
              ),
              child: Icon(
                Icons.bolt_rounded,
                size: 24,
                color: p.logoBolt,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'DSH 控制器',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: DshTheme.uiFont,
              fontFamilyFallback: DshTheme.uiFontFallback,
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: p.strongText,
            ),
          ),
          const SizedBox(height: 6),
          Center(
            child: StatusBadge(
              text: style.text,
              kind: style.kind,
              dense: true,
            ),
          ),
          const SizedBox(height: 18),
          Stack(
            children: <Widget>[
              // 选中项的底色药丸在条目之间滑动。
              AnimatedPositioned(
                duration: DshTheme.pageTransition,
                curve: DshTheme.emphasized,
                left: 10,
                right: 10,
                top: page.index * DshTheme.sidebarItemExtent + 3,
                height: DshTheme.sidebarItemExtent - 6,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: p.pill,
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  for (final DshPage item in DshPage.values)
                    DshSidebarItem(
                      icon: item.icon,
                      label: item.label,
                      selected: item == page,
                      showSelectionPill: false,
                      onTap: () => onSelect(item),
                    ),
                ],
              ),
            ],
          ),
          const Spacer(),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            child: Text(
              'v$kAppVersion',
              style: TextStyle(
                fontFamily: DshTheme.uiFont,
                fontFamilyFallback: DshTheme.uiFontFallback,
                fontSize: 11,
                color: p.muted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 控制台: the header card, the stat tiles and the action cards. Logs live on
/// the dedicated 运行日志 page only.
class _DashboardPage extends StatelessWidget {
  const _DashboardPage({required this.model});

  final MainFormModel model;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(DshTheme.pagePadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _HeaderCard(model: model),
          const SizedBox(height: DshTheme.gap),
          _StatRow(model: model),
          const SizedBox(height: DshTheme.gap),
          _ActionsGrid(model: model),
        ],
      ),
    );
  }
}

/// The header card: pills and title, the big service address and the meta line
/// on the left, the primary start/stop button on the right.
class _HeaderCard extends StatelessWidget {
  const _HeaderCard({required this.model});

  final MainFormModel model;

  @override
  Widget build(BuildContext context) {
    final DshPalette p = DshTheme.paletteOf(context);
    final StatusBadgeStyle style = model.badgeStyle;
    final bool stopped = model.state == DshState.stopped;
    final int? pid = model.processId;

    return DshCard(
      padding: const EdgeInsets.all(20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    StatusBadge(text: style.text, kind: style.kind),
                    Text(
                      'DSH 控制器',
                      style: TextStyle(
                        fontFamily: DshTheme.uiFont,
                        fontFamilyFallback: DshTheme.uiFontFallback,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: p.strongText,
                      ),
                    ),
                    DshPill(
                      icon: Icons.folder_outlined,
                      text: model.workingDirectoryText,
                      tooltip: '工作目录：${model.workingDirectoryText}',
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: <Widget>[
                    Text('服务地址：', style: DshTheme.mutedBody(p)),
                    Flexible(
                      child: Text(
                        model.urlText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: DshTheme.uiFont,
                          fontFamilyFallback: DshTheme.uiFontFallback,
                          fontSize: DshTheme.valueFontSize,
                          fontWeight: FontWeight.bold,
                          color: p.strongText,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        '工作目录：${model.workingDirectoryText}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: DshTheme.mutedBody(p),
                      ),
                    ),
                    Text('  |  ', style: DshTheme.mutedBody(p)),
                    Text(
                      '进程 PID：${pid == null ? '未运行' : '$pid'}',
                      style: DshTheme.mutedBody(p),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 20),
          DshPrimaryButton(
            text: stopped ? '开启 DSH' : '关闭 DSH',
            icon: stopped ? Icons.play_arrow_rounded : Icons.stop_rounded,
            enabled: stopped ? model.canStart : model.canStop,
            onTap: stopped
                ? () => unawaited(model.startDsh())
                : () => unawaited(model.stopDsh()),
          ),
        ],
      ),
    );
  }
}

/// The four equal-width stat tiles.
class _StatRow extends StatelessWidget {
  const _StatRow({required this.model});

  final MainFormModel model;

  static String _port(String url) {
    final Uri? uri = Uri.tryParse(url);
    if (uri == null || !uri.hasPort || uri.port == 0) {
      return '—';
    }
    return '${uri.port}';
  }

  @override
  Widget build(BuildContext context) {
    final DshPalette p = DshTheme.paletteOf(context);
    final StatusBadgeStyle style = model.badgeStyle;
    final int? pid = model.processId;
    final List<Widget> tiles = <Widget>[
      DshStatTile(
        icon: Icons.power_settings_new_rounded,
        tint: DshTheme.tintBlue(p),
        label: '运行状态',
        value: style.text,
        subLabel: pid == null ? '未运行' : 'PID $pid',
      ),
      DshStatTile(
        icon: Icons.lan_outlined,
        tint: DshTheme.tintPurple(p),
        label: '服务端口',
        value: _port(model.urlText),
        subLabel: 'HTTP',
      ),
      DshStatTile(
        icon: Icons.receipt_long_outlined,
        tint: DshTheme.tintTeal(p),
        label: '日志行数',
        value: '${model.lines.length}',
        subLabel: '今日日志',
      ),
      DshStatTile(
        icon: Icons.rocket_launch_outlined,
        tint: DshTheme.tintIndigo(p),
        label: '开机自启',
        value: model.autoStartEnabled ? '已开启' : '未开启',
        subLabel: '同时自启本程序',
      ),
    ];

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (int i = 0; i < tiles.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(width: 14),
            Expanded(child: tiles[i]),
          ],
        ],
      ),
    );
  }
}

/// The two action cards below the tiles: 工作目录 and 服务, one row of two equal
/// columns. 配置迁移 moved to 设置, 更改工作目录 moved to DSH管理.
class _ActionsGrid extends StatelessWidget {
  const _ActionsGrid({required this.model});

  final MainFormModel model;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Expanded(
            child: _GroupCard(
              caption: '工作目录',
              children: <Widget>[
                DshGhostButton(
                  text: '在资源管理器中打开',
                  icon: Icons.open_in_new_rounded,
                  accent: true,
                  enabled: model.canOpenWorkingDirectory,
                  onTap: model.openWorkingDirectory,
                  tooltip: '在 Windows 资源管理器中打开当前工作目录：\n'
                      '${model.workingDirectoryText}',
                ),
              ],
            ),
          ),
          const SizedBox(width: DshTheme.gap),
          Expanded(
            child: _GroupCard(
              caption: '服务',
              children: <Widget>[
                DshGhostButton(
                  text: '重启 DSH',
                  icon: Icons.refresh_rounded,
                  enabled: model.canRestart,
                  onTap: () => unawaited(model.restartDsh()),
                ),
                DshGhostButton(
                  text: '打开页面',
                  icon: Icons.public_rounded,
                  accent: true,
                  enabled: model.canOpenPage,
                  onTap: model.openDshPage,
                ),
                DshGhostButton(
                  text: '隐藏到托盘',
                  icon: Icons.visibility_off_outlined,
                  enabled: model.canHide,
                  onTap: () => unawaited(model.hideToTray()),
                  tooltip: '关闭窗口或点击此按钮时，程序会留在系统托盘。',
                ),
                DshGhostButton(
                  text: '退出并关闭 DSH',
                  icon: Icons.exit_to_app_rounded,
                  danger: true,
                  enabled: model.canExit,
                  onTap: () => unawaited(model.exitApp()),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One action group: a caption above its buttons, inside its own card.
class _GroupCard extends StatelessWidget {
  const _GroupCard({required this.caption, required this.children});

  final String caption;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final DshPalette p = DshTheme.paletteOf(context);
    return DshCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(caption, style: DshTheme.caption(p)),
          const SizedBox(height: 10),
          Wrap(spacing: 10, runSpacing: 10, children: children),
        ],
      ),
    );
  }
}

/// DSH管理: working directory plus the deploy and plugin-market actions.
class _DshManagePage extends StatelessWidget {
  const _DshManagePage({required this.model});

  final MainFormModel model;

  @override
  Widget build(BuildContext context) {
    final DshPalette p = DshTheme.paletteOf(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(DshTheme.pagePadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text('DSH管理', style: DshTheme.logTitle(p)),
          const SizedBox(height: 8),
          Text(
            '管理工作目录，部署 DSH 运行时或安装插件市场。',
            style: DshTheme.mutedBody(p),
          ),
          const SizedBox(height: 12),
          DshCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('工作目录', style: DshTheme.logTitle(p)),
                const SizedBox(height: 8),
                Text(
                  '当前工作目录：${model.workingDirectoryText}',
                  style: DshTheme.mutedBody(p),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: <Widget>[
                    DshGhostButton(
                      text: '更改工作目录…',
                      icon: Icons.folder_open_outlined,
                      accent: true,
                      enabled: model.canChangeWorkingDirectory,
                      onTap: () => unawaited(model.changeWorkingDirectory()),
                      tooltip: '更改 DSH 的默认工作目录（新会话的默认工作区）。',
                    ),
                    DshGhostButton(
                      text: '在资源管理器中打开',
                      icon: Icons.open_in_new_rounded,
                      enabled: model.canOpenWorkingDirectory,
                      onTap: model.openWorkingDirectory,
                      tooltip: '在 Windows 资源管理器中打开当前工作目录：\n'
                          '${model.workingDirectoryText}',
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: DshTheme.gap),
          DshCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('运行时与插件', style: DshTheme.logTitle(p)),
                const SizedBox(height: 8),
                Text(
                  '把 DSH 运行时部署到指定目录，或安装插件市场。',
                  style: DshTheme.mutedBody(p),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: <Widget>[
                    DshGhostButton(
                      text: '一键部署 DSH…',
                      icon: Icons.cloud_download_outlined,
                      accent: true,
                      enabled: model.canDeploy,
                      onTap: () => unawaited(model.deployDsh()),
                      tooltip: '自动安装 Node.js、最新版 DSH 和 pnpm 到本机托管运行时，'
                          '可选同时安装插件市场。',
                    ),
                    DshGhostButton(
                      text: '安装插件市场…',
                      icon: Icons.extension_outlined,
                      enabled: model.canInstallPluginMarket,
                      onTap: () => unawaited(model.installPluginMarket()),
                      tooltip: '在当前 profile 中安装 DSH 插件市场（dshmarket）。',
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 运行日志: the whole log, full height.
class _LogsPage extends StatelessWidget {
  const _LogsPage({required this.model});

  final MainFormModel model;

  @override
  Widget build(BuildContext context) {
    final DshPalette p = DshTheme.paletteOf(context);
    return Padding(
      padding: const EdgeInsets.all(DshTheme.pagePadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text('运行日志', style: DshTheme.logTitle(p)),
              const Spacer(),
              DshLinkButton(
                text: '清空日志',
                enabled: model.canClearLog,
                onTap: model.clearLog,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: DshCard(
              padding: EdgeInsets.zero,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(DshTheme.cardRadius - 1),
                child: LogPanel(lines: model.lines),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 设置: 外观, 启动, 路径, 配置迁移, 窗口 and the about block.
class _SettingsPage extends StatelessWidget {
  const _SettingsPage({required this.model});

  final MainFormModel model;

  @override
  Widget build(BuildContext context) {
    final DshPalette p = DshTheme.paletteOf(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(DshTheme.pagePadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _AppearanceCard(model: model),
          const SizedBox(height: DshTheme.gap),
          DshCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('启动', style: DshTheme.logTitle(p)),
                const SizedBox(height: 12),
                DshCheckbox(
                  value: model.autoStartEnabled,
                  enabled: model.canToggleAutoStart,
                  onChanged: (bool value) =>
                      unawaited(model.applyAutoStart(value)),
                  label: '开机时自动启动 DSH（同时自启本程序）',
                  tooltip: '勾选后，登录 Windows 时会自动启动本控制程序，并由它启动 DSH。',
                ),
              ],
            ),
          ),
          const SizedBox(height: DshTheme.gap),
          DshCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('路径', style: DshTheme.logTitle(p)),
                const SizedBox(height: 12),
                _PathRow(caption: '配置文件', value: model.configPath),
                const SizedBox(height: 10),
                _PathRow(
                  caption: '工作目录',
                  value: model.workingDirectoryText,
                  onTap: model.canOpenWorkingDirectory
                      ? model.openWorkingDirectory
                      : null,
                  tooltip: '${model.workingDirectoryText}\n'
                      '点击在 Windows 资源管理器中打开',
                ),
              ],
            ),
          ),
          const SizedBox(height: DshTheme.gap),
          DshCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('配置迁移', style: DshTheme.logTitle(p)),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: <Widget>[
                    DshGhostButton(
                      text: '导出配置…',
                      icon: Icons.archive_outlined,
                      enabled: model.canExport,
                      onTap: () => unawaited(model.exportConfig()),
                      tooltip: '把当前 profile 配置、已安装插件和控制器配置导出为一个 zip 配置包。',
                    ),
                    DshGhostButton(
                      text: '导入配置…',
                      icon: Icons.unarchive_outlined,
                      enabled: model.canImport,
                      onTap: () => unawaited(model.importConfig()),
                      tooltip: '从配置包恢复配置。导入前会自动停止并备份当前配置。',
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: DshTheme.gap),
          DshCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('窗口', style: DshTheme.logTitle(p)),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: <Widget>[
                    DshGhostButton(
                      text: '隐藏到托盘',
                      icon: Icons.visibility_off_outlined,
                      enabled: model.canHide,
                      onTap: () => unawaited(model.hideToTray()),
                      tooltip: '关闭窗口或点击此按钮时，程序会留在系统托盘。',
                    ),
                    DshGhostButton(
                      text: '退出并关闭 DSH',
                      icon: Icons.exit_to_app_rounded,
                      danger: true,
                      enabled: model.canExit,
                      onTap: () => unawaited(model.exitApp()),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: DshTheme.gap),
          DshCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('关于', style: DshTheme.logTitle(p)),
                const SizedBox(height: 10),
                Text(
                  'DSH 控制器',
                  style: TextStyle(
                    fontFamily: DshTheme.uiFont,
                    fontFamilyFallback: DshTheme.uiFontFallback,
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: p.strongText,
                  ),
                ),
                const SizedBox(height: 4),
                Text('DeepSeek Harness 本地服务管理', style: DshTheme.mutedBody(p)),
                const SizedBox(height: 4),
                Text('版本 v$kAppVersion', style: DshTheme.mutedBody(p)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The 外观 card: a three-option segmented control plus a one-line hint.
class _AppearanceCard extends StatelessWidget {
  const _AppearanceCard({required this.model});

  final MainFormModel model;

  @override
  Widget build(BuildContext context) {
    final DshPalette p = DshTheme.paletteOf(context);
    return DshCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('外观', style: DshTheme.logTitle(p)),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              for (int i = 0; i < _ThemeOption.values.length; i++) ...<Widget>[
                if (i > 0) const SizedBox(width: 10),
                Expanded(
                  child: _ThemeOptionButton(
                    option: _ThemeOption.values[i],
                    selected: model.themeMode == _ThemeOption.values[i].mode,
                    onTap: () => unawaited(
                      model.setThemeMode(_ThemeOption.values[i].mode),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '跟随系统时会随 Windows 的浅色 / 深色设置自动切换',
            style: DshTheme.caption(p),
          ),
        ],
      ),
    );
  }
}

/// One option of the 外观 segmented control.
class _ThemeOptionButton extends StatefulWidget {
  const _ThemeOptionButton({
    required this.option,
    required this.selected,
    required this.onTap,
  });

  final _ThemeOption option;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_ThemeOptionButton> createState() => _ThemeOptionButtonState();
}

class _ThemeOptionButtonState extends State<_ThemeOptionButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final DshPalette p = DshTheme.paletteOf(context);
    final bool selected = widget.selected;
    Color background = selected ? p.pill : p.neutralBackground;
    if (!selected && _hovered) {
      background = Color.lerp(background, p.hoverTarget, p.hoverAmount)!;
    }
    if (_pressed) {
      background = Color.lerp(background, p.pressedTarget, p.pressedAmount)!;
    }
    return Semantics(
      button: true,
      selected: selected,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() {
          _hovered = false;
          _pressed = false;
        }),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          onTap: widget.onTap,
          child: AnimatedScale(
            scale: _pressed ? 0.97 : 1,
            duration: DshTheme.press,
            curve: DshTheme.emphasized,
            child: AnimatedContainer(
              duration: DshTheme.pointerFeedback,
              curve: DshTheme.emphasized,
              constraints: const BoxConstraints(minHeight: 38),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: background,
                border: Border.all(
                  color: selected ? p.blueBorder : p.neutralBorder,
                ),
                borderRadius: BorderRadius.circular(DshTheme.buttonRadius),
              ),
              child: AnimatedDefaultTextStyle(
                duration: DshTheme.pointerFeedback,
                curve: DshTheme.emphasized,
                style: TextStyle(
                  fontFamily: DshTheme.uiFont,
                  fontFamilyFallback: DshTheme.uiFontFallback,
                  fontSize: DshTheme.baseFontSize,
                  fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                  color: selected ? p.strongText : p.text,
                ),
                child: Text(
                  widget.option.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PathRow extends StatelessWidget {
  const _PathRow({
    required this.caption,
    required this.value,
    this.onTap,
    this.tooltip,
  });

  final String caption;
  final String value;
  final VoidCallback? onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final DshPalette p = DshTheme.paletteOf(context);
    Widget valueText = Text(
      value,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: DshTheme.body(p),
    );
    if (onTap != null) {
      valueText = MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: valueText,
        ),
      );
    }
    final String? tip = tooltip;
    if (tip != null && tip.isNotEmpty) {
      valueText = Tooltip(message: tip, child: valueText);
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SizedBox(width: 76, child: Text(caption, style: DshTheme.caption(p))),
        const SizedBox(width: 12),
        Expanded(child: valueText),
      ],
    );
  }
}
