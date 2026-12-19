import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';

/// Surface roles and geometry for the project board.
abstract final class BoardStyle {
  static const canvas = AppColors.canvas;
  static const column = Color(0xFFE8E9EF);
  static const counter = Color(0xFFDDDFE7);
  static const ink = Color(0xFF20212C);
  static const metadata = Color(0xFF626675);
  static const columnWidth = 320.0;
  static const toolbarHeight = 48.0;
  static const projectHeaderHeight = 104.0;
  static const cardTitleSize = 15.0;
  static const columnTitleSize = 15.0;
  static const iconSize = 20.0;

  static Color background(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? Theme.of(context).colorScheme.surface
      : canvas;

  static Color columnBackground(BuildContext context, Color? color) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    if (color == null) {
      return dark ? theme.colorScheme.surfaceContainerHigh : column;
    }
    // Same surface colors and sRGB mix as the web board.
    final surface = dark ? const Color(0xFF222222) : const Color(0xFFF7F7F5);
    return Color.alphaBlend(color.withValues(alpha: color.a * .25), surface);
  }

  static Color badgeBackground(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? Theme.of(context).colorScheme.surfaceContainerHighest
      : counter;

  static Color get accent => AppColors.accent;
}
