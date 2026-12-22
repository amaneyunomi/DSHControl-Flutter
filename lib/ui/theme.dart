import 'package:flutter/material.dart';

/// 界面调色板：深色 / 浅色两套取值，通过 ThemeExtension 注入 ThemeData。
///
/// 组件一律通过 `DshTheme.paletteOf(context)` 取色，
/// 这样切换主题（包括运行中的对话框与日志面板）只需要重建 Theme。
@immutable
class DshPalette extends ThemeExtension<DshPalette> {
  const DshPalette({
    required this.page,
    required this.sidebar,
    required this.sidebarBorder,
    required this.card,
    required this.cardBorder,
    required this.divider,
    required this.pill,
    required this.pillBorder,
    required this.logBackground,
    required this.logForeground,
    required this.text,
    required this.strongText,
    required this.muted,
    required this.primaryGradientStart,
    required this.primaryGradientEnd,
    required this.primaryBackground,
    required this.primaryForeground,
    required this.neutralBackground,
    required this.neutralBorder,
    required this.neutralHoverBackground,
    required this.blueBackground,
    required this.blueForeground,
    required this.blueBorder,
    required this.dangerBackground,
    required this.dangerForeground,
    required this.dangerBorder,
    required this.slateForeground,
    required this.linkForeground,
    required this.linkHoverBackground,
    required this.checkboxForeground,
    required this.bannerBackground,
    required this.bannerBorder,
    required this.bannerText,
    required this.tintBlueBackground,
    required this.tintBlueForeground,
    required this.tintPurpleBackground,
    required this.tintPurpleForeground,
    required this.tintTealBackground,
    required this.tintTealForeground,
    required this.tintIndigoBackground,
    required this.tintIndigoForeground,
    required this.logoGradientStart,
    required this.logoGradientEnd,
    required this.logoBolt,
    required this.logApp,
    required this.logSuccess,
    required this.logWarning,
    required this.logError,
    required this.logOutput,
    required this.logErrorOutput,
    required this.logTimestamp,
    required this.statusRunningDot,
    required this.statusRunningText,
    required this.statusRunningBackground,
    required this.statusRunningBorder,
    required this.statusStoppedDot,
    required this.statusStoppedText,
    required this.statusStoppedBackground,
    required this.statusStoppedBorder,
    required this.statusBusyDot,
    required this.statusBusyText,
    required this.statusBusyBackground,
    required this.statusBusyBorder,
    required this.statusExternalDot,
    required this.statusExternalText,
    required this.statusExternalBackground,
    required this.statusExternalBorder,
    required this.dialogBackground,
    required this.dialogBorder,
    required this.tooltipBackground,
    required this.hoverTarget,
    required this.pressedTarget,
    required this.hoverAmount,
    required this.pressedAmount,
  });

  final Color page;
  final Color sidebar;
  final Color sidebarBorder;
  final Color card;
  final Color cardBorder;
  final Color divider;
  final Color pill;
  final Color pillBorder;
  final Color logBackground;
  final Color logForeground;
  final Color text;
  final Color strongText;
  final Color muted;
  final Color primaryGradientStart;
  final Color primaryGradientEnd;
  final Color primaryBackground;
  final Color primaryForeground;
  final Color neutralBackground;
  final Color neutralBorder;
  final Color neutralHoverBackground;
  final Color blueBackground;
  final Color blueForeground;
  final Color blueBorder;
  final Color dangerBackground;
  final Color dangerForeground;
  final Color dangerBorder;
  final Color slateForeground;
  final Color linkForeground;
  final Color linkHoverBackground;
  final Color checkboxForeground;
  final Color bannerBackground;
  final Color bannerBorder;
  final Color bannerText;
  final Color tintBlueBackground;
  final Color tintBlueForeground;
  final Color tintPurpleBackground;
  final Color tintPurpleForeground;
  final Color tintTealBackground;
  final Color tintTealForeground;
  final Color tintIndigoBackground;
  final Color tintIndigoForeground;
  final Color logoGradientStart;
  final Color logoGradientEnd;
  final Color logoBolt;
  final Color logApp;
  final Color logSuccess;
  final Color logWarning;
  final Color logError;
  final Color logOutput;
  final Color logErrorOutput;
  final Color logTimestamp;
  final Color statusRunningDot;
  final Color statusRunningText;
  final Color statusRunningBackground;
  final Color statusRunningBorder;
  final Color statusStoppedDot;
  final Color statusStoppedText;
  final Color statusStoppedBackground;
  final Color statusStoppedBorder;
  final Color statusBusyDot;
  final Color statusBusyText;
  final Color statusBusyBackground;
  final Color statusBusyBorder;
  final Color statusExternalDot;
  final Color statusExternalText;
  final Color statusExternalBackground;
  final Color statusExternalBorder;
  final Color dialogBackground;
  final Color dialogBorder;
  final Color tooltipBackground;
  final Color hoverTarget;
  final Color pressedTarget;
  final double hoverAmount;
  final double pressedAmount;

