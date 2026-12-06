import 'package:flutter/widgets.dart';
import 'package:jospar/core/localization/app_translations.dart';
import 'package:jospar/core/widgets/app_preference_segments.dart';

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
    return AppPreferenceSegments<bool>(
      value: hasTime,
      options: {
        false: tr(context, 'Весь день'),
        true: tr(context, 'Указать время'),
      },
      optionKeys: const {
        false: ValueKey('planner-mode-untimed'),
        true: ValueKey('planner-mode-timed'),
      },
      onChanged: onChanged == null
          ? null
          : (next) {
              if (next != hasTime) onChanged?.call(next);
            },
    );
  }
}
