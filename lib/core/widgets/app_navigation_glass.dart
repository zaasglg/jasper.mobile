import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:liquid_glass_ios_widgets/liquid_glass_ios_widgets.dart';

import '../theme/app_theme.dart';

class AppNavigationGlass extends StatelessWidget {
  const AppNavigationGlass({
    required this.child,
    this.capsule = false,
    super.key,
  });

  final Widget child;
  final bool capsule;

  static Color pageBackground(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? AppColors.of(context).chatCanvas
      : const Color(0xFFF2F2F7);

  @override
  Widget build(BuildContext context) {
    final highContrast = MediaQuery.highContrastOf(context);
    final theme = Theme.of(context);
    if (defaultTargetPlatform == TargetPlatform.iOS && !highContrast) {
      return LiquidGlassContainer(
        shape: capsule
            ? const LiquidGlassShape.rect(cornerRadius: 18)
            : const LiquidGlassShape.circle(),
        child: child,
      );
    }

    return Material(
      color: theme.brightness == Brightness.dark
          ? AppColors.of(context).subtleSurface
          : Colors.white,
      shape: StadiumBorder(
        side: highContrast
            ? BorderSide(color: theme.colorScheme.outline)
            : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}