  /// 深色调色板：与改动前完全一致。
  static const DshPalette dark = DshPalette(
    page: Color(0xFF0D1117),
    sidebar: Color(0xFF0B0E13),
    sidebarBorder: Color(0xFF1F2630),
    card: Color(0xFF161B22),
    cardBorder: Color(0xFF232B36),
    divider: Color(0xFF232B36),
    pill: Color(0xFF232B36),
    pillBorder: Color(0xFF2B3440),
    logBackground: Color(0xFF0B0E13),
    logForeground: Color(0xFFE6EDF3),
    text: Color(0xFFE6EDF3),
    strongText: Color(0xFFFFFFFF),
    muted: Color(0xFF8B949E),
    primaryGradientStart: Color(0xFFAEB8FF),
    primaryGradientEnd: Color(0xFFC9B8FF),
    primaryBackground: Color(0xFFAEB8FF),
    primaryForeground: Color(0xFF1B1F3A),
    neutralBackground: Color(0xFF1C222B),
    neutralBorder: Color(0xFF2B3440),
    neutralHoverBackground: Color(0xFF2A2F38),
    blueBackground: Color(0xFF14213D),
    blueForeground: Color(0xFF60A5FA),
    blueBorder: Color(0xFF1E3A8A),
    dangerBackground: Color(0xFF1C222B),
    dangerForeground: Color(0xFFF87171),
    dangerBorder: Color(0xFF5A1F1F),
    slateForeground: Color(0xFFC9D1D9),
    linkForeground: Color(0xFFAEB8FF),
    linkHoverBackground: Color(0xFF232B36),
    checkboxForeground: Color(0xFFE6EDF3),
    bannerBackground: Color(0xFF2A1E0A),
    bannerBorder: Color(0xFF5A3D0B),
    bannerText: Color(0xFFF59E0B),
    tintBlueBackground: Color(0xFF1E3A8A),
    tintBlueForeground: Color(0xFF60A5FA),
    tintPurpleBackground: Color(0xFF3B0764),
    tintPurpleForeground: Color(0xFFC084FC),
    tintTealBackground: Color(0xFF064E3B),
    tintTealForeground: Color(0xFF34D399),
    tintIndigoBackground: Color(0xFF312E81),
    tintIndigoForeground: Color(0xFF818CF8),
    logoGradientStart: Color(0xFF3B82F6),
    logoGradientEnd: Color(0xFF6366F1),
    logoBolt: Color(0xFFFFFFFF),
    logApp: Color(0xFF93C5FD),
    logSuccess: Color(0xFF86EFAC),
    logWarning: Color(0xFFFCD34D),
    logError: Color(0xFFFCA5A5),
    logOutput: Color(0xFFE6EDF3),
    logErrorOutput: Color(0xFFFCA5A5),
    logTimestamp: Color(0xFF8B949E),
    statusRunningDot: Color(0xFF16A34A),
    statusRunningText: Color(0xFF83D4A0),
    statusRunningBackground: Color(0xFF0E281F),
    statusRunningBorder: Color(0xFF10482A),
    statusStoppedDot: Color(0xFF64748B),
    statusStoppedText: Color(0xFFA9B4C3),
    statusStoppedBackground: Color(0xFF1B212A),
    statusStoppedBorder: Color(0xFF2E3743),
    statusBusyDot: Color(0xFFD97706),
    statusBusyText: Color(0xFFEDBB70),
    statusBusyBackground: Color(0xFF2E2114),
    statusBusyBorder: Color(0xFF5B3811),
    statusExternalDot: Color(0xFF2563EB),
    statusExternalText: Color(0xFF89ADF5),
    statusExternalBackground: Color(0xFF111E39),
    statusExternalBorder: Color(0xFF163068),
    dialogBackground: Color(0xFF161B22),
    dialogBorder: Color(0xFF232B36),
    tooltipBackground: Color(0xF20B0E13),
    hoverTarget: Color(0xFFFFFFFF),
    pressedTarget: Color(0xFF000000),
    hoverAmount: 0.06,
    pressedAmount: 0.12,
  );

