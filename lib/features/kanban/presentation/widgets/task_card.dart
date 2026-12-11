import 'package:flutter_bloc/flutter_bloc.dart';
import '../cubit/kanban_cubit.dart';
import 'package:flutter/foundation.dart';
import 'package:jospar/core/localization/app_translations.dart';
import '../../../../core/widgets/task_completion_indicator.dart';
import '../../../projects/domain/entities/project_task_cover.dart';
import '../../../projects/domain/entities/project_task_model.dart';
import '../../../projects/domain/entities/task_assignee_model.dart';
import '../../../projects/domain/entities/task_epic_model.dart';
import '../../../../core/widgets/app_snack_bar.dart';
import 'board_style.dart';
import '../cubit/kanban_state.dart';
import '../../../../core/theme/task_label_color.dart';
import '../../../../core/theme/app_icon_sizes.dart';
import '../../../../core/theme/app_ui_tokens.dart';
import '../../../../core/widgets/app_action_menu.dart';
import 'package:flutter/services.dart';
import 'task_share_sheet.dart';
import '../../data/models/card_view_settings.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/user_avatar.dart';
import '../../../tasks/domain/utils/my_tasks_utils.dart';
import '../../../planner/presentation/screens/planner_screen.dart';

Color _parseTagColor(String? value) => taskLabelColor(value ?? '');

enum TaskCardAction {
  cover('Изменить обложку', LucideIcons.image),
  edit('Редактировать', LucideIcons.pencil),
  epics('Эпики', LucideIcons.layers3),
  labels('Метки', LucideIcons.tag),
  resources('Ресурсы', LucideIcons.chartNoAxesCombined),
  files('Файлы', LucideIcons.paperclip),
  duplicate('Дублировать', LucideIcons.copy),
  move('Переместить', LucideIcons.arrowRight),
  pin('Закрепить в колонке', LucideIcons.pin),
  subscription('Подписаться на задачу', LucideIcons.bell),
  unsubscribe('Отписаться от задачи', LucideIcons.bellOff),
  dates('Сроки', LucideIcons.calendarDays),
  schedule('В ежедневник', LucideIcons.calendarPlus),
  share('Поделиться', LucideIcons.share2),
  copyLink('Копировать ссылку', LucideIcons.link),
  translate('Перевести задачу', LucideIcons.languages),
  archive('Архивировать', LucideIcons.archive),
  delete('Удалить задачу', LucideIcons.trash2);

  const TaskCardAction(this.label, this.icon);
  final String label;
  final IconData icon;
}

List<List<AppMenuAction<TaskCardAction>>> taskCardActionGroups(
  ProjectTaskModel task, {
  required bool? subscribed,
  required bool hasBoardActions,
  required bool canMove,
  bool details = false,
}) => [
  for (final group in [
    [
      TaskCardAction.edit,
      TaskCardAction.move,
      TaskCardAction.dates,
      TaskCardAction.labels,
      TaskCardAction.epics,
      if (details) ...[TaskCardAction.resources, TaskCardAction.files],
    ],
    [
      TaskCardAction.pin,
      if (subscribed == true) TaskCardAction.unsubscribe,
      if (subscribed == false) TaskCardAction.subscription,
      TaskCardAction.schedule,
    ],
    [
      TaskCardAction.cover,
      TaskCardAction.duplicate,
      TaskCardAction.translate,
      TaskCardAction.share,
      TaskCardAction.copyLink,
    ],
    [TaskCardAction.archive, TaskCardAction.delete],
  ])
    [
      for (final action in group)
        if ((!task.archived || action != TaskCardAction.pin) &&
            (hasBoardActions ||
                {
                  TaskCardAction.edit,
                  TaskCardAction.schedule,
                  TaskCardAction.share,
                  TaskCardAction.copyLink,
                }.contains(action)))
          AppMenuAction(
            value: action,
            label: action == TaskCardAction.pin && task.isPinnedInKanban
                ? 'Открепить'
                : action.label,
            icon: action.icon,
            enabled: switch (action) {
              TaskCardAction.move => !task.archived && canMove,
              _ => true,
            },
            destructive: action == TaskCardAction.delete,
            muted: action == TaskCardAction.archive,
            opensSubmenu: {
              TaskCardAction.epics,
              TaskCardAction.labels,
              TaskCardAction.move,
              TaskCardAction.dates,
              TaskCardAction.translate,
            }.contains(action),
          ),
    ],
];

