import 'package:jospar/core/localization/app_translations.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../core/theme/app_theme.dart';

/// Opens the iOS-style wheel time picker used everywhere in the app.
///
/// The returned value is `null` when the user cancels, so callers keep their
/// previous time until "Готово" is pressed.
Future<TimeOfDay?> showAppTimePicker(
  BuildContext context,
  TimeOfDay initial, {
  String? title,
  Key doneKey = const Key('app-time-done'),
}) {
  return showAppWheelPicker<TimeOfDay>(
    context,
    initial: initial,
    title: title ?? 'Время начала',
    doneKey: doneKey,
    builder: (_, select) => CupertinoDatePicker(
      mode: CupertinoDatePickerMode.time,
      use24hFormat: true,
      initialDateTime: DateTime(2000, 1, 1, initial.hour, initial.minute),
      onDateTimeChanged: (date) => select(TimeOfDay.fromDateTime(date)),
    ),
  );
}

class AppChoiceWheel<T> extends StatefulWidget {
  const AppChoiceWheel({
    super.key,
    required this.initial,
    required this.choices,
    required this.onSelected,
  });

  final T initial;
  final Map<T, String> choices;
  final ValueChanged<T> onSelected;

  @override
  State<AppChoiceWheel<T>> createState() => _AppChoiceWheelState<T>();
}

class _AppChoiceWheelState<T> extends State<AppChoiceWheel<T>> {
  late final _values = widget.choices.keys.toList(growable: false);
  late final _controller = FixedExtentScrollController(
    initialItem: _values.indexOf(widget.initial),
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CupertinoPicker(
    scrollController: _controller,
    itemExtent: 40,
    onSelectedItemChanged: (index) => widget.onSelected(_values[index]),
    children: [
      for (final value in _values)
        Center(
          child: Text(
            widget.choices[value]!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: CupertinoTheme.of(context).textTheme.dateTimePickerTextStyle,
          ),
        ),
    ],
  );
}

Future<T?> showAppWheelPicker<T>(
  BuildContext context, {
  required T initial,
  required String title,
  required Widget Function(BuildContext, ValueChanged<T>) builder,
  required Key doneKey,
  bool useRootNavigator = true,
}) {
  var draft = initial;
  final colors = Theme.of(context).colorScheme;
  final brightness = Theme.of(context).brightness;
  return showCupertinoModalPopup<T>(
    useRootNavigator: useRootNavigator,
    context: context,
    builder: (sheetContext) => ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      child: Container(
        height: (MediaQuery.sizeOf(sheetContext).height * .48).clamp(
          250.0,
          360.0,
        ),
        color: colors.surface,
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              SizedBox(
                width: double.infinity,
                height: 52,
                child: MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.3,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      // The title is centred on the whole bar, like the system
                      // picker, so unequal button labels cannot shift it.
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 80),
                        child: Text(
                          tr(context, title),
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            textStyle: const TextStyle(inherit: false),
                            decoration: TextDecoration.none,
                            fontSize: 17,
                            letterSpacing: -.2,
                            fontWeight: FontWeight.w600,
                            color: colors.onSurface,
                          ),
                        ),
                      ),
                      Positioned.fill(
                        child: Row(
                          children: [
                            Expanded(
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: CupertinoButton(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                  minimumSize: Size.zero,
                                  onPressed: () => Navigator.pop(sheetContext),
                                  child: Text(
                                    tr(context, 'Отмена'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.inter(
                                      textStyle: const TextStyle(
                                        inherit: false,
                                      ),
                                      decoration: TextDecoration.none,
                                      fontSize: 17,
                                      letterSpacing: -.2,
                                      color: AppColors.accent,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Expanded(
                              child: Align(
                                alignment: Alignment.centerRight,
                                child: CupertinoButton(
                                  key: doneKey,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                  minimumSize: Size.zero,
                                  onPressed: () =>
                                      Navigator.pop(sheetContext, draft),
                                  child: Text(
                                    tr(context, 'Готово'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.inter(
                                      textStyle: const TextStyle(
                                        inherit: false,
                                      ),
                                      decoration: TextDecoration.none,
                                      fontSize: 17,
                                      letterSpacing: -.2,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.accent,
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
              Divider(
                height: 1,
                thickness: 1,
                color: colors.outlineVariant.withValues(alpha: .4),
              ),
              Expanded(
                child: CupertinoTheme(
                  data: CupertinoThemeData(
                    brightness: brightness,
                    primaryColor: AppColors.accent,
                    textTheme: CupertinoTextThemeData(
                      dateTimePickerTextStyle: GoogleFonts.inter(
                        fontSize: 22,
                        color: colors.onSurface,
                      ),
                    ),
                  ),
                  child: Builder(
                    builder: (context) =>
                        builder(context, (value) => draft = value),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