  /// 浅色调色板。
  static const DshPalette light = DshPalette(
    page: Color(0xFFF4F6FA),
    sidebar: Color(0xFFFFFFFF),
    sidebarBorder: Color(0xFFE2E7EF),
    card: Color(0xFFFFFFFF),
    cardBorder: Color(0xFFE2E7EF),
    divider: Color(0xFFE2E7EF),
    pill: Color(0xFFEEF1F7),
    pillBorder: Color(0xFFDCE2EC),
    logBackground: Color(0xFFF7F9FC),
    logForeground: Color(0xFF344054),
    text: Color(0xFF1B2230),
    strongText: Color(0xFF0B1220),
    muted: Color(0xFF667085),
    primaryGradientStart: Color(0xFFAEB8FF),
    primaryGradientEnd: Color(0xFFC9B8FF),
    primaryBackground: Color(0xFFAEB8FF),
    primaryForeground: Color(0xFF1B1F3A),
    neutralBackground: Color(0xFFFFFFFF),
    neutralBorder: Color(0xFFD5DCE8),
    neutralHoverBackground: Color(0xFFEEF1F7),
    blueBackground: Color(0xFFE0EAFF),
    blueForeground: Color(0xFF1D4ED8),
    blueBorder: Color(0xFF2563EB),
    dangerBackground: Color(0xFFFFF5F5),
    dangerForeground: Color(0xFFC62828),
    dangerBorder: Color(0xFFF0B4B4),
    slateForeground: Color(0xFF475467),
    linkForeground: Color(0xFF1D4ED8),
    linkHoverBackground: Color(0xFFEEF1F7),
    checkboxForeground: Color(0xFF1B2230),
    bannerBackground: Color(0xFFFFF6E5),
    bannerBorder: Color(0xFFF5C97B),
    bannerText: Color(0xFFB54708),
    tintBlueBackground: Color(0xFFDBEAFE),
    tintBlueForeground: Color(0xFF2563EB),
    tintPurpleBackground: Color(0xFFF3E8FF),
    tintPurpleForeground: Color(0xFF7C3AED),
    tintTealBackground: Color(0xFFD1FAE5),
    tintTealForeground: Color(0xFF059669),
    tintIndigoBackground: Color(0xFFE0E7FF),
    tintIndigoForeground: Color(0xFF4F46E5),
    logoGradientStart: Color(0xFF3B82F6),
    logoGradientEnd: Color(0xFF6366F1),
    logoBolt: Color(0xFFFFFFFF),
    logApp: Color(0xFF475467),
    logSuccess: Color(0xFF067647),
    logWarning: Color(0xFFB54708),
    logError: Color(0xFFC62828),
    logOutput: Color(0xFF344054),
    logErrorOutput: Color(0xFFC62828),
    logTimestamp: Color(0xFF667085),
    statusRunningDot: Color(0xFF12B76A),
    statusRunningText: Color(0xFF067647),
    statusRunningBackground: Color(0xFFE7F6EC),
    statusRunningBorder: Color(0x3312B76A),
    statusStoppedDot: Color(0xFF98A2B3),
    statusStoppedText: Color(0xFF475467),
    statusStoppedBackground: Color(0xFFEEF1F7),
    statusStoppedBorder: Color(0x3398A2B3),
    statusBusyDot: Color(0xFFF79009),
    statusBusyText: Color(0xFFB54708),
    statusBusyBackground: Color(0xFFFEF0C7),
    statusBusyBorder: Color(0x33F79009),
    statusExternalDot: Color(0xFF3B82F6),
    statusExternalText: Color(0xFF1D4ED8),
    statusExternalBackground: Color(0xFFE0EAFF),
    statusExternalBorder: Color(0x333B82F6),
    dialogBackground: Color(0xFFFFFFFF),
    dialogBorder: Color(0xFFE2E7EF),
    tooltipBackground: Color(0xF2FFFFFF),
    hoverTarget: Color(0xFF000000),
    pressedTarget: Color(0xFF000000),
    hoverAmount: 0.04,
    pressedAmount: 0.08,
  );

