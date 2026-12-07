import '../../../../core/widgets/app_settings_group.dart';
import '../../../../core/widgets/app_dialog.dart';
import 'package:jospar/core/localization/app_translations.dart';
import '../../data/models/task_label_dto.dart';
import '../../domain/utils/task_label_utils.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/app_ui_tokens.dart';
import '../../../../core/theme/task_label_color.dart';
import '../../../../core/widgets/app_back_button.dart';
import '../../../../core/widgets/app_color_picker.dart';
import '../../../../core/widgets/app_form_surface.dart';
import '../../domain/entities/task_label_model.dart';
import '../cubit/task_details_cubit.dart';
import '../cubit/task_details_state.dart';

typedef _LabelCatalog = ({
  List<TaskLabelModel> shared,
  List<TaskLabelModel> personal,
});

/// Selection and creation share one bottom-sheet route and one modal barrier.
class TaskLabelsEditor extends StatefulWidget {
  const TaskLabelsEditor({super.key, this.allowCatalogDeletion = false});
  final bool allowCatalogDeletion;
  @override
  State<TaskLabelsEditor> createState() => _TaskLabelsEditorState();
}

class _TaskLabelsEditorState extends State<TaskLabelsEditor> {
  late Future<_LabelCatalog> _future;
  final _name = TextEditingController();
  String _color = '#6D5FE0';
  String? _error;
  bool? _personalForm;
  TaskLabelModel? _editing;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _future = context.read<TaskDetailsCubit>().getLabelCatalog();
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  List<TaskLabelModel> _catalog(_LabelCatalog remote, bool personal) {
    final cubit = context.read<TaskDetailsCubit>();
    final raw = cubit.state.detail.raw;
    final stored = personal ? raw['personalLabelCatalog'] : raw['labelCatalog'];
    final values = personal && stored is Map
        ? stored[cubit.state.currentUser?.id]
        : stored;
    return uniqueTaskLabels([
      ...cubit.labelsForScope(personal),
      if (values is List)
        ...values.whereType<Map>().map(
          (e) => TaskLabelDto.fromJson(Map<String, dynamic>.from(e)).toEntity(),
        ),
      ...(personal ? remote.personal : remote.shared),
    ]);
  }

  Future<void> _deleteLabel(TaskLabelModel label, bool personal) async {
    final confirmed = await showAppConfirmation(
      context,
      tr(context, 'Удалить метку?'),
      tr(context, 'Метка будет удалена из каталога и задач проекта.'),
      confirmLabel: tr(context, 'Удалить'),
      destructive: true,
    );
    if (confirmed != true || !mounted) return;
    final cubit = context.read<TaskDetailsCubit>();
    if (await cubit.deleteCatalogLabel(label.text, personal: personal) &&
        mounted) {
      setState(() => _future = cubit.getLabelCatalog());
    }
  }

