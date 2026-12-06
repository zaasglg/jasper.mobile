import 'package:jospar/core/localization/app_translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../widgets/app_preference_segments.dart';
import '../widgets/app_snack_bar.dart';
import 'theme_cubit.dart';

class ThemeSelector extends StatelessWidget {
  const ThemeSelector({super.key, required this.cubit, this.onSelected});

  final ThemeCubit cubit;
  final VoidCallback? onSelected;

  @override
  Widget build(BuildContext context) {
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
          AppPreferenceSegments<ThemeMode>(
            value: selected,
            onChanged: (value) async {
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
            options: {
              ThemeMode.system: tr(context, 'Системная'),
              ThemeMode.light: tr(context, 'Светлая'),
              ThemeMode.dark: tr(context, 'Тёмная'),
            },
          ),
        ],
      ),
    );
  }
}