  @override
  DshPalette copyWith({
    Color? page,
    Color? sidebar,
    Color? sidebarBorder,
    Color? card,
    Color? cardBorder,
    Color? divider,
    Color? pill,
    Color? pillBorder,
    Color? logBackground,
    Color? logForeground,
    Color? text,
    Color? strongText,
    Color? muted,
    Color? primaryGradientStart,
    Color? primaryGradientEnd,
    Color? primaryBackground,
    Color? primaryForeground,
    Color? neutralBackground,
    Color? neutralBorder,
    Color? neutralHoverBackground,
    Color? blueBackground,
    Color? blueForeground,
    Color? blueBorder,
    Color? dangerBackground,
    Color? dangerForeground,
    Color? dangerBorder,
    Color? slateForeground,
    Color? linkForeground,
    Color? linkHoverBackground,
    Color? checkboxForeground,
    Color? bannerBackground,
    Color? bannerBorder,
    Color? bannerText,
    Color? tintBlueBackground,
    Color? tintBlueForeground,
    Color? tintPurpleBackground,
    Color? tintPurpleForeground,
    Color? tintTealBackground,
    Color? tintTealForeground,
    Color? tintIndigoBackground,
    Color? tintIndigoForeground,
    Color? logoGradientStart,
    Color? logoGradientEnd,
    Color? logoBolt,
    Color? logApp,
    Color? logSuccess,
    Color? logWarning,
    Color? logError,
    Color? logOutput,
    Color? logErrorOutput,
    Color? logTimestamp,
    Color? statusRunningDot,
    Color? statusRunningText,
    Color? statusRunningBackground,
    Color? statusRunningBorder,
    Color? statusStoppedDot,
    Color? statusStoppedText,
    Color? statusStoppedBackground,
    Color? statusStoppedBorder,
    Color? statusBusyDot,
    Color? statusBusyText,
    Color? statusBusyBackground,
    Color? statusBusyBorder,
    Color? statusExternalDot,
    Color? statusExternalText,
    Color? statusExternalBackground,
    Color? statusExternalBorder,
    Color? dialogBackground,
    Color? dialogBorder,
    Color? tooltipBackground,
    Color? hoverTarget,
    Color? pressedTarget,
    double? hoverAmount,
    double? pressedAmount,
  }) {
    return DshPalette(
      page: page ?? this.page,
      sidebar: sidebar ?? this.sidebar,
      sidebarBorder: sidebarBorder ?? this.sidebarBorder,
      card: card ?? this.card,
      cardBorder: cardBorder ?? this.cardBorder,
      divider: divider ?? this.divider,
      pill: pill ?? this.pill,
      pillBorder: pillBorder ?? this.pillBorder,
      logBackground: logBackground ?? this.logBackground,
      logForeground: logForeground ?? this.logForeground,
      text: text ?? this.text,
      strongText: strongText ?? this.strongText,
      muted: muted ?? this.muted,
      primaryGradientStart: primaryGradientStart ?? this.primaryGradientStart,
      primaryGradientEnd: primaryGradientEnd ?? this.primaryGradientEnd,
      primaryBackground: primaryBackground ?? this.primaryBackground,
      primaryForeground: primaryForeground ?? this.primaryForeground,
      neutralBackground: neutralBackground ?? this.neutralBackground,
      neutralBorder: neutralBorder ?? this.neutralBorder,
      neutralHoverBackground: neutralHoverBackground ?? this.neutralHoverBackground,
      blueBackground: blueBackground ?? this.blueBackground,
      blueForeground: blueForeground ?? this.blueForeground,
      blueBorder: blueBorder ?? this.blueBorder,
      dangerBackground: dangerBackground ?? this.dangerBackground,
      dangerForeground: dangerForeground ?? this.dangerForeground,
      dangerBorder: dangerBorder ?? this.dangerBorder,
      slateForeground: slateForeground ?? this.slateForeground,
      linkForeground: linkForeground ?? this.linkForeground,
      linkHoverBackground: linkHoverBackground ?? this.linkHoverBackground,
      checkboxForeground: checkboxForeground ?? this.checkboxForeground,
      bannerBackground: bannerBackground ?? this.bannerBackground,
      bannerBorder: bannerBorder ?? this.bannerBorder,
      bannerText: bannerText ?? this.bannerText,
      tintBlueBackground: tintBlueBackground ?? this.tintBlueBackground,
      tintBlueForeground: tintBlueForeground ?? this.tintBlueForeground,
      tintPurpleBackground: tintPurpleBackground ?? this.tintPurpleBackground,
      tintPurpleForeground: tintPurpleForeground ?? this.tintPurpleForeground,
      tintTealBackground: tintTealBackground ?? this.tintTealBackground,
      tintTealForeground: tintTealForeground ?? this.tintTealForeground,
      tintIndigoBackground: tintIndigoBackground ?? this.tintIndigoBackground,
      tintIndigoForeground: tintIndigoForeground ?? this.tintIndigoForeground,
      logoGradientStart: logoGradientStart ?? this.logoGradientStart,
      logoGradientEnd: logoGradientEnd ?? this.logoGradientEnd,
      logoBolt: logoBolt ?? this.logoBolt,
      logApp: logApp ?? this.logApp,
      logSuccess: logSuccess ?? this.logSuccess,
      logWarning: logWarning ?? this.logWarning,
      logError: logError ?? this.logError,
      logOutput: logOutput ?? this.logOutput,
      logErrorOutput: logErrorOutput ?? this.logErrorOutput,
      logTimestamp: logTimestamp ?? this.logTimestamp,
      statusRunningDot: statusRunningDot ?? this.statusRunningDot,
      statusRunningText: statusRunningText ?? this.statusRunningText,
      statusRunningBackground: statusRunningBackground ?? this.statusRunningBackground,
      statusRunningBorder: statusRunningBorder ?? this.statusRunningBorder,
      statusStoppedDot: statusStoppedDot ?? this.statusStoppedDot,
      statusStoppedText: statusStoppedText ?? this.statusStoppedText,
      statusStoppedBackground: statusStoppedBackground ?? this.statusStoppedBackground,
      statusStoppedBorder: statusStoppedBorder ?? this.statusStoppedBorder,
      statusBusyDot: statusBusyDot ?? this.statusBusyDot,
      statusBusyText: statusBusyText ?? this.statusBusyText,
      statusBusyBackground: statusBusyBackground ?? this.statusBusyBackground,
      statusBusyBorder: statusBusyBorder ?? this.statusBusyBorder,
      statusExternalDot: statusExternalDot ?? this.statusExternalDot,
      statusExternalText: statusExternalText ?? this.statusExternalText,
      statusExternalBackground: statusExternalBackground ?? this.statusExternalBackground,
      statusExternalBorder: statusExternalBorder ?? this.statusExternalBorder,
      dialogBackground: dialogBackground ?? this.dialogBackground,
      dialogBorder: dialogBorder ?? this.dialogBorder,
      tooltipBackground: tooltipBackground ?? this.tooltipBackground,
      hoverTarget: hoverTarget ?? this.hoverTarget,
      pressedTarget: pressedTarget ?? this.pressedTarget,
      hoverAmount: hoverAmount ?? this.hoverAmount,
      pressedAmount: pressedAmount ?? this.pressedAmount,
    );
  }

