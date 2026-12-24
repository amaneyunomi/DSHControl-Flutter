import 'package:flutter/material.dart';

import 'theme.dart';

/// A card: themed surface, 1 px themed border, 14 px radius and no drop shadow.
class DshCard extends StatelessWidget {
  const DshCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.color,
    this.borderColor,
    this.radius = DshTheme.cardRadius,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  /// 缺省取当前主题的卡片底色。
  final Color? color;

  /// 缺省取当前主题的卡片描边色。
  final Color? borderColor;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final DshPalette p = DshTheme.paletteOf(context);
    return Container(
      decoration: BoxDecoration(
        color: color ?? p.card,
        border: Border.all(color: borderColor ?? p.cardBorder),
        borderRadius: BorderRadius.circular(radius),
      ),
      padding: padding,
      child: child,
    );
  }
}

/// A small pill with an optional leading icon.
class DshPill extends StatelessWidget {
  const DshPill({
    super.key,
    required this.text,
    this.icon,
    this.iconColor,
    this.textColor,
    this.background,
    this.borderColor,
    this.tooltip,
  });

  final String text;
  final IconData? icon;
  final Color? iconColor;
  final Color? textColor;
  final Color? background;
  final Color? borderColor;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final DshPalette p = DshTheme.paletteOf(context);
    Widget content = Container(
      constraints: const BoxConstraints(maxWidth: 280),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: background ?? p.pill,
        border: Border.all(color: borderColor ?? p.pillBorder),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: 14, color: iconColor ?? p.muted),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: DshTheme.uiFont,
                fontFamilyFallback: DshTheme.uiFontFallback,
                fontSize: 12,
                color: textColor ?? p.text,
              ),
            ),
          ),
        ],
      ),
    );

    final String? tip = tooltip;
    if (tip != null && tip.isNotEmpty) {
      content = Tooltip(message: tip, child: content);
    }
    return content;
  }
}

/// Cross-fades between two children that differ in size, keeping both at the
/// top-left corner so the new child does not jump when the old one leaves.
class DshCrossFade extends StatelessWidget {
  const DshCrossFade({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: DshTheme.crossFade,
      switchInCurve: DshTheme.emphasized,
      switchOutCurve: DshTheme.exit,
      layoutBuilder: (Widget? currentChild, List<Widget> previousChildren) {
        return Stack(
          alignment: Alignment.topLeft,
          children: <Widget>[
            ...previousChildren,
            ?currentChild,
          ],
        );
      },
      child: child,
    );
  }
}

/// One of the four stat tiles: tinted 44 px icon chip, muted label, large bold
/// value and an optional muted sub-label.
class DshStatTile extends StatelessWidget {
  const DshStatTile({
    super.key,
    required this.icon,
    required this.tint,
    required this.label,
    required this.value,
    this.subLabel,
  });

  final IconData icon;
  final DshTint tint;
  final String label;
  final String value;
  final String? subLabel;

  @override
  Widget build(BuildContext context) {
    final DshPalette p = DshTheme.paletteOf(context);
    final String? sub = subLabel;
    return DshCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: DshTheme.chipSize,
            height: DshTheme.chipSize,
            decoration: BoxDecoration(
              color: tint.background,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 22, color: tint.foreground),
          ),
          const SizedBox(height: 12),
          Text(label, style: DshTheme.caption(p)),
          const SizedBox(height: 4),
          // 数值变化时交叉淡入，而不是直接替换。
          DshCrossFade(
            child: Text(
              value,
              key: ValueKey<String>(value),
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
          if (sub != null) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              sub,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: DshTheme.mutedBody(p),
            ),
          ],
        ],
      ),
    );
  }
}

/// The large periwinkle primary button of the header card.
class DshPrimaryButton extends StatefulWidget {
  const DshPrimaryButton({
    super.key,
    required this.text,
    required this.onTap,
    this.icon = Icons.play_arrow_rounded,
    this.enabled = true,
    this.tooltip,
  });

  final String text;
  final VoidCallback? onTap;
  final IconData icon;
  final bool enabled;
  final String? tooltip;

  @override
  State<DshPrimaryButton> createState() => _DshPrimaryButtonState();
}

