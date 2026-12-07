import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:liquid_glass_ios_widgets/liquid_glass_ios_widgets.dart';

import '../theme/app_theme.dart';

class AppComposerSurface extends StatelessWidget {
  const AppComposerSurface({
    required this.child,
    this.circular = false,
    this.accent = false,
    this.useGlass = true,
    super.key,
  });

  final Widget child;
  final bool circular;
  final bool accent;
  final bool useGlass;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final highContrast = MediaQuery.highContrastOf(context);
    final shape = circular
        ? const LiquidGlassShape.circle()
        : const LiquidGlassShape.rect(cornerRadius: 24);

    if (useGlass &&
        defaultTargetPlatform == TargetPlatform.iOS &&
        !highContrast &&
        !accent) {
      return LiquidGlassContainer(shape: shape, child: child);
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: accent ? colors.accent : colors.subtleSurface,
        shape: circular ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: circular ? null : BorderRadius.circular(24),
        border: !accent && (useGlass || highContrast)
            ? Border.all(color: highContrast ? colors.ink : colors.border)
            : null,
      ),
      child: child,
    );
  }
}
