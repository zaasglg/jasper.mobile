import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../theme/app_theme.dart';
import '../widgets/app_preference_segments.dart';
import 'app_translations.dart';
import 'locale_cubit.dart';

class LanguageSelector extends StatelessWidget {
  const LanguageSelector({super.key, required this.cubit});
  final LocaleCubit cubit;
  @override
  Widget build(BuildContext context) =>
      BlocBuilder<LocaleCubit, AppLocaleState>(
        bloc: cubit,
        builder: (context, state) {
          final colors = AppColors.of(context);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr(context, 'Язык интерфейса'),
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 12),
              AppPreferenceSegments<String>(
                value: state.code,
                enabled: !state.saving,
                onChanged: (value) {
                  if (value != state.code) cubit.select(value);
                },
                options: const {'ru': 'Русский', 'kk': 'Қазақша'},
              ),
              if (state.error != null) ...[
                const SizedBox(height: 8),
                Text(
                  tr(context, state.error!),
                  style: TextStyle(color: colors.error, fontSize: 12),
                ),
              ],
            ],
          );
        },
      );
}