  void _openForm(bool personal, [TaskLabelModel? label]) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _personalForm = personal;
      _editing = label;
      _name.text = label?.text ?? '';
      _color = label?.color ?? '#6D5FE0';
      _error = null;
    });
  }

  void _back() {
    if (_saving) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _personalForm = null;
      _editing = null;
      _error = null;
    });
  }

  Future<void> _save(_LabelCatalog remote) async {
    final cubit = context.read<TaskDetailsCubit>();
    if (_saving || cubit.state.isSaving) return;
    final personal = _personalForm!;
    final text = _name.text.trim();
    if (text.isEmpty) {
      setState(() => _error = 'Введите название');
      return;
    }
    final catalog = _catalog(remote, personal);
    final oldKey = _editing == null ? null : taskLabelKey(_editing!.text);
    final key = taskLabelKey(text);
    if (catalog.any(
      (e) => taskLabelKey(e.text) == key && taskLabelKey(e.text) != oldKey,
    )) {
      setState(
        () => _error =
            'Метка с таким названием уже существует. Выберите её в списке.',
      );
      return;
    }
    final label =
        (_editing ??
                TaskLabelModel(
                  id: '${personal ? 'plabel' : 'label'}_${DateTime.now().microsecondsSinceEpoch}',
                  text: text,
                ))
            .copyWith(text: text, color: _color);
    final selected = cubit.labelsForScope(personal);
    setState(() {
      _saving = true;
      _error = null;
    });
    final saved = await cubit.saveScopedLabels(
      [...selected.where((e) => taskLabelKey(e.text) != oldKey), label],
      personal: personal,
      catalog: [...catalog.where((e) => taskLabelKey(e.text) != oldKey), label],
    );
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (saved) {
        _personalForm = null;
        _editing = null;
        _future = Future.value((
          shared: personal
              ? remote.shared
              : [
                  ...catalog.where((e) => taskLabelKey(e.text) != oldKey),
                  label,
                ],
          personal: personal
              ? [...catalog.where((e) => taskLabelKey(e.text) != oldKey), label]
              : remote.personal,
        ));
      } else {
        _error =
            cubit.state.actionErrorMessage ??
            'Не удалось сохранить метку. Повторите попытку.';
      }
    });
    if (saved) FocusManager.instance.primaryFocus?.unfocus();
  }

  @override
  Widget build(BuildContext context) =>
      BlocBuilder<TaskDetailsCubit, TaskDetailsState>(
        builder: (context, state) => PopScope(
          canPop: _personalForm == null && !_saving && !state.isSaving,
          onPopInvokedWithResult: (didPop, result) {
            if (!didPop && _personalForm != null) _back();
          },
          child: FutureBuilder<_LabelCatalog>(
            future: _future,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Padding(
                  padding: EdgeInsets.all(AppSpacing.lg),
                  child: Center(
                    heightFactor: 1,
                    child: CircularProgressIndicator(),
                  ),
                );
              }
              if (snapshot.hasError) {
                return Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(tr(context, 'Не удалось загрузить метки.')),
                      TextButton(
                        onPressed: () => setState(() {
                          _future = context
                              .read<TaskDetailsCubit>()
                              .getLabelCatalog();
                        }),
                        child: Text(tr(context, 'Повторить')),
                      ),
                    ],
                  ),
                );
              }
              final remote = snapshot.data!;
              final busy = state.isSaving || _saving;
              if (_personalForm != null) {
                return SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    0,
                    AppSpacing.md,
                    AppSpacing.md,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          AppBackButton(
                            tooltip: tr(context, 'Назад к меткам'),
                            enabled: !busy,
                            onPressed: _back,
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _editing == null
                                      ? tr(context, 'Новая метка')
                                      : tr(context, 'Изменить метку'),
                                  style: AppTypography.title(context),
                                ),
                                Text(
                                  _personalForm!
                                      ? tr(context, 'Личная метка')
                                      : tr(context, 'Метка проекта'),
                                  style: AppTypography.caption(context),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.md),
                      AppFormField(
                        label: tr(context, 'Название'),
                        child: TextField(
                          key: const Key('label_name'),
                          controller: _name,
                          enabled: !busy,
                          textCapitalization: TextCapitalization.sentences,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => _save(remote),
                          decoration: InputDecoration(
                            prefixIcon: Center(
                              widthFactor: 1,
                              heightFactor: 1,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: taskLabelColor(_color),
                                  shape: BoxShape.circle,
                                ),
                                child: const SizedBox.square(dimension: 16),
                              ),
                            ),
                            errorText: trn(context, _error),
                            errorMaxLines: 4,
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      AppFormField(
                        label: tr(context, 'Цвет'),
                        child: AppColorPicker(
                          value: _color,
                          enabled: !busy,
                          onChanged: (value) => setState(() => _color = value),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 48),
                          shape: const StadiumBorder(),
                        ),
                        onPressed: busy ? null : () => _save(remote),
                        child: Text(
                          busy
                              ? tr(context, 'Сохранение…')
                              : tr(context, 'Сохранить'),
                        ),
                      ),
                      TextButton(
                        onPressed: busy ? null : _back,
                        child: Text(tr(context, 'Отмена')),
                      ),
                    ],
                  ),
                );
              }
              final cubit = context.read<TaskDetailsCubit>();
              return ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  0,
                  AppSpacing.md,
                  AppSpacing.sm,
                ),
                children: [
                  for (final personal in [false, true])
                    _buildCatalogSection(
                      context,
                      cubit,
                      state,
                      remote,
                      personal,
                      busy,
                    ),
                ],
              );
            },
          ),
        ),
      );

  Widget _buildCatalogSection(
    BuildContext context,
    TaskDetailsCubit cubit,
    TaskDetailsState state,
    _LabelCatalog remote,
    bool personal,
    bool busy,
  ) {
    final colors = Theme.of(context).colorScheme;
    final labels = _catalog(remote, personal);
    final selected = cubit.labelsForScope(personal);
    final selectedKeys = selected
        .map((label) => taskLabelKey(label.text))
        .toSet();
    final available = !personal || state.currentUser?.id.isNotEmpty == true;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Text(
              tr(context, personal ? 'Личные метки' : 'Метки проекта'),
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: colors.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          AppSettingsGroup(
            radius: 24,
            children: [
              if (!available || labels.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  child: Text(
                    tr(
                      context,
                      available
                          ? 'Нет меток'
                          : 'Не удалось определить текущего пользователя. Откройте задачу повторно.',
                    ),
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              if (available)
                for (final label in labels)
                  Row(
                    children: [
                      Expanded(
                        child: CheckboxListTile(
                          checkboxShape: const CircleBorder(),
                          dense: true,
                          tileColor: Colors.transparent,
                          contentPadding: const EdgeInsetsDirectional.only(
                            start: 16,
                            end: 4,
                          ),
                          controlAffinity: ListTileControlAffinity.trailing,
                          title: Row(
                            children: [
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  color: taskLabelColor(label.color),
                                  shape: BoxShape.circle,
                                ),
                                child: const SizedBox.square(dimension: 12),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Tooltip(
                                  message: label.text,
                                  child: Text(
                                    label.text,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          value: selectedKeys.contains(
                            taskLabelKey(label.text),
                          ),
                          onChanged: busy
                              ? null
                              : (value) async {
                                  await cubit.saveScopedLabels(
                                    [
                                      ...selected.where(
                                        (entry) =>
                                            taskLabelKey(entry.text) !=
                                            taskLabelKey(label.text),
                                      ),
                                      if (value == true) label,
                                    ],
                                    personal: personal,
                                    catalog: labels,
                                  );
                                },
                        ),
                      ),
                      PopupMenuButton<bool>(
                        tooltip: tr(context, 'Действия с меткой'),
                        color: colors.surface,
                        surfaceTintColor: Colors.transparent,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                        position: PopupMenuPosition.under,
                        enabled: !busy,
                        icon: Icon(
                          LucideIcons.ellipsis,
                          size: 19,
                          color: colors.onSurfaceVariant,
                        ),
                        onSelected: (remove) {
                          if (remove) {
                            _deleteLabel(label, personal);
                          } else {
                            _openForm(personal, label);
                          }
                        },
                        itemBuilder: (context) => [
                          PopupMenuItem(
                            value: false,
                            child: Row(
                              children: [
                                const Icon(LucideIcons.pencil, size: 17),
                                const SizedBox(width: 12),
                                Flexible(
                                  child: Text(tr(context, 'Изменить метку')),
                                ),
                              ],
                            ),
                          ),
                          if (widget.allowCatalogDeletion)
                            PopupMenuItem(
                              value: true,
                              child: Row(
                                children: [
                                  Icon(
                                    LucideIcons.trash2,
                                    size: 17,
                                    color: colors.error,
                                  ),
                                  const SizedBox(width: 12),
                                  Flexible(
                                    child: Text(
                                      tr(context, 'Удалить метку'),
                                      style: TextStyle(color: colors.error),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(width: 4),
                    ],
                  ),
              if (available)
                ListTile(
                  key: ValueKey(
                    personal ? 'create_personal_label' : 'create_project_label',
                  ),
                  dense: true,
                  tileColor: Colors.transparent,
                  leading: const Icon(LucideIcons.plus, size: 18),
                  title: Text(tr(context, 'Добавить метку')),
                  textColor: colors.primary,
                  iconColor: colors.primary,
                  onTap: busy ? null : () => _openForm(personal),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
