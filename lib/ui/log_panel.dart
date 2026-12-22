import 'package:flutter/material.dart';

import 'theme.dart';

/// 一行日志的配色类别；具体颜色在渲染时从当前调色板取，主题切换即时生效。
enum LogTone { app, success, warning, error, output, errorOutput }

/// One rendered log line (the WinForms `RichTextBox` appends runs of text with
/// a per-run colour; every line here has a single tone).
class LogLine {
  const LogLine(this.text, this.tone);

  final String text;
  final LogTone tone;

  /// 当前主题下这一行的颜色。
  Color colorOf(DshPalette p) {
    switch (tone) {
      case LogTone.app:
        return p.logApp;
      case LogTone.success:
        return p.logSuccess;
      case LogTone.warning:
        return p.logWarning;
      case LogTone.error:
        return p.logError;
      case LogTone.output:
        return p.logOutput;
      case LogTone.errorOutput:
        return p.logErrorOutput;
    }
  }
}

/// Port of the log `RichTextBox`: read-only, word wrapped, vertical scrollbar,
/// Consolas 9.5f on the themed log surface.
class LogPanel extends StatefulWidget {
  const LogPanel({
    super.key,
    required this.lines,
    this.controller,
  });

  final List<LogLine> lines;

  /// 可选的外部滚动控制器。不传时面板自己创建一个：页面切换的交叉淡入期间
  /// 会有两个面板同时存在，各自持有控制器才不会互相抢占同一个滚动位置。
  final ScrollController? controller;

  @override
  State<LogPanel> createState() => _LogPanelState();
}

class _LogPanelState extends State<LogPanel> {
  ScrollController? _ownController;

  ScrollController get _controller =>
      widget.controller ?? (_ownController ??= ScrollController());

  @override
  void initState() {
    super.initState();
    // 面板创建时直接停在日志末尾，和终端一致。
    WidgetsBinding.instance.addPostFrameCallback((_) => _stickToBottom());
  }

  @override
  void didUpdateWidget(covariant LogPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.lines.length > oldWidget.lines.length) {
      // 追加日志后滚到末尾（对应 WinForms 的 ScrollToCaret）。
      WidgetsBinding.instance.addPostFrameCallback((_) => _stickToBottom());
    }
  }

  @override
  void dispose() {
    _ownController?.dispose();
    super.dispose();
  }

  void _stickToBottom() {
    if (!mounted) {
      return;
    }
    final ScrollController controller = _controller;
    if (controller.hasClients) {
      controller.jumpTo(controller.position.maxScrollExtent);
    }
  }

  @override
  Widget build(BuildContext context) {
    final DshPalette p = DshTheme.paletteOf(context);
    final ScrollController controller = _controller;
    return Container(
      color: p.logBackground,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Scrollbar(
        controller: controller,
        thumbVisibility: true,
        child: SelectionArea(
          child: ListView.builder(
            controller: controller,
            primary: false,
            padding: EdgeInsets.zero,
            itemCount: widget.lines.length,
            itemBuilder: (BuildContext context, int index) {
              final LogLine line = widget.lines[index];
              final Widget text = Text(
                line.text,
                style: DshTheme.mono(line.colorOf(p)),
              );
              // 最新追加的一行淡入；已有的行保持不动，滚动时不会反复重播。
              return index == widget.lines.length - 1
                  ? _FadeInLine(child: text)
                  : text;
            },
          ),
        ),
      ),
    );
  }
}

/// Fades a freshly appended log line in over [DshTheme.crossFade].
class _FadeInLine extends StatelessWidget {
  const _FadeInLine({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: DshTheme.crossFade,
      curve: DshTheme.emphasized,
      builder: (BuildContext context, double value, Widget? built) =>
          Opacity(opacity: value.clamp(0, 1), child: child),
    );
  }
}