  @override
  DshPalette lerp(ThemeExtension<DshPalette>? other, double t) {
    if (other is! DshPalette) {
      return this;
    }
    return DshPalette(
      page: Color.lerp(page, other.page, t)!,
      sidebar: Color.lerp(sidebar, other.sidebar, t)!,
      sidebarBorder: Color.lerp(sidebarBorder, other.sidebarBorder, t)!,
      card: Color.lerp(card, other.card, t)!,
      cardBorder: Color.lerp(cardBorder, other.cardBorder, t)!,
      divider: Color.lerp(divider, other.divider, t)!,
      pill: Color.lerp(pill, other.pill, t)!,
      pillBorder: Color.lerp(pillBorder, other.pillBorder, t)!,
      logBackground: Color.lerp(logBackground, other.logBackground, t)!,
      logForeground: Color.lerp(logForeground, other.logForeground, t)!,
      text: Color.lerp(text, other.text, t)!,
      strongText: Color.lerp(strongText, other.strongText, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      primaryGradientStart: Color.lerp(primaryGradientStart, other.primaryGradientStart, t)!,
      primaryGradientEnd: Color.lerp(primaryGradientEnd, other.primaryGradientEnd, t)!,
      primaryBackground: Color.lerp(primaryBackground, other.primaryBackground, t)!,
      primaryForeground: Color.lerp(primaryForeground, other.primaryForeground, t)!,
      neutralBackground: Color.lerp(neutralBackground, other.neutralBackground, t)!,
      neutralBorder: Color.lerp(neutralBorder, other.neutralBorder, t)!,
      neutralHoverBackground: Color.lerp(neutralHoverBackground, other.neutralHoverBackground, t)!,
      blueBackground: Color.lerp(blueBackground, other.blueBackground, t)!,
      blueForeground: Color.lerp(blueForeground, other.blueForeground, t)!,
      blueBorder: Color.lerp(blueBorder, other.blueBorder, t)!,
      dangerBackground: Color.lerp(dangerBackground, other.dangerBackground, t)!,
      dangerForeground: Color.lerp(dangerForeground, other.dangerForeground, t)!,
      dangerBorder: Color.lerp(dangerBorder, other.dangerBorder, t)!,
      slateForeground: Color.lerp(slateForeground, other.slateForeground, t)!,
      linkForeground: Color.lerp(linkForeground, other.linkForeground, t)!,
      linkHoverBackground: Color.lerp(linkHoverBackground, other.linkHoverBackground, t)!,
      checkboxForeground: Color.lerp(checkboxForeground, other.checkboxForeground, t)!,
      bannerBackground: Color.lerp(bannerBackground, other.bannerBackground, t)!,
      bannerBorder: Color.lerp(bannerBorder, other.bannerBorder, t)!,
      bannerText: Color.lerp(bannerText, other.bannerText, t)!,
      tintBlueBackground: Color.lerp(tintBlueBackground, other.tintBlueBackground, t)!,
      tintBlueForeground: Color.lerp(tintBlueForeground, other.tintBlueForeground, t)!,
      tintPurpleBackground: Color.lerp(tintPurpleBackground, other.tintPurpleBackground, t)!,
      tintPurpleForeground: Color.lerp(tintPurpleForeground, other.tintPurpleForeground, t)!,
      tintTealBackground: Color.lerp(tintTealBackground, other.tintTealBackground, t)!,
      tintTealForeground: Color.lerp(tintTealForeground, other.tintTealForeground, t)!,
      tintIndigoBackground: Color.lerp(tintIndigoBackground, other.tintIndigoBackground, t)!,
      tintIndigoForeground: Color.lerp(tintIndigoForeground, other.tintIndigoForeground, t)!,
      logoGradientStart: Color.lerp(logoGradientStart, other.logoGradientStart, t)!,
      logoGradientEnd: Color.lerp(logoGradientEnd, other.logoGradientEnd, t)!,
      logoBolt: Color.lerp(logoBolt, other.logoBolt, t)!,
      logApp: Color.lerp(logApp, other.logApp, t)!,
      logSuccess: Color.lerp(logSuccess, other.logSuccess, t)!,
      logWarning: Color.lerp(logWarning, other.logWarning, t)!,
      logError: Color.lerp(logError, other.logError, t)!,
      logOutput: Color.lerp(logOutput, other.logOutput, t)!,
      logErrorOutput: Color.lerp(logErrorOutput, other.logErrorOutput, t)!,
      logTimestamp: Color.lerp(logTimestamp, other.logTimestamp, t)!,
      statusRunningDot: Color.lerp(statusRunningDot, other.statusRunningDot, t)!,
      statusRunningText: Color.lerp(statusRunningText, other.statusRunningText, t)!,
      statusRunningBackground: Color.lerp(statusRunningBackground, other.statusRunningBackground, t)!,
      statusRunningBorder: Color.lerp(statusRunningBorder, other.statusRunningBorder, t)!,
      statusStoppedDot: Color.lerp(statusStoppedDot, other.statusStoppedDot, t)!,
      statusStoppedText: Color.lerp(statusStoppedText, other.statusStoppedText, t)!,
      statusStoppedBackground: Color.lerp(statusStoppedBackground, other.statusStoppedBackground, t)!,
      statusStoppedBorder: Color.lerp(statusStoppedBorder, other.statusStoppedBorder, t)!,
      statusBusyDot: Color.lerp(statusBusyDot, other.statusBusyDot, t)!,
      statusBusyText: Color.lerp(statusBusyText, other.statusBusyText, t)!,
      statusBusyBackground: Color.lerp(statusBusyBackground, other.statusBusyBackground, t)!,
      statusBusyBorder: Color.lerp(statusBusyBorder, other.statusBusyBorder, t)!,
      statusExternalDot: Color.lerp(statusExternalDot, other.statusExternalDot, t)!,
      statusExternalText: Color.lerp(statusExternalText, other.statusExternalText, t)!,
      statusExternalBackground: Color.lerp(statusExternalBackground, other.statusExternalBackground, t)!,
      statusExternalBorder: Color.lerp(statusExternalBorder, other.statusExternalBorder, t)!,
      dialogBackground: Color.lerp(dialogBackground, other.dialogBackground, t)!,
      dialogBorder: Color.lerp(dialogBorder, other.dialogBorder, t)!,
      tooltipBackground: Color.lerp(tooltipBackground, other.tooltipBackground, t)!,
      hoverTarget: Color.lerp(hoverTarget, other.hoverTarget, t)!,
      pressedTarget: Color.lerp(pressedTarget, other.pressedTarget, t)!,
      hoverAmount: hoverAmount + (other.hoverAmount - hoverAmount) * t,
      pressedAmount: pressedAmount + (other.pressedAmount - pressedAmount) * t,
    );
  }
}

/// Background / foreground pair of a tinted icon chip.
class DshTint {
  const DshTint(this.background, this.foreground);