Future<void> copyTaskLink(BuildContext context, ProjectTaskModel task) async {
  final link = Uri.https('jospar.me', '/tasks', {
    'project': task.projectId,
    'taskId': task.id,
  }).toString();
  try {
    await Clipboard.setData(ClipboardData(text: link));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        appSnackBar(
          context: context,
          tone: AppSnackBarTone.success,
          content: Text(tr(context, 'Ссылка скопирована')),
        ),
      );
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        appSnackBar(
          context: context,
          tone: AppSnackBarTone.error,
          content: Text(tr(context, 'Не удалось скопировать ссылку.')),
        ),
      );
    }
  }
}

class TaskCard extends StatelessWidget {
  const TaskCard({
    super.key,
    required this.task,
    this.onToggleCompleted,
    this.onMove,
    this.onAction,
    this.readSubscription,
    this.cardView = const CardViewSettings(),
    this.isUpdating = false,
    this.currentUserId,
    this.boardStyle = false,
    this.translatedTitle,
    this.onRestoreOriginal,
  });

  final String? translatedTitle;
  final VoidCallback? onRestoreOriginal;
  final bool boardStyle;
  final String? currentUserId;
  final ProjectTaskModel task;
  final VoidCallback? onToggleCompleted;
  final VoidCallback? onMove;
  final ValueChanged<TaskCardAction>? onAction;
  final Future<bool?> Function()? readSubscription;
  final bool isUpdating;
  final CardViewSettings cardView;

  void _openDetails(BuildContext context) {
    final board = context.read<KanbanCubit?>();
    context.push(
      '/tasks/${task.id}',
      extra: board == null ? task : (task, board),
    );
  }

