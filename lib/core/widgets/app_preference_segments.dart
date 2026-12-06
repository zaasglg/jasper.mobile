import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:liquid_glass_ios_widgets/liquid_glass_ios_widgets.dart';

class AppPreferenceSegments<T extends Object> extends StatelessWidget {
  const AppPreferenceSegments({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.optionKeys = const {},
    this.enabled = true,
  });

  final Map<T, String> options;
  final T value;
  final ValueChanged<T>? onChanged;
  final Map<T, Key> optionKeys;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final change = enabled ? onChanged : null;
    if (defaultTargetPlatform == TargetPlatform.iOS &&
        !MediaQuery.highContrastOf(context) &&
        MediaQuery.textScalerOf(context).scale(13) <= 16) {
      final values = options.keys.toList(growable: false);
      return LiquidGlassSegmentedControl(
        expand: true,
        segments: [
          for (final label in options.values) LiquidGlassSegment(label: label),
        ],
        selectedIndex: values.indexOf(value),
        onChanged: change == null ? null : (index) => change(values[index]),
      );
    }
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return SizedBox(
      width: double.infinity,
      child: CupertinoSlidingSegmentedControl<T>(
        groupValue: value,
        padding: const EdgeInsets.all(3),
        backgroundColor: dark
            ? const Color(0xFF2C2C2E)
            : const Color(0xFFF0F0F2),
        thumbColor: dark ? const Color(0xFF636366) : Colors.white,
        disabledChildren: change == null ? options.keys.toSet() : <T>{},
        onValueChanged: (next) {
          if (next != null) change?.call(next);
        },
        children: {
          for (final option in options.entries)
            option.key: ConstrainedBox(
              key: optionKeys[option.key],
              constraints: const BoxConstraints(minHeight: 38),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Center(
                  child: Text(
                    option.value,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontSize: 13,
                      fontWeight: value == option.key
                          ? FontWeight.w600
                          : FontWeight.w500,
                      color: change == null
                          ? theme.colorScheme.onSurface.withValues(alpha: .4)
                          : theme.colorScheme.onSurface,
                    ),
                  ),
                ),
              ),
            ),
        },
      ),
    );
  }
}