  final Color background;
  final Color foreground;
}

/// Fonts, metrics and theme assembly.
///
/// Colours live in [DshPalette]; every member that used to embed a colour is
/// now a function of the palette, so widgets rebuild with the ambient theme.
class DshTheme {
  const DshTheme._();

  // ---------------------------------------------------------------------
  // Fonts
  // ---------------------------------------------------------------------

  static const String uiFont = 'Microsoft YaHei UI';
  static const List<String> uiFontFallback = <String>[
    'Microsoft YaHei',
    'PingFang SC',
    'Noto Sans CJK SC',
    'Segoe UI',
  ];

  static const String monoFont = 'Consolas';
  static const List<String> monoFontFallback = <String>[
    'Cascadia Mono',
    'Courier New',
    'monospace',
  ];

  static const double baseFontSize = 12.7; // 9.5f
  static const double titleFontSize = 24.0; // 18f
  static const double valueFontSize = 22.0;
  static const double logTitleFontSize = 14.7; // 11f
  static const double linkFontSize = 12.0; // 9f
  static const double navFontSize = 12.0;

  // ---------------------------------------------------------------------
  // Metrics
  // ---------------------------------------------------------------------

  static const double sidebarWidth = 132;
  static const double sidebarItemExtent = 62;
  static const double cardRadius = 14;
  static const double buttonRadius = 8;
  static const double primaryButtonRadius = 12;
  static const double primaryButtonHeight = 56;
  static const double chipSize = 44;
  static const double pagePadding = 20;
  static const double gap = 16;