  Future<void> _showActions(BuildContext context) async {
    final subscribed = await readSubscription
        ?.call()
        .then<bool?>((value) => value)
        .timeout(const Duration(seconds: 2), onTimeout: () => null);
    if (!context.mounted) return;
    final ios = defaultTargetPlatform == TargetPlatform.iOS;
    final action = await showAppActionMenu<TaskCardAction>(
      context,
      grouped: ios,
      useRootNavigator: ios,
      title: task.title.isEmpty ? 'Без названия' : task.title,
      eyebrow: task.displayId.isEmpty ? 'Действия с задачей' : task.displayId,
      groups: taskCardActionGroups(
        task,
        subscribed: subscribed,
        hasBoardActions: onAction != null,
        canMove: onMove != null,
      ),
    );
    if (!context.mounted || action == null || isUpdating) return;
    switch (action) {
      case TaskCardAction.edit:
        _openDetails(context);
      case TaskCardAction.move:
        if (!task.archived) onMove?.call();
      case TaskCardAction.schedule:
        showScheduleProjectTask(context, task);
      case TaskCardAction.copyLink:
        await copyTaskLink(context, task);
      case TaskCardAction.share:
        await showTaskShareSheet(context, task);
      default:
        onAction?.call(action);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final visibleEpics = cardView.shows(CardField.epics)
        ? task.epics.where((epic) => epic.name.trim().isNotEmpty).toList()
        : <TaskEpicModel>[];
    final visibleLabels = task
        .labelsForUser(currentUserId)
        .where(
          (label) =>
              label.text.trim().isNotEmpty &&
              cardView.shows(
                label.isPersonal ? CardField.personalLabels : CardField.labels,
              ),
        )
        .toList();
    final estimateMinutes = num.tryParse(
      task.detail?.unknownDetailFields['estimateMinutes']?.toString() ?? '',
    );
    final timingMinutes = estimateMinutes?.isFinite == true
        ? estimateMinutes!.round()
        : 0;
    final showTiming =
        cardView.shows(CardField.timing) &&
        task.isTimingEnabled &&
        timingMinutes > 0;
    final date = task.end ?? task.start;
    final hasMetadata =
        (cardView.shows(CardField.dates) && date != null) ||
        (cardView.shows(CardField.checklists) && task.checklistTotal > 0) ||
        (cardView.shows(CardField.files) && task.fileCount > 0) ||
        (cardView.shows(CardField.comments) && task.commentCount > 0) ||
        showTiming ||
        (cardView.shows(CardField.resources) && task.resourceCount > 0) ||
        (cardView.shows(CardField.assignees) && task.assignees.isNotEmpty);
    final overdue = isTaskOverdue(task, DateTime.now());
    return InkWell(
      onTap: () => _openDetails(context),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: EdgeInsets.all(boardStyle ? 12 : AppSpacing.md),
        decoration: BoxDecoration(
          color: Theme.of(context).brightness == Brightness.dark
              ? colors.surfaceContainerHigh
              : Colors.white,
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: boardStyle
              ? null
              : Border.all(color: colors.outlineVariant.withValues(alpha: .55)),
          boxShadow: boardStyle
              ? [
                  BoxShadow(
                    color: colors.shadow.withValues(alpha: 0.06),
                    offset: const Offset(0, 1),
                    blurRadius: AppSpacing.xxs,
                  ),
                ]
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            if (cardView.shows(CardField.cover) && task.cover != null)
              TaskCover(cover: task.cover!),
            if (boardStyle && cardView.shows(CardField.id))
              Text(
                task.displayId.isEmpty ? task.id : task.displayId,
                style: AppTypography.caption(
                  context,
                )?.copyWith(color: colors.onSurfaceVariant),
              ),
            if (!boardStyle)
              Row(
                children: <Widget>[
                  Expanded(
                    child: !cardView.shows(CardField.id)
                        ? const SizedBox.shrink()
                        : Text(
                            task.displayId.isEmpty ? task.id : task.displayId,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.2,
                              color: colors.onSurfaceVariant.withValues(
                                alpha: 0.78,
                              ),
                            ),
                          ),
                  ),
                  IconButton(
                    key: ValueKey('task-actions-${task.id}'),
                    tooltip: tr(context, 'Действия задачи'),
                    onPressed: isUpdating ? null : () => _showActions(context),
                    icon: const Icon(
                      LucideIcons.ellipsis,
                      size: AppIconSizes.standard,
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            if (!boardStyle) const SizedBox(height: AppSpacing.sm),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                _TaskCompletionControl(
                  task: task,
                  isUpdating: isUpdating,
                  onPressed: onToggleCompleted,
                  compact: true,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    (translatedTitle ?? task.title).isEmpty
                        ? tr(context, 'Без названия')
                        : translatedTitle ?? task.title,
                    maxLines: boardStyle ? 2 : 3,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: boardStyle ? BoardStyle.cardTitleSize : 14,
                      height: 1.35,
                      fontWeight: FontWeight.w600,
                      color: colors.onSurface,
                    ),
                  ),
                ),
                if (boardStyle && task.isPinnedInKanban)
                  Tooltip(
                    message: tr(context, 'Закреплено в колонке'),
                    child: Icon(
                      LucideIcons.pin,
                      size: 14,
                      color: colors.primary,
                    ),
                  ),
                if (boardStyle)
                  IconButton(
                    key: ValueKey('task-actions-${task.id}'),
                    tooltip: tr(context, 'Действия задачи'),
                    onPressed: isUpdating ? null : () => _showActions(context),
                    icon: const Icon(
                      LucideIcons.ellipsis,
                      size: AppIconSizes.standard,
                    ),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: AppSpacing.touchTarget,
                      height: AppSpacing.touchTarget,
                    ),
                  ),
              ],
            ),
            if (visibleEpics.isNotEmpty ||
                visibleLabels.isNotEmpty) ...<Widget>[
              const SizedBox(height: 9),
              Wrap(
                spacing: 5,
                runSpacing: 5,
                children: [
                  for (final epic in visibleEpics)
                    _TaskTag(
                      text: epic.name,
                      color: _parseTagColor(epic.color),
                      kind: 'Эпик',
                      icon: TaskCardAction.epics.icon,
                    ),
                  for (final label in visibleLabels)
                    InkWell(
                      onTap: onAction == null || isUpdating
                          ? null
                          : () => onAction!(TaskCardAction.labels),
                      borderRadius: BorderRadius.circular(8),
                      child: _TaskTag(
                        text: label.text,
                        color: taskLabelColor(label.color),
                        kind: label.isPersonal ? 'Личная метка' : 'Метка',
                        icon: label.isPersonal ? LucideIcons.lockKeyhole : null,
                      ),
                    ),
                ],
              ),
            ],
            if (hasMetadata) ...[
              SizedBox(height: boardStyle ? 8 : 11),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 10,
                      runSpacing: 7,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (cardView.shows(CardField.dates) && date != null)
                          InkWell(
                            onTap: onAction == null || isUpdating
                                ? null
                                : () => onAction!(TaskCardAction.dates),
                            borderRadius: BorderRadius.circular(8),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  LucideIcons.calendarDays,
                                  size: AppIconSizes.standard,
                                  color: overdue
                                      ? AppColors.of(context).error
                                      : AppColors.of(context).muted,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  formatRussianTaskDate(date),
                                  style: GoogleFonts.inter(
                                    fontSize: 11.5,
                                    fontWeight: overdue
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: overdue
                                        ? AppColors.of(context).error
                                        : AppColors.of(context).muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (showTiming)
                          _TaskCardCount(
                            icon: LucideIcons.clock,
                            count: tr(context, '{p0} мин', {
                              'p0': timingMinutes,
                            }),
                            label: 'Тайминг задачи',
                          ),
                        if (cardView.shows(CardField.resources) &&
                            task.resourceCount > 0)
                          _TaskCardCount(
                            icon: LucideIcons.chartNoAxesCombined,
                            count: '${task.resourceCount}',
                            label: 'Ресурсы: ${task.resourceCount}',
                          ),
                        if (cardView.shows(CardField.checklists) &&
                            task.checklistTotal > 0)
                          _TaskCardCount(
                            icon: LucideIcons.listChecks,
                            count:
                                '${task.checklistCompleted}/${task.checklistTotal}',
                            label:
                                'Чек-лист: ${task.checklistCompleted} из ${task.checklistTotal}',
                          ),
                        if (cardView.shows(CardField.files) &&
                            task.fileCount > 0)
                          _TaskCardCount(
                            icon: LucideIcons.paperclip,
                            count: '${task.fileCount}',
                            label: 'Вложения: ${task.fileCount}',
                          ),
                        if (cardView.shows(CardField.comments) &&
                            task.commentCount > 0)
                          _TaskCardCount(
                            icon: LucideIcons.messageCircle,
                            count: '${task.commentCount}',
                            label: 'Обсуждения: ${task.commentCount}',
                          ),
                      ],
                    ),
                  ),
                  if (cardView.shows(CardField.assignees) &&
                      task.assignees.isNotEmpty) ...[
                    const SizedBox(width: 10),
                    _TaskAvatars(assignees: task.assignees),
                  ],
                ],
              ),
            ],
            if (translatedTitle != null)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: IconButton(
                  tooltip: tr(context, 'Показать оригинал'),
                  onPressed: onRestoreOriginal,
                  icon: Icon(
                    LucideIcons.languages,
                    size: 18,
                    color: AppColors.of(context).accent,
                  ),
                ),
              ),
            if (cardView.shows(CardField.checklists) &&
                (task.progress ?? 0) > 0 &&
                (task.progress ?? 0) < 100) ...<Widget>[
              const SizedBox(height: 9),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: (task.progress ?? 0) / 100,
                  minHeight: 4,
                  backgroundColor: AppColors.of(context).skeletonTrack,
                  valueColor: const AlwaysStoppedAnimation<Color>(
                    AppColors.accent,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TaskCompletionControl extends StatelessWidget {
  const _TaskCompletionControl({
    required this.task,
    required this.isUpdating,
    required this.onPressed,
    required this.compact,
  });
  final ProjectTaskModel task;
  final bool isUpdating;
  final VoidCallback? onPressed;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      checked: task.isDone,
      label: task.isDone
          ? tr(context, 'Вернуть задачу в работу')
          : tr(context, 'Завершить задачу'),
      child: IconButton(
        key: ValueKey('task-completion-${task.id}'),
        tooltip: task.isDone
            ? tr(context, 'Вернуть в работу')
            : tr(context, 'Завершить задачу'),
        onPressed: isUpdating ? null : onPressed,
        padding: EdgeInsets.zero,
        alignment: Alignment.centerLeft,
        style: IconButton.styleFrom(
          overlayColor: Colors.transparent,
          splashFactory: NoSplash.splashFactory,
          minimumSize: Size(
            compact ? 18 : AppSpacing.touchTarget,
            AppSpacing.touchTarget,
          ),
          maximumSize: Size(
            compact ? 18 : AppSpacing.touchTarget,
            AppSpacing.touchTarget,
          ),
          padding: EdgeInsets.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        constraints: BoxConstraints(
          minWidth: compact ? 18 : AppSpacing.touchTarget,
          minHeight: AppSpacing.touchTarget,
        ),
        visualDensity: VisualDensity.compact,
        icon: TaskCompletionIndicator(completed: task.isDone, busy: isUpdating),
      ),
    );
  }
}

class _TaskCardCount extends StatelessWidget {
  const _TaskCardCount({
    required this.icon,
    required this.count,
    required this.label,
  });
  final IconData icon;
  final String count;
  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    excludeSemantics: true,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          icon,
          size: AppIconSizes.standard,
          color: AppColors.of(context).muted,
        ),
        const SizedBox(width: 4),
        Text(
          count,
          style: TextStyle(fontSize: 11.5, color: AppColors.of(context).muted),
        ),
      ],
    ),
  );
}

