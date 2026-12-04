import 'package:jospar/core/localization/app_translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../widgets/app_snack_bar.dart';
import 'theme_cubit.dart';
import 'app_theme.dart';

class ThemeSelector extends StatelessWidget {
  const ThemeSelector({super.key, required this.cubit, this.onSelected});

  final ThemeCubit cubit;
  final VoidCallback? onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return BlocBuilder<ThemeCubit, ThemeMode>(
      bloc: cubit,
      builder: (context, selected) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr(context, 'Тема приложения'),
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 12),
          CupertinoSlidingSegmentedControl<ThemeMode>(
            groupValue: selected,
            backgroundColor: colors.quietSurface,
            thumbColor: Theme.of(context).brightness == Brightness.dark
                ? const Color(0xFF484950)
                : Colors.white,
            padding: const EdgeInsets.all(4),
            onValueChanged: (value) async {
              if (value == null) return;
              try {
                await cubit.select(value);
              } catch (error, stackTrace) {
                FlutterError.reportError(
                  FlutterErrorDetails(
                    exception: error,
                    stack: stackTrace,
                    library: 'theme preferences',
                    context: ErrorDescription(
                      'while persisting the appearance choice',
                    ),
                  ),
                );
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    appSnackBar(
                      context: context,
                      tone: AppSnackBarTone.error,
                      content: Text(
                        tr(
                          context,
                          'Тема применена, но не сохранена. Попробуйте ещё раз.',
                        ),
                      ),
                    ),
                  );
                }
                return;
              }
              if (context.mounted) onSelected?.call();
            },
            children: {
              for (final mode in ThemeMode.values)
                mode: Padding(
                  key: ValueKey('theme-${mode.name}'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 10,
                  ),
                  child: Text(
                    switch (mode) {
                      ThemeMode.system => tr(context, 'Системная'),
                      ThemeMode.light => tr(context, 'Светлая'),
                      ThemeMode.dark => tr(context, 'Тёмная'),
                    },
                    maxLines: 1,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: colors.ink,
                      fontWeight: selected == mode
                          ? FontWeight.w600
                          : FontWeight.w400,
                    ),
                  ),
                ),
            },
          ),
        ],
      ),
    );
  }
}