  // ---------------------------------------------------------------------
  // Motion
  // ---------------------------------------------------------------------

  /// 页面切换：淡入淡出 + 轻微横向位移。
  static const Duration pageTransition = Duration(milliseconds: 260);

  /// 数值、状态胶囊、日志新行这类小改动的交叉淡入。
  static const Duration crossFade = Duration(milliseconds: 180);

  /// 悬停、选中态这类指针反馈。
  static const Duration pointerFeedback = Duration(milliseconds: 120);

  /// 按压缩放。
  static const Duration press = Duration(milliseconds: 90);

  /// 进入 / 悬停用的减速曲线。
  static const Curve emphasized = Curves.easeOutCubic;

  /// 退出用的加速曲线。
  static const Curve exit = Curves.easeInCubic;

  // ---------------------------------------------------------------------
  // Palette
  // ---------------------------------------------------------------------

  /// 取当前主题的调色板（没有注册扩展时回退到深色）。
  static DshPalette paletteOf(BuildContext context) =>
      Theme.of(context).extension<DshPalette>() ?? DshPalette.dark;

  static DshTint tintBlue(DshPalette p) =>
      DshTint(p.tintBlueBackground, p.tintBlueForeground);

  static DshTint tintPurple(DshPalette p) =>
      DshTint(p.tintPurpleBackground, p.tintPurpleForeground);

