import 'package:jospar/core/localization/app_translations.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:liquid_glass_ios_widgets/liquid_glass_ios_widgets.dart';
import 'package:google_fonts/google_fonts.dart';

class PlannerTimeMode extends StatelessWidget {
  const PlannerTimeMode({
    super.key,
    required this.hasTime,
    required this.onChanged,
  });
  final bool hasTime;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final allDayLabel = tr(context, 'Весь день');
    final timedLabel = tr(context, 'Указать время');
    if (defaultTargetPlatform == TargetPlatform.iOS &&
        !MediaQuery.highContrastOf(context) &&
        MediaQuery.textScalerOf(context).scale(13) <= 16) {
      return LiquidGlassSegmentedControl(
        expand: true,
        segments: [
          LiquidGlassSegment(label: allDayLabel),
          LiquidGlassSegment(label: timedLabel),
        ],
        selectedIndex: hasTime ? 1 : 0,
        onChanged: onChanged == null
            ? null
            : (index) => onChanged?.call(index == 1),
      );
    }
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox(
      width: double.infinity,
      child: CupertinoSlidingSegmentedControl<bool>(
        groupValue: hasTime,
        padding: const EdgeInsets.all(3),
        backgroundColor: dark
            ? const Color(0xFF2C2C2E)
            : const Color(0xFFF0F0F2),
        thumbColor: dark ? const Color(0xFF636366) : Colors.white,
        disabledChildren: onChanged == null ? const {false, true} : const {},
        onValueChanged: (value) {
          if (value != null && value != hasTime) onChanged?.call(value);
        },
        children: {
          for (final timed in [false, true])
            timed: ConstrainedBox(
              key: ValueKey(
                timed ? 'planner-mode-timed' : 'planner-mode-untimed',
              ),
              constraints: const BoxConstraints(minHeight: 38),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Center(
                  child: Text(
                    timed ? timedLabel : allDayLabel,
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: hasTime == timed
                          ? FontWeight.w600
                          : FontWeight.w500,
                      color: onChanged == null
                          ? colors.onSurface.withValues(alpha: .4)
                          : colors.onSurface,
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
