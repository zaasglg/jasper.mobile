import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../../core/localization/app_translations.dart';
import '../../../../core/theme/app_theme.dart';
import '../../domain/utils/planner_dates.dart';

class PlannerDayWeekStrip extends StatelessWidget {
  const PlannerDayWeekStrip({
    super.key,
    required this.selectedDate,
    required this.onSelected,
    this.now,
    this.taskCounts = const {},
  });
  final DateTime selectedDate;
  final DateTime? now;
  final Map<String, int> taskCounts;
  final ValueChanged<DateTime> onSelected;
  static const _weekdays = ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'];

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final today = plannerDate(now ?? plannerNow());
    final monday = DateTime(
      selectedDate.year,
      selectedDate.month,
      selectedDate.day - selectedDate.weekday + 1,
    );
    return LayoutBuilder(
      key: const Key('planner-day-week-strip'),
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(13) / 13;
        final width = math.max(constraints.maxWidth / 7, 44 * scale);
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (var i = 0; i < 7; i++)
                Builder(
                  builder: (context) {
                    final day = DateTime(
                      monday.year,
                      monday.month,
                      monday.day + i,
                    );
                    final selected = samePlannerDay(day, selectedDate);
                    final isToday = samePlannerDay(day, today);
                    final count = taskCounts[plannerDayString(day)] ?? 0;
                    return SizedBox(
                      width: width,
                      child: Semantics(
                        selected: selected,
                        button: true,
                        label:
                            '${tr(context, _weekdays[i])}, ${day.day}.${day.month}.${day.year}${isToday ? ', ${tr(context, 'Сегодня')}' : ''}, $count',
                        excludeSemantics: true,
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            key: ValueKey(
                              'planner-day-${plannerDayString(day)}',
                            ),
                            onTap: () => onSelected(day),
                            borderRadius: BorderRadius.circular(18),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 48),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 3,
                                  vertical: 6,
                                ),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        tr(context, _weekdays[i]),
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: selected
                                              ? colors.accent
                                              : colors.muted,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Container(
                                        key: isToday
                                            ? ValueKey(
                                                'planner-today-${plannerDayString(day)}',
                                              )
                                            : null,
                                        width: 31 * scale,
                                        height: 31 * scale,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: selected
                                              ? colors.accent
                                              : Colors.transparent,
                                        ),
                                        child: Text(
                                          '${day.day}',
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w700,
                                            color: selected
                                                ? colors.onAccent
                                                : isToday
                                                ? colors.accent
                                                : i >= 5 && !selected
                                                ? colors.muted
                                                : colors.ink,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 5),
                                      SizedBox(
                                        height: 4,
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            for (
                                              var dot = 0;
                                              dot < math.min(count, 4);
                                              dot++
                                            )
                                              Padding(
                                                padding: EdgeInsets.only(
                                                  left: dot == 0 ? 0 : 3,
                                                ),
                                                child: ClipRect(
                                                  child: Align(
                                                    alignment:
                                                        Alignment.centerLeft,
                                                    widthFactor: dot == 3
                                                        ? .5
                                                        : 1,
                                                    child: Container(
                                                      key: ValueKey(
                                                        'planner-dot-${plannerDayString(day)}-$dot',
                                                      ),
                                                      width: 4,
                                                      height: 4,
                                                      decoration: BoxDecoration(
                                                        shape: BoxShape.circle,
                                                        color: colors.accent
                                                            .withValues(
                                                              alpha: dot == 3
                                                                  ? .35
                                                                  : 1,
                                                            ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
        );
      },
    );
  }
}