class _DshPrimaryButtonState extends State<DshPrimaryButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final DshPalette p = DshTheme.paletteOf(context);
    final bool enabled = widget.enabled && widget.onTap != null;
    final List<Color> colors = enabled
        ? <Color>[p.primaryGradientStart, p.primaryGradientEnd]
        : <Color>[
            Color.lerp(p.primaryGradientStart, p.card, 0.72)!,
            Color.lerp(p.primaryGradientEnd, p.card, 0.72)!,
          ];
    if (enabled && _pressed) {
      colors[0] = Color.lerp(colors[0], Colors.black, 0.08)!;
      colors[1] = Color.lerp(colors[1], Colors.black, 0.08)!;
    } else if (enabled && _hovered) {
      colors[0] = Color.lerp(colors[0], Colors.white, 0.12)!;
      colors[1] = Color.lerp(colors[1], Colors.white, 0.12)!;
    }

    Widget content = MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
        onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
        onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
        onTap: enabled ? widget.onTap : null,
        child: AnimatedScale(
          scale: enabled && _pressed ? 0.97 : 1,
          duration: DshTheme.press,
          curve: DshTheme.emphasized,
          child: AnimatedContainer(
            duration: DshTheme.pointerFeedback,
            curve: DshTheme.emphasized,
            constraints: const BoxConstraints(minWidth: 168),
            height: DshTheme.primaryButtonHeight,
            padding: const EdgeInsets.symmetric(horizontal: 22),
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: colors),
              borderRadius: BorderRadius.circular(DshTheme.primaryButtonRadius),
            ),
            // 启动 / 停止切换时图标与文字交叉淡入。
            child: AnimatedSwitcher(
              duration: DshTheme.crossFade,
              child: Row(
                key: ValueKey<String>(
                  '${widget.icon.codePoint}-${widget.text}',
                ),
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Icon(
                    widget.icon,
                    size: 20,
                    color: enabled ? p.primaryForeground : p.muted,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    widget.text,
                    style: TextStyle(
                      fontFamily: DshTheme.uiFont,
                      fontFamilyFallback: DshTheme.uiFontFallback,
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: enabled ? p.primaryForeground : p.muted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    final String? tip = widget.tooltip;
    if (tip != null && tip.isNotEmpty) {
      content = Tooltip(message: tip, child: content);
    }
    return content;
  }
}

/// A borderless button used for the action rows.
class DshGhostButton extends StatefulWidget {
  const DshGhostButton({
    super.key,
    required this.text,
    required this.onTap,
    this.icon,
    this.enabled = true,
    this.tooltip,
    this.danger = false,
    this.accent = false,
  });

  final String text;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool enabled;
  final String? tooltip;
  final bool danger;
  final bool accent;

  @override
  State<DshGhostButton> createState() => _DshGhostButtonState();
}

class _DshGhostButtonState extends State<DshGhostButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final DshPalette p = DshTheme.paletteOf(context);
    final bool enabled = widget.enabled && widget.onTap != null;
    final Color baseForeground = widget.danger
        ? p.dangerForeground
        : widget.accent
        ? p.blueForeground
        : p.text;
    final Color foreground = enabled
        ? baseForeground
        : Color.lerp(baseForeground, p.card, 0.6)!;
    final Color baseBorder = widget.danger
        ? p.dangerBorder
        : widget.accent
        ? p.blueBorder
        : p.neutralBorder;
    final Color border = enabled
        ? baseBorder
        : Color.lerp(baseBorder, p.card, 0.6)!;
    final Color baseBackground = widget.danger
        ? p.dangerBackground
        : p.neutralBackground;
    Color background = baseBackground;
    if (enabled && _hovered) {
      background = Color.lerp(baseBackground, p.hoverTarget, p.hoverAmount)!;
    }
    if (enabled && _pressed) {
      background = Color.lerp(background, p.pressedTarget, p.pressedAmount)!;
    }

    Widget content = MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
        onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
        onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
        onTap: enabled ? widget.onTap : null,
        child: AnimatedScale(
          scale: enabled && _pressed ? 0.97 : 1,
          duration: DshTheme.press,
          curve: DshTheme.emphasized,
          child: AnimatedContainer(
            duration: DshTheme.pointerFeedback,
            curve: DshTheme.emphasized,
            constraints: const BoxConstraints(minHeight: 38),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: background,
              border: Border.all(color: border),
              borderRadius: BorderRadius.circular(DshTheme.buttonRadius),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (widget.icon != null) ...<Widget>[
                  Icon(widget.icon, size: 16, color: foreground),
                  const SizedBox(width: 8),
                ],
                Text(
                  widget.text,
                  style: TextStyle(
                    fontFamily: DshTheme.uiFont,
                    fontFamilyFallback: DshTheme.uiFontFallback,
                    fontSize: DshTheme.baseFontSize,
                    color: foreground,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    final String? tip = widget.tooltip;
    if (tip != null && tip.isNotEmpty) {
      content = Tooltip(message: tip, child: content);
    }
    return content;
  }
}

/// One sidebar navigation entry: an outlined icon above a 12 px label, the
/// active entry sitting on a rounded pill.
class DshSidebarItem extends StatefulWidget {
  const DshSidebarItem({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.showSelectionPill = true,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// 为 false 时不画自己的选中底色，由外层滑动的药丸负责。
  final bool showSelectionPill;

  @override
  State<DshSidebarItem> createState() => _DshSidebarItemState();
}

class _DshSidebarItemState extends State<DshSidebarItem> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final DshPalette p = DshTheme.paletteOf(context);
    final Color color = widget.selected ? p.strongText : p.muted;
    final Color background = widget.selected
        ? (widget.showSelectionPill ? p.pill : Colors.transparent)
        : _hovered
        ? Color.lerp(p.pill, p.sidebar, 0.55)!
        : Colors.transparent;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          child: AnimatedScale(
            scale: _pressed ? 0.96 : 1,
            duration: DshTheme.press,
            curve: DshTheme.emphasized,
            child: AnimatedContainer(
              duration: DshTheme.pointerFeedback,
              curve: DshTheme.emphasized,
              height: DshTheme.sidebarItemExtent - 6,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: background,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  TweenAnimationBuilder<Color?>(
                    tween: ColorTween(end: color),
                    duration: DshTheme.pointerFeedback,
                    curve: DshTheme.emphasized,
                    builder:
                        (BuildContext context, Color? value, Widget? child) =>
                            Icon(widget.icon, size: 20, color: value),
                  ),
                  const SizedBox(height: 4),
                  AnimatedDefaultTextStyle(
                    duration: DshTheme.pointerFeedback,
                    curve: DshTheme.emphasized,
                    style: TextStyle(
                      fontFamily: DshTheme.uiFont,
                      fontFamilyFallback: DshTheme.uiFontFallback,
                      fontSize: DshTheme.navFontSize,
                      fontWeight: widget.selected
                          ? FontWeight.bold
                          : FontWeight.normal,
                      color: color,
                    ),
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The amber notice bar shown above the page content.
class DshBanner extends StatelessWidget {
  const DshBanner({
    super.key,
    required this.text,
    this.icon = Icons.warning_amber_rounded,
    this.actionLabel,
    this.onAction,
  });

  final String text;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final DshPalette p = DshTheme.paletteOf(context);
    final String? action = actionLabel;
    return Container(
      margin: const EdgeInsets.fromLTRB(
        DshTheme.pagePadding,
        DshTheme.pagePadding,
        DshTheme.pagePadding,
        0,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: p.bannerBackground,
        border: Border.all(color: p.bannerBorder),
        borderRadius: BorderRadius.circular(DshTheme.cardRadius),
      ),
      child: Row(
        children: <Widget>[
          Icon(icon, size: 20, color: p.bannerText),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontFamily: DshTheme.uiFont,
                fontFamilyFallback: DshTheme.uiFontFallback,
                fontSize: DshTheme.baseFontSize,
                fontWeight: FontWeight.bold,
                color: p.bannerText,
              ),
            ),
          ),
          if (action != null && onAction != null) ...<Widget>[
            const SizedBox(width: 12),
            MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onAction,
                child: Text(
                  action,
                  style: TextStyle(
                    fontFamily: DshTheme.uiFont,
                    fontFamilyFallback: DshTheme.uiFontFallback,
                    fontSize: DshTheme.baseFontSize,
                    fontWeight: FontWeight.bold,
                    color: p.bannerText,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Flat button, 1 px border, 8 px radius; used by the option dialogs and
/// anywhere a plain button is enough.
class DshButton extends StatefulWidget {
  const DshButton({
    super.key,
    required this.text,
    required this.background,
    required this.foreground,
    required this.border,
    this.minWidth = 0,
    this.minHeight = 38,
    this.bold = false,
    this.enabled = true,
    this.onTap,
    this.tooltip,
    this.margin = const EdgeInsets.only(right: 8),
  });

  final String text;
  final Color background;
  final Color foreground;
  final Color border;
  final double minWidth;
  final double minHeight;
  final bool bold;
  final bool enabled;
  final VoidCallback? onTap;
  final String? tooltip;
  final EdgeInsetsGeometry margin;

  @override
  State<DshButton> createState() => _DshButtonState();
}

class _DshButtonState extends State<DshButton> {
  bool _hovered = false;
  bool _pressed = false;

  void _setHovered(bool value) {
    if (_hovered == value) {
      return;
    }
    setState(() {
      _hovered = value;
      if (!value) {
        _pressed = false;
      }
    });
  }

  void _setPressed(bool value) {
    if (_pressed == value) {
      return;
    }
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final DshPalette p = DshTheme.paletteOf(context);
    final bool enabled = widget.enabled && widget.onTap != null;

    Color background = widget.background;
    if (enabled) {
      if (_pressed) {
        background = Color.lerp(
          background,
          p.pressedTarget,
          p.pressedAmount,
        )!;
      } else if (_hovered) {
        background = Color.lerp(background, p.hoverTarget, p.hoverAmount)!;
      }
    }
    final Color foreground = enabled
        ? widget.foreground
        : Color.lerp(widget.foreground, p.card, 0.6)!;
    final Color border = enabled
        ? widget.border
        : Color.lerp(widget.border, p.card, 0.5)!;

    Widget content = MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => _setHovered(true),
      onExit: (_) => _setHovered(false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => _setPressed(true) : null,
        onTapUp: enabled ? (_) => _setPressed(false) : null,
        onTapCancel: enabled ? () => _setPressed(false) : null,
        onTap: enabled ? widget.onTap : null,
        child: AnimatedScale(
          scale: enabled && _pressed ? 0.97 : 1,
          duration: DshTheme.press,
          curve: DshTheme.emphasized,
          child: AnimatedContainer(
            duration: DshTheme.pointerFeedback,
            curve: DshTheme.emphasized,
            constraints: BoxConstraints(
              minWidth: widget.minWidth,
              minHeight: widget.minHeight,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: background,
              border: Border.all(color: border),
              borderRadius: BorderRadius.circular(DshTheme.buttonRadius),
            ),
            child: Text(
              widget.text,
              style: TextStyle(
                fontFamily: DshTheme.uiFont,
                fontFamilyFallback: DshTheme.uiFontFallback,
                fontSize: DshTheme.baseFontSize,
                fontWeight: widget.bold ? FontWeight.bold : FontWeight.normal,
                color: foreground,
              ),
            ),
          ),
        ),
      ),
    );

    final String? tooltip = widget.tooltip;
    if (tooltip != null && tooltip.isNotEmpty) {
      content = Tooltip(message: tooltip, child: content);
    }

    return Padding(padding: widget.margin, child: content);
  }
}

/// Borderless text action ("清空日志") with a themed hover background.
class DshLinkButton extends StatefulWidget {
  const DshLinkButton({
    super.key,
    required this.text,
    required this.onTap,
    this.enabled = true,
    this.width = 78,
    this.height = 26,
  });

  final String text;
  final VoidCallback? onTap;
  final bool enabled;
  final double width;
  final double height;

  @override
  State<DshLinkButton> createState() => _DshLinkButtonState();
}

class _DshLinkButtonState extends State<DshLinkButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final DshPalette p = DshTheme.paletteOf(context);
    final bool enabled = widget.enabled && widget.onTap != null;
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
        onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
        onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
        onTap: enabled ? widget.onTap : null,
        child: AnimatedScale(
          scale: enabled && _pressed ? 0.96 : 1,
          duration: DshTheme.press,
          curve: DshTheme.emphasized,
          child: AnimatedContainer(
            duration: DshTheme.pointerFeedback,
            curve: DshTheme.emphasized,
            width: widget.width,
            height: widget.height,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _hovered && enabled
                  ? p.linkHoverBackground
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(DshTheme.buttonRadius),
            ),
            child: Text(
              widget.text,
              style: DshTheme.link(p).copyWith(
                color: enabled
                    ? p.linkForeground
                    : Color.lerp(p.linkForeground, p.card, 0.6),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The checkbox used by the dashboard, the settings page and the option
/// dialogs.
class DshCheckbox extends StatelessWidget {
  const DshCheckbox({
    super.key,
    required this.value,
    required this.onChanged,
    required this.label,
    this.enabled = true,
    this.tooltip,
    this.padding = EdgeInsets.zero,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final String label;
  final bool enabled;
  final String? tooltip;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final DshPalette p = DshTheme.paletteOf(context);
    final bool interactive = enabled && onChanged != null;

    Widget row = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(top: 2),
          // 勾是逐步画出来的，而不是整条突然出现。
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(end: value ? 1 : 0),
            duration: DshTheme.crossFade,
            curve: DshTheme.emphasized,
            builder:
                (BuildContext context, double progress, Widget? child) {
                  return CustomPaint(
                    size: const Size(14, 14),
                    painter: _CheckBoxPainter(
                      progress: progress,
                      enabled: interactive,
                      palette: p,
                    ),
                  );
                },
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            label,
            style: TextStyle(
              fontFamily: DshTheme.uiFont,
              fontFamilyFallback: DshTheme.uiFontFallback,
              fontSize: DshTheme.baseFontSize,
              color: interactive ? p.checkboxForeground : p.muted,
            ),
          ),
        ),
      ],
    );

    if (padding != EdgeInsets.zero) {
      row = Padding(padding: padding, child: row);
    }

    Widget content = MouseRegion(
      cursor: interactive ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: interactive ? () => onChanged!(!value) : null,
        child: row,
      ),
    );

    final String? tip = tooltip;
    if (tip != null && tip.isNotEmpty) {
      content = Tooltip(message: tip, child: content);
    }

    return content;
  }
}

class _CheckBoxPainter extends CustomPainter {
  const _CheckBoxPainter({
    required this.progress,
    required this.enabled,
    required this.palette,
  });

  /// 0 = 未选中，1 = 选中；中间值画出半截勾。
  final double progress;
  final bool enabled;
  final DshPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect rect = (Offset.zero & size).deflate(0.5);
    final RRect rounded = RRect.fromRectAndRadius(rect, const Radius.circular(3));
    canvas.drawRRect(
      rounded,
      Paint()
        ..color = Color.lerp(
          palette.neutralBackground,
          palette.primaryBackground,
          progress.clamp(0, 1),
        )!,
    );
    canvas.drawRRect(
      rounded,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = enabled ? palette.pillBorder : palette.cardBorder,
    );
    if (progress <= 0) {
      return;
    }
    final Paint check = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = enabled ? palette.primaryForeground : palette.muted;
    final Path path = Path()
      ..moveTo(3, 7.2)
      ..lineTo(6, 10.2)
      ..lineTo(11, 3.8);
    if (progress >= 1) {
      canvas.drawPath(path, check);
      return;
    }
    final Path partial = Path()..moveTo(3, 7.2);
    // 勾由两段折线组成，按 progress 逐段画出，而不是整条突然出现。
    const double firstLeg = 4.2426; // (3, 7.2) → (6, 10.2)
    const double secondLeg = 8.1216; // (6, 10.2) → (11, 3.8)
    final double drawn = progress.clamp(0, 1) * (firstLeg + secondLeg);
    if (drawn <= firstLeg) {
      final double t = drawn / firstLeg;
      partial.lineTo(3 + 3 * t, 7.2 + 3 * t);
    } else {
      final double t = (drawn - firstLeg) / secondLeg;
      partial.lineTo(6, 10.2);
      partial.lineTo(6 + 5 * t, 10.2 - 6.4 * t);
    }
    canvas.drawPath(partial, check);
  }

  @override
  bool shouldRepaint(covariant _CheckBoxPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.enabled != enabled ||
        oldDelegate.palette != palette;
  }
}
