import 'package:flutter/cupertino.dart' show CupertinoSearchTextField;
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:liquid_glass_ios_widgets/liquid_glass_ios_widgets.dart';
import 'package:jospar/core/localization/app_translations.dart';
import '../../../projects/domain/entities/task_assignee_model.dart';
import '../../../../core/theme/app_icon_sizes.dart';
import '../../../../core/theme/app_ui_tokens.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../core/widgets/user_avatar.dart';
import '../../domain/repositories/task_details_repository.dart';
import '../cubit/task_details_cubit.dart';

class TaskAssigneesEditor extends StatefulWidget {
  const TaskAssigneesEditor({super.key, required this.cubit});
  final TaskDetailsCubit cubit;
  @override
  State<TaskAssigneesEditor> createState() => _TaskAssigneesEditorState();
}

class _TaskAssigneesEditorState extends State<TaskAssigneesEditor> {
  final _search = TextEditingController();
  late final Set<String> _selected;
  List<TaskAssigneeModel> _users = [];
  bool _loading = true, _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _users = widget.cubit.state.task?.assignees ?? [];
    _selected = _users.map((user) => user.userId).toSet();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final candidates = await widget.cubit.getAssigneeCandidates();
      if (!mounted) return;
      setState(() {
        _users = {
          for (final user in [..._users, ...candidates]) user.userId: user,
        }.values.toList();
        _loading = false;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = error is TaskDetailsException
              ? error.message
              : 'Не удалось загрузить исполнителей.';
        });
      }
    }
  }

  Future<void> _save() async {
    if (_saving || _loading) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final saved = await widget.cubit.updateAssignees(
      _users.where((user) => _selected.contains(user.userId)).toList(),
    );
    if (!mounted) return;
    if (saved) {
      Navigator.pop(context);
    } else {
      setState(() {
        _saving = false;
        _error =
            widget.cubit.state.actionErrorMessage ??
            'Не удалось сохранить исполнителей.';
      });
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = colors.brightness == Brightness.dark;
    final listSurface = dark
        ? const Color(0xFF262626)
        : const Color(0xFFF5F5F5);
    final selectedSurface = dark
        ? const Color(0xFF333333)
        : const Color(0xFFECECEC);
    final glass =
        defaultTargetPlatform == TargetPlatform.iOS &&
        !MediaQuery.highContrastOf(context);

    Widget surface(Widget child, LiquidGlassShape shape) =>
        glass ? LiquidGlassContainer(shape: shape, child: child) : child;

    final query = _search.text.trim().toLowerCase();
    final visible = _users
        .where((user) => user.name.toLowerCase().contains(query))
        .toList();
    return PopScope(
      canPop: !_saving,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            AppSpacing.md,
            12,
            AppSpacing.md,
            MediaQuery.viewInsetsOf(context).bottom + AppSpacing.md,
          ),
          child: LayoutBuilder(
            builder: (context, constraints) => ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: (MediaQuery.sizeOf(context).height * 0.58).clamp(
                  0.0,
                  constraints.maxHeight,
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Text(
                          tr(context, 'Исполнители'),
                          style: AppTypography.title(context),
                        ),
                      ),
                      const SizedBox(width: 12),
                      surface(
                        IconButton(
                          tooltip: tr(context, 'Закрыть выбор исполнителей'),
                          style: IconButton.styleFrom(
                            backgroundColor: glass
                                ? Colors.transparent
                                : colors.surfaceContainerHighest,
                            foregroundColor: colors.onSurfaceVariant,
                          ),
                          onPressed: _saving
                              ? null
                              : () => Navigator.pop(context),
                          icon: const Icon(
                            LucideIcons.x,
                            size: AppIconSizes.standard,
                          ),
                        ),
                        const LiquidGlassShape.circle(),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  surface(
                    ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 46),
                      child: CupertinoSearchTextField(
                        controller: _search,
                        enabled: !_saving,
                        placeholder: tr(context, 'Поиск по имени'),
                        style: AppTypography.body(
                          context,
                        )?.copyWith(color: colors.onSurface),
                        placeholderStyle: AppTypography.body(
                          context,
                        )?.copyWith(color: colors.onSurfaceVariant),
                        itemColor: colors.onSurfaceVariant,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 12,
                        ),
                        borderRadius: BorderRadius.circular(23),
                        backgroundColor: glass
                            ? Colors.transparent
                            : colors.surfaceContainerHighest,
                        onChanged: (_) => setState(() {}),
                        onSuffixTap: () => setState(_search.clear),
                      ),
                    ),
                    const LiquidGlassShape.rect(cornerRadius: 23),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          tr(context, "Выбрано: {p0}", {
                            'p0': _selected.length,
                          }),
                          style: AppTypography.caption(context)?.copyWith(
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: _saving || _loading || _selected.isEmpty
                            ? null
                            : () => setState(_selected.clear),
                        child: Text(tr(context, 'Снять всех')),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (_error != null)
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            tr(context, _error!),
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: _saving ? null : _load,
                          child: Text(tr(context, 'Повторить')),
                        ),
                      ],
                    ),
                  Flexible(
                    child: _loading
                        ? const Center(
                            heightFactor: 2,
                            child: CircularProgressIndicator(),
                          )
                        : visible.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            child: Text(
                              tr(context, 'Участники не найдены'),
                              textAlign: TextAlign.center,
                            ),
                          )
                        : Material(
                            color: listSurface,
                            borderRadius: BorderRadius.circular(18),
                            clipBehavior: Clip.antiAlias,
                            child: ListView.separated(
                              shrinkWrap: true,
                              padding: EdgeInsets.zero,
                              keyboardDismissBehavior:
                                  ScrollViewKeyboardDismissBehavior.onDrag,
                              separatorBuilder: (_, _) => Divider(
                                height: 1,
                                indent: 56,
                                endIndent: 12,
                                color: dark ? Colors.white12 : Colors.black12,
                              ),
                              itemCount: visible.length,
                              itemBuilder: (context, index) {
                                final user = visible[index];
                                final selected = _selected.contains(
                                  user.userId,
                                );
                                return ListTile(
                                  key: ValueKey('assignee-${user.userId}'),
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: AppSpacing.sm,
                                  ),
                                  selected: selected,
                                  enabled: !_saving,
                                  selectedColor: colors.onSurface,
                                  textColor: colors.onSurface,
                                  selectedTileColor: selectedSurface,
                                  trailing: SizedBox(
                                    width: 24,
                                    child: selected
                                        ? Icon(
                                            LucideIcons.check,
                                            size: 20,
                                            color: colors.primary,
                                          )
                                        : null,
                                  ),
                                  title: Text(
                                    user.name.isEmpty
                                        ? tr(context, 'Пользователь')
                                        : user.name,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTypography.body(context)
                                        ?.copyWith(
                                          fontWeight: selected
                                              ? FontWeight.w600
                                              : FontWeight.w500,
                                        ),
                                  ),
                                  leading: UserAvatar(
                                    name: user.name,
                                    avatarUrl: user.avatarUrl,
                                    size: 32,
                                  ),
                                  onTap: _saving
                                      ? null
                                      : () => setState(() {
                                          if (!selected) {
                                            _selected.add(user.userId);
                                          } else {
                                            _selected.remove(user.userId);
                                          }
                                        }),
                                );
                              },
                            ),
                          ),
                  ),
                  const SizedBox(height: AppSpacing.smMd),
                  FilledButton(
                    key: const Key('save-assignees'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(
                        AppSpacing.touchTarget,
                      ),
                      shape: const StadiumBorder(),
                    ),
                    onPressed: _saving || _loading || _error != null
                        ? null
                        : _save,
                    child: Text(
                      _saving
                          ? tr(context, 'Сохранение…')
                          : tr(context, 'Сохранить'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
