import 'dart:convert';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/di/service_locator.dart';
import '../../../../core/localization/app_translations.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../chat/presentation/widgets/reaction_emoji.dart';

class TaskReactionPicker extends StatefulWidget {
  const TaskReactionPicker({super.key});

  static const _historyKey = 'task_reaction_history';

  static SharedPreferences? get _preferences =>
      sl.isRegistered<SharedPreferences>() ? sl<SharedPreferences>() : null;

  static Future<void> remember(String emoji) async {
    final preferences = _preferences;
    if (preferences == null) return;
    final previous = preferences.getStringList(_historyKey) ?? [];
    await preferences.setStringList(
      _historyKey,
      [emoji, ...previous.where((value) => value != emoji)].take(24).toList(),
    );
  }

  @override
  State<TaskReactionPicker> createState() => _TaskReactionPickerState();
}

class _TaskReactionPickerState extends State<TaskReactionPicker> {
  static const _categories = [
    ('Недавние', LucideIcons.clock),
    ('Смайлики', LucideIcons.smile),
    ('Люди и жесты', LucideIcons.hand),
    ('Животные и природа', LucideIcons.pawPrint),
    ('Еда и напитки', LucideIcons.coffee),
    ('Путешествия', LucideIcons.car),
    ('Занятия', LucideIcons.trophy),
    ('Предметы', LucideIcons.lightbulb),
    ('Символы', LucideIcons.hash),
    ('Флаги', LucideIcons.flag),
  ];

  late final _recent =
      TaskReactionPicker._preferences?.getStringList(
        TaskReactionPicker._historyKey,
      ) ??
      [];
  static final _catalog = rootBundle
      .load('assets/emoji/reaction_catalog.json')
      .then(
        (value) =>
            (jsonDecode(
                      utf8.decode(
                        value.buffer.asUint8List(
                          value.offsetInBytes,
                          value.lengthInBytes,
                        ),
                      ),
                    )
                    as List)
                .map((group) {
                  return (group as List)
                      .map((entry) => (entry as List).cast<String>())
                      .toList();
                })
                .toList(),
      );

  final _search = TextEditingController();
  late int _category = _recent.isEmpty ? 1 : 0;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final colors = AppColors.of(context);
    final query = _search.text.trim().toLowerCase().replaceAll('\uFE0F', '');
    final words = query.split(RegExp(r'\s+'));
    final dark = Theme.of(context).brightness == Brightness.dark;
    final glass = !media.highContrast;
    final radius = BorderRadius.circular(32);
    const searchBorder = OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(28)),
      borderSide: BorderSide.none,
    );
    final panel = SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: 8),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: media.size.height * .55),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  shape: const StadiumBorder(),
                  color: colors.ink.withValues(alpha: .25),
                ),
                child: const SizedBox(width: 34, height: 4),
              ),
            ),

            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: TextField(
                key: const Key('task-reaction-search'),
                controller: _search,
                onChanged: (_) => setState(() {}),
                contextMenuBuilder: (_, editable) =>
                    AdaptiveTextSelectionToolbar.editableText(
                      editableTextState: editable,
                    ),
                decoration: InputDecoration(
                  hintText: tr(context, 'Поиск'),
                  prefixIcon: const Icon(LucideIcons.search, size: 20),
                  suffixIcon: query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: MaterialLocalizations.of(
                            context,
                          ).deleteButtonTooltip,
                          onPressed: () => setState(_search.clear),
                          icon: const Icon(LucideIcons.x, size: 18),
                        ),
                  filled: true,
                  fillColor: glass
                      ? colors.ink.withValues(alpha: dark ? .12 : .06)
                      : colors.subtleSurface,
                  border: searchBorder,
                  enabledBorder: searchBorder,
                  focusedBorder: searchBorder,
                ),
              ),
            ),
            if (query.isEmpty)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                  child: Text(
                    tr(context, _categories[_category].$1),
                    style: Theme.of(
                      context,
                    ).textTheme.labelMedium?.copyWith(color: colors.muted),
                  ),
                ),
              ),
            Expanded(
              child: FutureBuilder(
                future: _catalog,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return Center(
                      child: Text(tr(context, 'Не удалось загрузить эмодзи')),
                    );
                  }
                  final groups = snapshot.data;
                  if (groups == null) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final entries = switch ((query.isEmpty, _category)) {
                    (true, 0) => [
                      for (final emoji in _recent) [emoji],
                    ],
                    (true, final category) => groups[category - 1],
                    _ => [
                      for (final entry in groups.expand((group) => group))
                        if (words.every(
                          entry
                              .join(' ')
                              .replaceAll('\uFE0F', '')
                              .toLowerCase()
                              .contains,
                        ))
                          entry,
                    ],
                  };
                  if (entries.isEmpty) {
                    return Center(
                      child: Text(tr(context, 'Эмодзи не найдены')),
                    );
                  }
                  return LayoutBuilder(
                    builder: (context, constraints) => GridView.builder(
                      key: ValueKey((_category, query)),
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: ((constraints.maxWidth - 24) / 44)
                            .floor()
                            .clamp(1, 10),
                        mainAxisExtent: 46,
                      ),
                      itemCount: entries.length,
                      itemBuilder: (context, index) {
                        final emoji = entries[index].first;
                        return IconButton(
                          tooltip: emoji,
                          onPressed: () {
                            final unqualified = emoji.replaceAll('\uFE0F', '');
                            Navigator.pop(
                              context,
                              ReactionEmoji.assets.containsKey(unqualified)
                                  ? unqualified
                                  : emoji,
                            );
                          },
                          icon: ReactionEmoji(emoji, size: 30),
                        );
                      },
                    ),
                  );
                },
              ),
            ),
            if (query.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    shape: const StadiumBorder(),
                    color: glass
                        ? colors.ink.withValues(alpha: dark ? .12 : .06)
                        : colors.subtleSurface,
                  ),
                  child: SizedBox(
                    height: 48,
                    child: ListView.builder(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      scrollDirection: Axis.horizontal,
                      itemCount: _categories.length,
                      itemExtent: 44,
                      itemBuilder: (context, index) {
                        final (label, icon) = _categories[index];
                        return IconButton(
                          tooltip: tr(context, label),
                          isSelected: _category == index,
                          style: IconButton.styleFrom(
                            foregroundColor: colors.muted,
                            padding: EdgeInsets.zero,
                          ),
                          icon: Icon(icon, size: 19),
                          selectedIcon: DecoratedBox(
                            decoration: BoxDecoration(
                              color: colors.accent.withValues(alpha: .16),
                              shape: BoxShape.circle,
                            ),
                            child: SizedBox.square(
                              dimension: 34,
                              child: Icon(icon, size: 19, color: colors.accent),
                            ),
                          ),
                          onPressed: () => setState(() => _category = index),
                        );
                      },
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    final surface = DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(
          color: glass
              ? Colors.white.withValues(alpha: dark ? .15 : .64)
              : colors.ink.withValues(alpha: .35),
        ),
      ),
      child: ColoredBox(
        color: colors.canvas.withValues(alpha: glass ? .81 : 1),
        child: panel,
      ),
    );
    return AnimatedPadding(
      duration: media.disableAnimations
          ? Duration.zero
          : const Duration(milliseconds: 160),
      padding: EdgeInsets.fromLTRB(8, 0, 8, media.viewInsets.bottom + 8),
      child: ClipRRect(
        borderRadius: radius,
        child: glass
            ? BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                child: surface,
              )
            : surface,
      ),
    );
  }
}