  static DshTint tintTeal(DshPalette p) =>
      DshTint(p.tintTealBackground, p.tintTealForeground);

  static DshTint tintIndigo(DshPalette p) =>
      DshTint(p.tintIndigoBackground, p.tintIndigoForeground);

  // ---------------------------------------------------------------------
  // Text styles
  // ---------------------------------------------------------------------

  static TextStyle body(DshPalette p) => TextStyle(
    fontFamily: uiFont,
    fontFamilyFallback: uiFontFallback,
    fontSize: baseFontSize,
    color: p.text,
  );

  static TextStyle mutedBody(DshPalette p) => TextStyle(
    fontFamily: uiFont,
    fontFamilyFallback: uiFontFallback,
    fontSize: baseFontSize,
    color: p.muted,
  );

  static TextStyle caption(DshPalette p) => TextStyle(
    fontFamily: uiFont,
    fontFamilyFallback: uiFontFallback,
    fontSize: baseFontSize,
    color: p.muted,
  );

  static TextStyle title(DshPalette p) => TextStyle(
    fontFamily: uiFont,
    fontFamilyFallback: uiFontFallback,
    fontSize: titleFontSize,
    fontWeight: FontWeight.bold,
    color: p.strongText,
  );

  static TextStyle subtitleStyle(DshPalette p) => TextStyle(
    fontFamily: uiFont,
    fontFamilyFallback: uiFontFallback,
    fontSize: baseFontSize,
    color: p.muted,
  );

  static TextStyle logTitle(DshPalette p) => TextStyle(
    fontFamily: uiFont,
    fontFamilyFallback: uiFontFallback,
    fontSize: logTitleFontSize,
    fontWeight: FontWeight.bold,
    color: p.strongText,
  );

  static TextStyle link(DshPalette p) => TextStyle(
    fontFamily: uiFont,
    fontFamilyFallback: uiFontFallback,
    fontSize: linkFontSize,
    color: p.linkForeground,
  );

  static TextStyle dialogInfo(DshPalette p) => TextStyle(
    fontFamily: uiFont,
    fontFamilyFallback: uiFontFallback,
    fontSize: baseFontSize,
    color: p.text,
  );

  static TextStyle mono(Color color) => TextStyle(
    fontFamily: monoFont,
    fontFamilyFallback: monoFontFallback,
    fontSize: baseFontSize,
    color: color,
    height: 1.35,
  );

  // ---------------------------------------------------------------------
  // ThemeData
  // ---------------------------------------------------------------------

  /// 生成指定亮度的 ThemeData；不传参数时为深色（保持既有行为）。
  static ThemeData themeData([Brightness brightness = Brightness.dark]) {
    final bool isDark = brightness == Brightness.dark;
    final DshPalette p = isDark ? DshPalette.dark : DshPalette.light;
    final ColorScheme scheme = isDark
        ? ColorScheme.dark(
            primary: p.primaryBackground,
            onPrimary: p.primaryForeground,
            surface: p.card,
            onSurface: p.text,
          )
        : ColorScheme.light(
            primary: p.blueBorder,
            onPrimary: p.logoBolt,
            secondary: p.tintIndigoForeground,
            onSecondary: p.logoBolt,
            surface: p.card,
            onSurface: p.text,
            error: p.dangerForeground,
            onError: p.logoBolt,
            outline: p.cardBorder,
          );
    return ThemeData(
      brightness: brightness,
      fontFamily: uiFont,
      fontFamilyFallback: uiFontFallback,
      scaffoldBackgroundColor: p.page,
      colorScheme: scheme,
      dialogTheme: DialogThemeData(
        backgroundColor: p.dialogBackground,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(cardRadius),
          side: BorderSide(color: p.dialogBorder),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 500),
        textStyle: TextStyle(
          fontFamily: uiFont,
          fontFamilyFallback: uiFontFallback,
          fontSize: 12,
          color: p.text,
        ),
        decoration: BoxDecoration(
          color: p.tooltipBackground,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: p.pillBorder),
        ),
      ),
      extensions: <ThemeExtension<dynamic>>[p],
    );
  }
}
