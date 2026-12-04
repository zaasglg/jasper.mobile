import 'package:jospar/core/localization/app_translations.dart';
import 'package:jospar/core/widgets/app_time_picker.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../core/theme/app_theme.dart';

class PlannerTimeField extends StatelessWidget {
  const PlannerTimeField({
    super.key,
    required this.time,
    required this.onChanged,
  });
  final TimeOfDay time;
  final ValueChanged<TimeOfDay>? onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final value =
        '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
    return Semantics(
      button: true,
      label: tr(context, "Время начала, {p0}", {'p0': value}),
      child: Material(
        color: dark ? const Color(0xFF242424) : const Color(0xFFF7F7F7),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: dark ? const Color(0xFF3C3C3C) : const Color(0xFFE5E5E5),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onChanged == null
              ? null
              : () async {
                  final result = await showPlannerTimePicker(context, time);
                  if (context.mounted && result != null) {
                    onChanged?.call(result);
                  }
                },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                const Icon(
                  LucideIcons.clock3,
                  size: 19,
                  color: AppColors.accent,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    tr(context, 'Время начала'),
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: dark ? const Color(0xFF303030) : Colors.white,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    value,
                    style: GoogleFonts.inter(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: onChanged == null
                          ? colors.onSurfaceVariant
                          : colors.onSurface,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  LucideIcons.chevronsUpDown,
                  size: 15,
                  color: colors.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<TimeOfDay?> showPlannerTimePicker(
  BuildContext context,
  TimeOfDay initial,
) => showAppTimePicker(
  context,
  initial,
  title: 'Время начала',
  doneKey: const Key('planner-time-done'),
);
