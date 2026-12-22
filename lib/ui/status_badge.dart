import 'package:flutter/material.dart';

import 'theme.dart';

/// 状态种类：决定状态胶囊的点、文字、底色与描边（全部来自调色板）。
enum DshStatusKind { stopped, busy, running, external }

/// The status pill: a coloured dot plus a bold label on a tinted surface.
/// The model supplies the text and the kind; every colour comes from the
/// ambient palette so the pill follows the theme.
class StatusBadge extends StatelessWidget {
  const StatusBadge({
    super.key,
    required this.text,
    required this.kind,
    this.dense = false,
  });

  final String text;
  final DshStatusKind kind;

  /// Smaller variant used under the app name in the sidebar.
  final bool dense;

  static const double width = 142;
  static const double height = 34;

  @override
  Widget build(BuildContext context) {
    final DshPalette p = DshTheme.paletteOf(context);
    final Color dot;
    final Color foreground;
    final Color background;
    final Color border;
    switch (kind) {
      case DshStatusKind.running:
        dot = p.statusRunningDot;
        foreground = p.statusRunningText;
        background = p.statusRunningBackground;
        border = p.statusRunningBorder;
      case DshStatusKind.busy:
        dot = p.statusBusyDot;
        foreground = p.statusBusyText;
        background = p.statusBusyBackground;
        border = p.statusBusyBorder;
      case DshStatusKind.external:
        dot = p.statusExternalDot;
        foreground = p.statusExternalText;
        background = p.statusExternalBackground;
        border = p.statusExternalBorder;
      case DshStatusKind.stopped:
        dot = p.statusStoppedDot;
        foreground = p.statusStoppedText;
        background = p.statusStoppedBackground;
        border = p.statusStoppedBorder;
    }

    // 状态变化时底色、描边、圆点与文字颜色一起渐变，宽度变化用 AnimatedSize
    // 平滑过渡。
    return AnimatedSize(
      duration: DshTheme.crossFade,
      curve: DshTheme.emphasized,
      child: AnimatedContainer(
        duration: DshTheme.crossFade,
        curve: DshTheme.emphasized,
        constraints: BoxConstraints(maxWidth: dense ? 112 : width),
        padding: EdgeInsets.symmetric(
          horizontal: dense ? 8 : 12,
          vertical: dense ? 3 : 6,
        ),
        decoration: BoxDecoration(
          color: background,
          border: Border.all(color: border),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            TweenAnimationBuilder<Color?>(
              tween: ColorTween(end: dot),
              duration: DshTheme.crossFade,
              curve: DshTheme.emphasized,
              builder:
                  (BuildContext context, Color? value, Widget? child) =>
                      Container(
                        width: dense ? 6 : 8,
                        height: dense ? 6 : 8,
                        decoration: BoxDecoration(
                          color: value,
                          shape: BoxShape.circle,
                        ),
                      ),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: AnimatedDefaultTextStyle(
                duration: DshTheme.crossFade,
                curve: DshTheme.emphasized,
                style: TextStyle(
                  fontFamily: DshTheme.uiFont,
                  fontFamilyFallback: DshTheme.uiFontFallback,
                  fontSize: dense ? 11 : DshTheme.baseFontSize,
                  fontWeight: FontWeight.bold,
                  color: foreground,
                ),
                child: Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  softWrap: false,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One entry of `MainForm.UpdateUi`: the label and the kind of the pill.
class StatusBadgeStyle {
  const StatusBadgeStyle(this.text, this.kind);

  final String text;
  final DshStatusKind kind;
}