class _TaskTag extends StatelessWidget {
  const _TaskTag({
    required this.text,
    required this.color,
    required this.kind,
    this.icon,
  });
  final String text;
  final Color color;
  final String kind;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    const fontSize = 10.0;
    const radius = BorderRadius.all(Radius.circular(6));
    final dark = Theme.of(context).brightness == Brightness.dark;
    final foreground = Color.lerp(
      color,
      dark ? Colors.white : AppColors.of(context).ink,
      dark ? 0.35 : 0.22,
    )!;
    return Tooltip(
      message: '$kind: $text',
      triggerMode: TooltipTriggerMode.tap,
      child: Semantics(
        label: '$kind: $text',
        excludeSemantics: true,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 180),
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          decoration: BoxDecoration(
            color: color.withValues(alpha: dark ? 0.18 : 0.1),
            borderRadius: radius,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: fontSize, color: foreground),
                const SizedBox(width: 4),
              ],
              Flexible(
                child: Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: fontSize,
                    fontWeight: FontWeight.w600,
                    color: foreground,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TaskAvatars extends StatelessWidget {
  const _TaskAvatars({required this.assignees});

  final List<TaskAssigneeModel> assignees;

  @override
  Widget build(BuildContext context) {
    final visible = assignees.take(3).toList(growable: false);
    return SizedBox(
      width: 28 + (visible.length - 1) * 19,
      height: 28,
      child: Stack(
        children: <Widget>[
          for (var index = 0; index < visible.length; index++)
            Positioned(
              left: index * 19,
              child: Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.of(context).canvas,
                  shape: BoxShape.circle,

                  // Keep a visible separator between overlapping avatars.
                ),
                child: UserAvatar(
                  size: 25,
                  useForui: true,
                  userId: visible[index].userId,
                  name: visible[index].name,
                  avatarUrl: visible[index].avatarUrl,
                  backgroundColor: AppColors.accent.withValues(alpha: 0.12),
                  foregroundColor: AppColors.accent,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class TaskCover extends StatelessWidget {
  const TaskCover({super.key, required this.cover});
  final ProjectTaskCover cover;

  @override
  Widget build(BuildContext context) {
    final color = cover.color;
    final url = cover.displayUrl;
    if (cover.type == 'color' && color != null) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Container(
          height: 48,
          decoration: BoxDecoration(
            color: _parseTagColor(color),
            borderRadius: BorderRadius.circular(8),
          ),
        ),
      );
    }
    if (url == null) return const SizedBox.shrink();
    final Widget image;
    if (url.startsWith('data:image/')) {
      try {
        image = Image.memory(
          UriData.parse(url).contentAsBytes(),
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        );
      } on FormatException {
        return const SizedBox.shrink();
      }
    } else {
      image = CachedNetworkImage(
        imageUrl: url,
        fit: BoxFit.cover,
        errorWidget: (_, _, _) => const SizedBox.shrink(),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: AspectRatio(aspectRatio: 16 / 9, child: image),
      ),
    );
  }
}
