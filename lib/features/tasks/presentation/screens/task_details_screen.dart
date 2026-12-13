import '../../../collaboration/domain/collaboration_repository.dart';
import '../../../collaboration/domain/entities/space_kind.dart';
import '../../../kanban/domain/repositories/kanban_repository.dart';
import '../../../kanban/presentation/cubit/kanban_cubit.dart';
import '../../../kanban/presentation/screens/task_move_screen.dart';
import '../../../kanban/presentation/widgets/task_card.dart';
import '../../../kanban/presentation/widgets/task_card_actions.dart';
import '../../../kanban/presentation/widgets/task_move_sheet.dart';
import '../../../kanban/presentation/widgets/task_share_sheet.dart';
import '../../../planner/presentation/screens/planner_screen.dart';
import '../../../projects/domain/entities/project_model.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:liquid_glass_ios_widgets/liquid_glass_ios_widgets.dart';
import '../../../chat/presentation/widgets/voice_message.dart';
import '../../../chat/presentation/widgets/voice_composer.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../chat/presentation/widgets/video_note_capture.dart';
import '../../../chat/presentation/widgets/video_note_button.dart';
import '../../data/services/task_file_picker.dart';
import '../../../profile/presentation/cubit/profile_cubit.dart';
import '../../../profile/presentation/cubit/profile_state.dart';
import '../widgets/task_reaction_picker.dart';
import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart';
import '../../../chat/presentation/widgets/reaction_emoji.dart';
import '../../../../core/widgets/app_dialog.dart';
import 'package:jospar/core/localization/app_translations.dart';
import '../../../../core/widgets/task_completion_indicator.dart';
import '../../../projects/domain/entities/project_task_model.dart';
import '../../../projects/domain/entities/task_assignee_model.dart';
import '../../domain/entities/task_label_model.dart';
import '../../../../core/widgets/app_snack_bar.dart';
import '../widgets/task_detail_style.dart';
import '../../../dashboard/presentation/widgets/dashboard_app_bar.dart';
import '../../../../core/theme/task_label_color.dart';
import '../widgets/task_comment_attachment.dart';
import '../widgets/task_relationships.dart';
import '../widgets/task_dates_sheet.dart';
import '../widgets/task_resource_pairs.dart';
import '../widgets/task_location_section.dart';
import '../widgets/task_rich_description.dart';
import '../../data/models/task_location_model.dart';
import '../../domain/utils/task_column_label.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/storage/workspace_selection_storage.dart';
import '../../../storage/domain/entities/storage_scope.dart';
import '../../../storage/domain/entities/storage_item.dart';
import '../../../storage/domain/entities/storage_enums.dart';
import '../../../storage/data/storage_collector.dart';
import '../widgets/task_files_section.dart';
import '../widgets/task_attachment_picker.dart';
import '../widgets/task_extras_sheet.dart';
import '../../../../core/widgets/app_action_menu.dart';
import '../../../../core/theme/app_icon_sizes.dart';
import '../widgets/task_details_skeleton.dart';
import '../../../../core/utils/html_text.dart';
import 'package:flutter/material.dart';
import '../../../../core/theme/app_ui_tokens.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/user_avatar.dart';
import '../../data/models/task_detail_model.dart';
import '../../domain/utils/my_tasks_utils.dart';
import '../../domain/repositories/task_details_repository.dart';
import '../cubit/task_details_cubit.dart';
import '../cubit/task_details_state.dart';
import '../widgets/task_assignees_editor.dart';
import '../widgets/task_timing_panel.dart';
import '../widgets/task_checklists_editor.dart';

Color _taskPageBackground(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? AppColors.of(context).chatCanvas
    : const Color(0xFFF2F2F7);

Color _taskToolbarBackground(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? AppColors.of(context).subtleSurface
    : Colors.white;

class TaskDetailsScreen extends StatefulWidget {
  const TaskDetailsScreen({
    super.key,
    required this.taskId,
    this.task,
    this.board,
    this.focusDiscussion = false,
  });

  final String taskId;
  final ProjectTaskModel? task;
  final KanbanCubit? board;
  final bool focusDiscussion;

  @override
  State<TaskDetailsScreen> createState() => _TaskDetailsScreenState();
}

class _TaskDetailsScreenState extends State<TaskDetailsScreen> {
  final _titleEditor = GlobalKey<_TaskTitleEditorState>();
  KanbanCubit? _menuBoard;
  bool _openingActions = false;

  Future<void> _showTaskActions(ProjectTaskModel task) async {
    if (_openingActions) return;
    setState(() => _openingActions = true);
    try {
      bool? subscribed;
      if (sl.isRegistered<KanbanRepository>()) {
        final repository = sl<KanbanRepository>();
        if (repository is KanbanCardMetadataRepository) {
          try {
            subscribed = await (repository as KanbanCardMetadataRepository)
                .readTaskSubscription(task.id)
                .timeout(const Duration(seconds: 2));
          } catch (_) {
            // The other actions remain available when subscription lookup fails.
          }
        }
      }
      if (!mounted) return;
      final action = await showAppActionMenu<TaskCardAction>(
        context,
        grouped: true,
        useRootNavigator: true,
        title: task.title.isEmpty ? 'Без названия' : task.title,
        eyebrow: task.displayId.isEmpty ? 'Действия с задачей' : task.displayId,
        groups: taskCardActionGroups(
          task,
          subscribed: subscribed,
          hasBoardActions: true,
          canMove: true,
          details: true,
        ),
      );
      if (!mounted || action == null) return;
      await _runTaskAction(task, action);
    } catch (_) {
      if (mounted) {
        _showTaskActionError(
          'Не удалось выполнить действие. Попробуйте ещё раз.',
        );
      }
    } finally {
      if (mounted) setState(() => _openingActions = false);
    }
  }

  Future<void> _runTaskAction(
    ProjectTaskModel task,
    TaskCardAction action,
  ) async {
    switch (action) {
      case TaskCardAction.edit:
        final editor = _titleEditor.currentState;
        if (editor != null) {
          await Scrollable.ensureVisible(editor.context);
          if (mounted && editor.mounted) editor.startEditing();
        }
        return;
      case TaskCardAction.labels:
      case TaskCardAction.epics:
      case TaskCardAction.resources:
      case TaskCardAction.files:
        await showTaskExtras(context, switch (action) {
          TaskCardAction.labels => TaskExtraTab.labels,
          TaskCardAction.epics => TaskExtraTab.epics,
          TaskCardAction.resources => TaskExtraTab.resources,
          _ => TaskExtraTab.files,
        });
        return;
      case TaskCardAction.schedule:
        await showScheduleProjectTask(context, task);
        return;
      case TaskCardAction.share:
        await showTaskShareSheet(context, task);
        return;
      case TaskCardAction.copyLink:
        await copyTaskLink(context, task);
        return;
      default:
        break;
    }

    if (!mounted) return;
    final details = context.read<TaskDetailsCubit>();
    final parentBoard = widget.board;
    final board =
        parentBoard != null &&
            !parentBoard.isClosed &&
            parentBoard.state.projectId == task.projectId
        ? parentBoard
        : (_menuBoard ??= sl<KanbanCubit>());
    if (board.state.projectId != task.projectId ||
        !board.state.tasks.any((item) => item.id == task.id)) {
      await board.load(task.projectId, refresh: true);
    }
    if (!mounted || board.isClosed) return;
    final boardTask = board.state.tasks
        .where((item) => item.id == task.id)
        .firstOrNull;
    final current = boardTask == null
        ? null
        : action == TaskCardAction.cover || action == TaskCardAction.dates
        ? task
        : boardTask;
    if (current == null) {
      _showTaskActionError(
        board.state.errorMessage ?? 'Задача недоступна или перемещена',
      );
      return;
    }

    final actionRevision = board.state.actionRevision;
    if (action == TaskCardAction.move || action == TaskCardAction.translate) {
      final space = await sl<CollaborationRepository>().getSpace(
        SpaceKind.project,
        task.projectId,
      );
      if (!mounted) return;
      final workspaceId = space.workspaceId;
      if (workspaceId == null || workspaceId.isEmpty) {
        _showTaskActionError('Не удалось определить рабочее пространство.');
        return;
      }
      if (action == TaskCardAction.move) {
        final result = await context.push<TaskMoveDestination>(
          '/tasks/move',
          extra: TaskMoveArguments(
            project: ProjectModel(
              id: space.id,
              name: space.name,
              workspaceId: workspaceId,
              code: '',
              start: null,
              end: null,
            ),
            task: current,
            cubit: board,
          ),
        );
        if (!mounted) return;
        if (result == TaskMoveDestination.planner) {
          await showScheduleProjectTask(context, task);
        }
      } else {
        await handleTaskCardAction(
          context,
          current,
          action,
          workspaceId,
          board: board,
          onTranslation: (translation) => showAppDialog<void>(
            context: context,
            builder: (context) => AppDialog(
              title: Text(translation.title),
              content: SelectableText(htmlToPlainText(translation.description)),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(tr(context, 'Закрыть')),
                ),
              ],
            ),
          ),
        );
      }
    } else {
      await handleTaskCardAction(context, current, action, '', board: board);
    }
    if (!mounted || board.isClosed || details.isClosed) return;
    if (board.state.actionRevision != actionRevision) {
      if (board != parentBoard && board.state.actionErrorMessage != null) {
        _showTaskActionError(board.state.actionErrorMessage!);
      }
    } else if ((action == TaskCardAction.archive ||
            action == TaskCardAction.delete) &&
        !board.state.tasks.any((item) => item.id == task.id)) {
      context.pop();
    } else if (action == TaskCardAction.cover ||
        action == TaskCardAction.dates ||
        action == TaskCardAction.move ||
        action == TaskCardAction.pin) {
      await details.refresh();
    }
  }

  void _showTaskActionError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      appSnackBar(
        context: context,
        tone: AppSnackBarTone.error,
        content: Text(tr(context, message)),
      ),
    );
  }

  final _commentController = _DiscussionController();
  final _discussionFocus = FocusNode();
  final _discussionInput = GlobalKey();
  final _discussionSection = GlobalKey();
  final _videoHoldAction = ValueNotifier(VideoNoteHoldAction.holding);
  bool _showHeldVideo = false;
  bool _discussionFullscreen = false;

  void _closeFullscreenDiscussion() {
    setState(() => _discussionFullscreen = false);
  }

  void _startVideoHold() {
    if (_showHeldVideo) return;
    _discussionFocus.unfocus();
    _videoHoldAction.value = VideoNoteHoldAction.holding;
    setState(() => _showHeldVideo = true);
  }

  void _finishVideoHold(VideoNoteHoldAction action) {
    if (_showHeldVideo &&
        _videoHoldAction.value == VideoNoteHoldAction.holding) {
      _videoHoldAction.value = action;
    }
  }

  final _sectionOverrides = <String, bool>{};

  String _sectionKey(String section) {
    final account = _sectionAccount;
    return 'task-section:${Uri.encodeComponent(account ?? '')}:${Uri.encodeComponent(widget.taskId)}:$section';
  }

  String? get _sectionAccount {
    final profile = context.read<ProfileCubit?>()?.state;
    return context.read<TaskDetailsCubit>().state.currentUser?.id ??
        (profile is ProfileLoaded ? profile.profile.id : null);
  }

  SharedPreferences? get _preferences =>
      sl.isRegistered<SharedPreferences>() ? sl<SharedPreferences>() : null;

  bool _isExpanded(String section) {
    final key = _sectionKey(section);
    return _sectionOverrides[key] ??
        (_sectionAccount == null ? null : _preferences?.getBool(key)) ??
        false;
  }

  void _setExpanded(String section, bool expanded) {
    final key = _sectionKey(section);
    setState(() => _sectionOverrides[key] = expanded);
    final preferences = _preferences;
    if (preferences != null && _sectionAccount != null) {
      unawaited(preferences.setBool(key, expanded));
    }
  }

  Widget _section(
    String id,
    String title,
    IconData icon,
    Widget child, {
    int count = 0,
    double? progress,
    VoidCallback? onAdd,
  }) => _ExpandableSection(
    title: title,
    icon: icon,
    count: count,
    progress: progress,
    onAdd: onAdd,
    expanded: _isExpanded(id),
    onExpansionChanged: (expanded) => _setExpanded(id, expanded),
    child: child,
  );
  bool _discussionFocused = false;

  void _focusReply() {
    if (!widget.focusDiscussion || _discussionFocused) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final input = _discussionInput.currentContext;
      if (!mounted || input == null || _discussionFocused) return;
      _discussionFocused = true;
      _discussionFocus.requestFocus();
      final discussion = _discussionSection.currentContext;
      if (discussion != null) {
        Scrollable.ensureVisible(discussion, alignment: .5);
      }
    });
  }

  bool _filesGrid = false;
  bool _pickingFiles = false;
  bool _addingChecklist = false;
  bool _pickingCommentFiles = false;
  final List<TaskFileModel> _commentFiles = [];

  Future<void> _previewFile(TaskFileModel file) async {
    final task = context.read<TaskDetailsCubit>().state.task;
    if (task == null) return;
    final workspaceId = sl.isRegistered<WorkspaceSelectionStorage>()
        ? await sl<WorkspaceSelectionStorage>().read()
        : null;
    if (!mounted) return;
    await context.push(
      '/storage-file',
      extra: (
        StorageScope(
          source: StorageSource.project,
          id: task.projectId,
          workspaceId: workspaceId ?? '',
          title: task.title,
        ),
        StorageItem(
          id: StorageCollector.fileId(task.id, file.id),
          name: file.name,
          kind: StorageCollector.classify(file.name, file.type),
          date: file.uploadedAt ?? DateTime.fromMillisecondsSinceEpoch(0),
          dataUrl: file.dataUrl,
          mimeType: file.type,
          sizeLabel: StorageCollector.formatSize(file.size),
          taskId: task.id,
        ),
      ),
    );
  }

  Future<void> _pickCommentFiles() async {
    final cubit = context.read<TaskDetailsCubit>();
    if (_pickingCommentFiles || cubit.state.isSaving) return;
    setState(() => _pickingCommentFiles = true);
    try {
      final files = await pickTaskAttachments(
        context,
        compactMenu: true,
        author: cubit.state.currentUser?.name,
        authorId: cubit.state.currentUser?.id,
      );
      if (!mounted) return;
      if (_commentFiles.length + files.length > 10) {
        throw const TaskDetailsException(
          'К комментарию можно приложить до 10 файлов.',
        );
      }
      setState(() => _commentFiles.addAll(files));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          appSnackBar(
            context: context,
            tone: AppSnackBarTone.error,
            content: Text(
              e is TaskDetailsException
                  ? e.message
                  : tr(context, 'Не удалось добавить файлы.'),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _pickingCommentFiles = false);
    }
  }

  Future<void> _pickFiles() async {
    final cubit = context.read<TaskDetailsCubit>();
    if (_pickingFiles || cubit.state.isSaving) return;
    setState(() => _pickingFiles = true);
    try {
      final files = await pickTaskAttachments(
        context,
        compactMenu: true,
        author: cubit.state.currentUser?.name,
        authorId: cubit.state.currentUser?.id,
      );
      if (!mounted || cubit.isClosed || files.isEmpty) return;
      final saved = await cubit.addFiles(files);
      if (mounted && saved) {
        ScaffoldMessenger.of(context).showSnackBar(
          appSnackBar(
            context: context,
            tone: AppSnackBarTone.success,
            content: Text(tr(context, 'Файлы загружены')),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          appSnackBar(
            context: context,
            tone: AppSnackBarTone.error,
            content: Text(
              error is TaskDetailsException
                  ? error.message
                  : tr(
                      context,
                      'Не удалось прочитать выбранные файлы. Повторите попытку.',
                    ),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _pickingFiles = false);
    }
  }

  @override
  void dispose() {
    final board = _menuBoard;
    if (board != null) unawaited(board.close());
    _commentController.dispose();
    _discussionFocus.dispose();
    _videoHoldAction.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<TaskDetailsCubit, TaskDetailsState>(
      listenWhen: (previous, current) =>
          previous.actionRevision != current.actionRevision,
      listener: (context, state) {
        final message = state.actionErrorMessage;
        if (message == null || _showHeldVideo) return;
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            appSnackBar(
              context: context,
              tone: AppSnackBarTone.error,
              content: Text(message),
              behavior: SnackBarBehavior.floating,
            ),
          );
      },
      builder: (context, state) {
        if (state.status == TaskDetailsStatus.success) _focusReply();
        final task = state.task ?? widget.task;
        final header = DashboardAppBar(
          backgroundColor: Colors.transparent,
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(kToolbarHeight),
            child: AppBar(
              primary: false,
              backgroundColor: _taskPageBackground(
                context,
              ).withValues(alpha: MediaQuery.highContrastOf(context) ? 1 : .95),
              surfaceTintColor: Colors.transparent,
              automaticallyImplyLeading: false,
              centerTitle: true,
              leadingWidth: 64,
              titleSpacing: 6,
              leading: ModalRoute.of(context)?.canPop != true
                  ? null
                  : Center(
                      child: _TaskNavigationGlass(
                        child: SizedBox.square(
                          dimension: 44,
                          child: IconButton(
                            tooltip: tr(context, 'Назад'),
                            onPressed: () => Navigator.of(context).maybePop(),
                            icon: const Icon(LucideIcons.chevronLeft, size: 22),
                          ),
                        ),
                      ),
                    ),
              title: _TaskNavigationGlass(
                capsule: true,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 15,
                    vertical: 7,
                  ),
                  child: Text(
                    task?.displayId.trim().isNotEmpty == true
                        ? task!.displayId
                        : tr(context, 'Задача'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              actions: <Widget>[
                SizedBox(
                  width: 64,
                  child: Center(
                    child: _TaskNavigationGlass(
                      child: SizedBox.square(
                        dimension: 44,
                        child: IconButton(
                          tooltip: tr(context, 'Действия задачи'),
                          onPressed:
                              task != null &&
                                  !state.isSaving &&
                                  state.status == TaskDetailsStatus.success &&
                                  !_openingActions
                              ? () => _showTaskActions(task)
                              : null,
                          icon: const Icon(LucideIcons.ellipsis),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
        final details = Scaffold(
          backgroundColor: _taskPageBackground(context),
          body: _body(context, state, task, header),
        );
        return PopScope(
          canPop: !_discussionFullscreen,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && _discussionFullscreen) {
              _closeFullscreenDiscussion();
            }
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              ExcludeSemantics(excluding: _showHeldVideo, child: details),
              if (_showHeldVideo)
                VideoNoteCapture(
                  maxFileBytes: TaskFilePicker.maxFileBytes,
                  holdAction: _videoHoldAction,
                  onClose: () => setState(() => _showHeldVideo = false),
                  onSend: _sendCommentVideo,
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _body(
    BuildContext context,
    TaskDetailsState state,
    ProjectTaskModel? task,
    DashboardAppBar header,
  ) {
    final topInset = MediaQuery.paddingOf(context).top;
    final barHeight = header.preferredSize.height + topInset;
    final glassHeader = _TaskGlassHeader(
      height: barHeight,
      glassHeight: topInset + kToolbarHeight,
      child: header,
    );

    Widget withStaticHeader(Widget content) => Column(
      children: [
        SizedBox(
          height: barHeight,
          child: ColoredBox(
            color: _taskToolbarBackground(context),
            child: header,
          ),
        ),
        Expanded(child: content),
      ],
    );

    if (state.status == TaskDetailsStatus.initial ||
        state.status == TaskDetailsStatus.loading) {
      return withStaticHeader(const TaskDetailsSkeleton());
    }
    if (task == null) {
      return withStaticHeader(
        _DetailsError(
          message: state.errorMessage ?? 'Задача не найдена.',
          onRetry: () => context.read<TaskDetailsCubit>().load(widget.taskId),
        ),
      );
    }
    if (_discussionFullscreen) {
      return _withDiscussionComposer(
        state,
        Column(
          children: [
            SafeArea(
              bottom: false,
              child: SizedBox(
                height: kToolbarHeight,
                child: AppBar(
                  primary: false,
                  automaticallyImplyLeading: false,
                  backgroundColor: _taskToolbarBackground(context),
                  title: Text(tr(context, 'Обсуждение')),
                  leading: IconButton(
                    tooltip: tr(context, 'Вернуться к задаче'),
                    onPressed: _closeFullscreenDiscussion,
                    icon: const Icon(LucideIcons.minimize2),
                  ),
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                child: _discussion(state),
              ),
            ),
          ],
        ),
      );
    }

    const physics = AlwaysScrollableScrollPhysics(
      parent: BouncingScrollPhysics(),
    );
    final padding = EdgeInsets.fromLTRB(
      AppSpacing.md,
      AppSpacing.sm,
      AppSpacing.md,
      AppSpacing.xl + MediaQuery.paddingOf(context).bottom,
    );
    final taskFiles = state.detail.filesWithCommentAttachments;
    final sections = <Widget>[
      if (state.status == TaskDetailsStatus.failure)
        _InlineError(message: state.errorMessage ?? 'Ошибка загрузки'),
      _TaskHeader(
        titleEditor: _titleEditor,
        task: task,
        isSaving: state.isSaving,
        labels: state.visibleLabels,
        columnName: taskColumnLabel(task.status, columns: state.columns),
        onToggleCompleted: context.read<TaskDetailsCubit>().toggleCompleted,
      ),
      const SizedBox(height: 12),
      _Description(
        value: state.detail.description,
        onTap: () => _editDescription(state.detail.description),
      ),
      const SizedBox(height: 10),
      _MetadataStrip(
        task: task,
        onDeadlineTap: () => _selectDeadline(task.end),
        onAssigneesTap: state.isSaving
            ? null
            : () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                showDragHandle: true,
                builder: (_) => TaskAssigneesEditor(
                  cubit: context.read<TaskDetailsCubit>(),
                ),
              ),
      ),
      const SizedBox(height: 10),
      if (task.isTimingEnabled)
        _section(
          'timing',
          'Тайминг задачи',
          LucideIcons.clock,
          TaskTimingPanel(
            cubit: context.read<TaskDetailsCubit>(),
            onEdit: state.isSaving
                ? () {}
                : () => _editTiming(state.detail.estimateMinutes ?? 0),
          ),
        ),
      _section(
        'location',
        'Местоположение',
        LucideIcons.mapPin,
        TaskLocationSection(
          location: TaskLocationModel.parse(state.detail.raw['location']),
          cubit: context.read<TaskDetailsCubit>(),
          enabled: !state.isSaving,
        ),
      ),
      _section(
        'relationships',
        'Зависимости',
        LucideIcons.link,
        TaskRelationships(
          task: task,
          cubit: context.read<TaskDetailsCubit>(),
          enabled: !state.isSaving,
        ),
      ),
      _section(
        'resources',
        'Ресурс',
        LucideIcons.chartNoAxesCombined,
        TaskResourcePairs(resources: state.resources),
        count: (state.resources.length / 2).ceil(),
        onAdd: state.isSaving
            ? null
            : () => context.read<TaskDetailsCubit>().createResourcePair(),
      ),
      _section(
        'checklists',
        'Чек-листы',
        LucideIcons.listChecks,
        TaskChecklistsEditor(
          checklists: state.detail.checklists,
          enabled: !state.isSaving,
          showCreation: _addingChecklist,
          onCloseCreation: () => setState(() => _addingChecklist = false),
        ),
        count: state.detail.checklistTotal,
        progress: state.detail.checklistProgress,
        onAdd: state.isSaving
            ? null
            : () => setState(() => _addingChecklist = true),
      ),
      _filesAndHistory(state, taskFiles),
      const SizedBox(height: 10),
      _ExpandableSection(
        icon: LucideIcons.messageSquare,
        title: 'Обсуждение',
        count: state.detail.comments.length,
        expanded: true,
        headerAction: IconButton(
          tooltip: tr(context, 'Открыть на весь экран'),
          onPressed: () => setState(() => _discussionFullscreen = true),
          icon: const Icon(LucideIcons.maximize2, size: 18),
        ),
        child: _discussion(state),
      ),
    ];
    final content = Stack(
      children: <Widget>[
        RefreshIndicator.adaptive(
          onRefresh: context.read<TaskDetailsCubit>().refresh,
          child: CustomScrollView(
            key: const PageStorageKey('task-details-scroll'),
            physics: physics,
            slivers: [
              SliverPersistentHeader(pinned: true, delegate: glassHeader),
              SliverPadding(
                padding: padding,
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: sections,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (state.isSaving)
          Positioned(
            top: barHeight,
            left: 0,
            right: 0,
            child: const LinearProgressIndicator(minHeight: 2),
          ),
      ],
    );
    return _withDiscussionComposer(state, content);
  }

  Widget _withDiscussionComposer(TaskDetailsState state, Widget content) {
    return LayoutBuilder(
      builder: (context, constraints) => Column(
        children: [
          Expanded(child: content),
          Material(
            key: const Key('discussion-docked'),
            color: _taskToolbarBackground(context),
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(
                    color: Theme.of(context).colorScheme.outlineVariant
                        .withValues(
                          alpha: MediaQuery.highContrastOf(context) ? 1 : .45,
                        ),
                  ),
                ),
              ),
              child: SafeArea(
                top: false,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: constraints.maxHeight * .7,
                  ),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 9, 16, 8),
                    child: _discussionComposer(state),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _filesAndHistory(TaskDetailsState state, List<TaskFileModel> files) {
    final filesOpen = _isExpanded('files');
    final historyOpen = _isExpanded('history');
    final colors = Theme.of(context).colorScheme;
    final divider = colors.outlineVariant.withValues(alpha: .55);
    return Material(
      color: _taskToolbarBackground(context),
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _filesHistoryButton(
                    id: 'files',
                    title: 'Файлы',
                    icon: LucideIcons.paperclip,
                    count: files.length,
                    expanded: filesOpen,
                  ),
                ),
                VerticalDivider(
                  width: 1,
                  indent: 10,
                  endIndent: 10,
                  color: divider,
                ),
                Expanded(
                  child: _filesHistoryButton(
                    id: 'history',
                    title: 'История',
                    icon: LucideIcons.history,
                    count: state.history.length,
                    expanded: historyOpen,
                  ),
                ),
              ],
            ),
          ),
          if (filesOpen) ...[
            Divider(height: 1, color: divider),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: TaskFilesViewToggle(
                      grid: _filesGrid,
                      onChanged: (value) => setState(() => _filesGrid = value),
                    ),
                  ),
                  TaskFilesSection(
                    files: files,
                    grid: _filesGrid,
                    uploading: _pickingFiles || state.isSaving,
                    onAdd: _pickFiles,
                    onOpen: _previewFile,
                  ),
                ],
              ),
            ),
          ],
          if (historyOpen) ...[
            Divider(height: 1, color: divider),
            Padding(
              padding: const EdgeInsets.all(12),
              child: _History(entries: state.history),
            ),
          ],
        ],
      ),
    );
  }

  Widget _filesHistoryButton({
    required String id,
    required String title,
    required IconData icon,
    required int count,
    required bool expanded,
  }) {
    final colors = Theme.of(context).colorScheme;
    final color = expanded ? colors.primary : colors.onSurfaceVariant;
    return Semantics(
      button: true,
      expanded: expanded,
      child: InkWell(
        key: ValueKey('task-section-$title'),
        onTap: () => _setExpanded(id, !expanded),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 50),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
            child: Row(
              children: [
                Icon(icon, size: 17, color: color),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    tr(context, title),
                    style: TaskDetailStyle.heading(context)?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: expanded ? colors.primary : colors.onSurface,
                    ),
                  ),
                ),
                if (count > 0) ...[
                  const SizedBox(width: 3),
                  _CountBadge(count: count),
                ],
                const SizedBox(width: 4),
                Icon(
                  expanded ? LucideIcons.chevronDown : LucideIcons.chevronRight,
                  size: 13,
                  color: color,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _discussion(TaskDetailsState state) => _Discussion(
    key: _discussionSection,
    fullscreen: _discussionFullscreen,
    comments: state.detail.comments,
    currentUserId: state.currentUser?.id,
    currentUserName: state.currentUser?.name,
    onOpenFile: _previewFile,
    onReply: state.isSaving ? null : _replyToComment,
    onEdit: state.isSaving ? null : _editComment,
    onReact: state.isSaving
        ? null
        : context.read<TaskDetailsCubit>().toggleCommentReaction,
  );

  Widget _discussionComposer(TaskDetailsState state) {
    return _DiscussionComposer(
      controller: _commentController,
      inputKey: _discussionInput,
      focusNode: _discussionFocus,
      isSending: state.isSaving,
      pickingFiles: _pickingCommentFiles,
      onSend: _sendComment,
      onVoiceSend: _sendCommentVoice,
      onRecordVideo: _recordCommentVideo,
      onVideoHoldStart: _startVideoHold,
      onVideoHoldEnd: _finishVideoHold,
      draftFiles: _commentFiles,
      onAttach: _pickCommentFiles,
      onRemove: (file) => setState(() => _commentFiles.remove(file)),
      onOpenFile: _previewFile,
    );
  }

  Future<void> _editDescription(String value) async {
    final cubit = context.read<TaskDetailsCubit>();
    await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => TaskRichDescriptionEditor(
        initial: value,
        onSave: (html) async =>
            html == value || await cubit.updateDescription(html),
      ),
    );
  }

  Future<void> _selectDeadline(DateTime? current) => _selectDates();

  Future<void> _selectDates({bool selectStart = false}) {
    final cubit = context.read<TaskDetailsCubit>();
    return showTaskDatesSheet(
      context,
      start: cubit.state.task?.start,
      end: cubit.state.task?.end,
      selectStart: selectStart,
      onSave: cubit.updateDates,
    );
  }

  Future<void> _editTiming(int currentMinutes) async {
    final result = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _TimingEditor(minutes: currentMinutes),
    );
    if (result != null && mounted) {
      await context.read<TaskDetailsCubit>().updateEstimate(result);
    }
  }

  Future<void> _editComment(TaskCommentModel comment) async {
    final cubit = context.read<TaskDetailsCubit>();
    final text = await showAppDialog<String>(
      context: context,
      builder: (_) => _CommentEditDialog(text: htmlToPlainText(comment.text)),
    );
    if (text != null && mounted && !cubit.isClosed) {
      await cubit.editComment(comment.id, text);
    }
  }

  void _replyToComment(String author) {
    final draft = _commentController.text;
    final end = draft.length;
    final separator = draft.isEmpty || RegExp(r'\s$').hasMatch(draft)
        ? ''
        : ' ';
    _commentController.insertMention(end, end, author, prefix: separator);
    _discussionFocus.requestFocus();
  }

  Future<void> _recordCommentVideo() async {
    _discussionFocus.unfocus();
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => Dialog.fullscreen(
        child: VideoNoteCapture(
          maxFileBytes: TaskFilePicker.maxFileBytes,
          quickTap: true,
          sendOnStop: true,
          onSend: _sendCommentVideo,
        ),
      ),
    );
  }

  Future<bool> _sendCommentVideo(String path, int seconds) async {
    final cubit = context.read<TaskDetailsCubit>();
    final taskId = widget.taskId;
    final bytes = await File(path).readAsBytes();
    if (!mounted || cubit.isClosed || cubit.state.task?.id != taskId) {
      return false;
    }
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    return cubit.addComment(
      '',
      files: [
        TaskFileModel(
          id: '',
          name: 'video-note-$timestamp-${seconds}s.mp4',
          size: bytes.length,
          type: 'video/mp4',
          dataUrl: 'data:video/mp4;base64,${base64Encode(bytes)}',
        ),
      ],
    );
  }

  Future<bool> _sendCommentVoice(String path, int seconds) async {
    final cubit = context.read<TaskDetailsCubit>();
    final taskId = widget.taskId;
    final file = File(path);
    final size = await file.length();
    if (size == 0 || size > TaskFilePicker.maxFileBytes) return false;
    final bytes = await file.readAsBytes();
    if (!mounted || cubit.isClosed || cubit.state.task?.id != taskId) {
      return false;
    }
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    return cubit.addComment(
      '',
      files: [
        TaskFileModel(
          id: '',
          name: 'voice-note-$timestamp-${seconds}s.m4a',
          size: bytes.length,
          type: 'audio/mp4',
          dataUrl: 'data:audio/mp4;base64,${base64Encode(bytes)}',
        ),
      ],
    );
  }

  Future<void> _sendComment() async {
    final value = _commentController.message.trim();
    if (value.isEmpty && _commentFiles.isEmpty) return;
    final cubit = context.read<TaskDetailsCubit>();
    final success = await cubit.addComment(
      value,
      files: List.of(_commentFiles),
    );
    if (mounted && success) {
      _commentController.clear();
      setState(() => _commentFiles.clear());
    }
  }
}

class _TaskNavigationGlass extends StatelessWidget {
  const _TaskNavigationGlass({required this.child, this.capsule = false});

  final Widget child;
  final bool capsule;

  @override
  Widget build(BuildContext context) {
    final highContrast = MediaQuery.highContrastOf(context);
    final colors = Theme.of(context).colorScheme;
    if (defaultTargetPlatform == TargetPlatform.iOS && !highContrast) {
      return LiquidGlassContainer(
        shape: capsule
            ? const LiquidGlassShape.rect(cornerRadius: 18)
            : const LiquidGlassShape.circle(),
        child: child,
      );
    }
    return Material(
      color: _taskToolbarBackground(context),
      shape: StadiumBorder(
        side: highContrast
            ? BorderSide(color: colors.outline)
            : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

class _TaskGlassHeader extends SliverPersistentHeaderDelegate {
  const _TaskGlassHeader({
    required this.height,
    required this.glassHeight,
    required this.child,
  });

  final double height;
  final double glassHeight;
  final Widget child;

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final background = _taskToolbarBackground(context);
    final highContrast = MediaQuery.highContrastOf(context);
    final scrolled = shrinkOffset > 1 || overlapsContent;
    final blur = scrolled && !highContrast;
    final amount = (shrinkOffset / 24).clamp(0.0, 1.0);
    final tint = background.withValues(alpha: blur ? 1 - .27 * amount : 1);
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: glassHeight,
          child: ClipRect(
            child: blur
                ? BackdropFilter(
                    key: const Key('task-app-bar-glass'),
                    filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                    child: ColoredBox(color: tint),
                  )
                : ColoredBox(color: tint),
          ),
        ),
        child,
      ],
    );
  }

  @override
  bool shouldRebuild(covariant _TaskGlassHeader oldDelegate) =>
      height != oldDelegate.height ||
      glassHeight != oldDelegate.glassHeight ||
      child != oldDelegate.child;
}

class _TaskHeader extends StatelessWidget {
  const _TaskHeader({
    required this.titleEditor,
    required this.task,
    required this.labels,
    required this.columnName,
    required this.onToggleCompleted,
    required this.isSaving,
  });

  final GlobalKey<_TaskTitleEditorState> titleEditor;
  final ProjectTaskModel task;
  final List<TaskLabelModel> labels;
  final String columnName;
  final VoidCallback onToggleCompleted;
  final bool isSaving;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: _taskToolbarBackground(context),
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(10, 8, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Wrap(
              spacing: 7,
              runSpacing: 7,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Semantics(
                  button: true,
                  label: tr(context, "Изменить колонку: {p0}", {
                    'p0': columnName,
                  }),
                  child: InkWell(
                    onTap: isSaving
                        ? null
                        : () async {
                            final cubit = context.read<TaskDetailsCubit>();
                            final columns = cubit.state.columns
                                .where((e) => !e.archived)
                                .toList();
                            final selected = await showAppActionMenu<String>(
                              context,
                              title: 'Колонка задачи',
                              groups: [
                                [
                                  if (columns.isEmpty)
                                    for (final entry in {
                                      'TODO': 'К выполнению',
                                      'PROGRESS': 'В работе',
                                      'DONE': 'Завершено',
                                    }.entries)
                                      AppMenuAction(
                                        value: entry.key,
                                        label: entry.value,
                                        icon: LucideIcons.columns3,
                                        selected: task.status == entry.key,
                                      ),
                                  for (final column in columns)
                                    AppMenuAction(
                                      value: column.statusMap,
                                      label: column.name,
                                      icon: LucideIcons.columns3,
                                      selected: task.status == column.statusMap,
                                    ),
                                ],
                              ],
                            );
                            if (selected != null && !cubit.isClosed) {
                              await cubit.updateStatus(selected);
                            }
                          },
                    borderRadius: BorderRadius.circular(8),
                    child: _SoftChip(label: columnName),
                  ),
                ),
                for (final epic in task.epics)
                  Semantics(
                    button: true,
                    label: tr(context, "Изменить эпики: {p0}", {
                      'p0': epic.name,
                    }),
                    child: InkWell(
                      onTap: isSaving
                          ? null
                          : () => showTaskExtras(context, TaskExtraTab.epics),
                      borderRadius: BorderRadius.circular(99),
                      child: _LabelChip(
                        label: TaskLabelModel(
                          id: epic.id,
                          text: epic.name,
                          color: epic.color,
                        ),
                      ),
                    ),
                  ),
                TextButton.icon(
                  icon: const Icon(LucideIcons.plus, size: 14),
                  label: Text(tr(context, 'Эпик')),
                  style: TextButton.styleFrom(
                    foregroundColor: Theme.of(context).colorScheme.primary,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(44, 44),
                    textStyle: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                    shape: const StadiumBorder(),
                  ),
                  onPressed: isSaving
                      ? null
                      : () => showTaskExtras(context, TaskExtraTab.epics),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                InkWell(
                  key: const Key('task-complete-toggle'),
                  onTap: isSaving ? null : onToggleCompleted,
                  customBorder: const CircleBorder(),
                  child: SizedBox.square(
                    dimension: AppSpacing.touchTarget,
                    child: Center(
                      child: TaskCompletionIndicator(completed: task.isDone),
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: _TaskTitleEditor(
                    key: titleEditor,
                    title: task.title,
                    disabled: isSaving,
                    onSave: context.read<TaskDetailsCubit>().updateTitle,
                  ),
                ),
              ],
            ),
            if (labels.isNotEmpty) ...<Widget>[
              const SizedBox(height: 14),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: labels
                    .map((label) => _LabelChip(label: label))
                    .toList(growable: false),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Description extends StatelessWidget {
  const _Description({required this.value, required this.onTap});

  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isEmpty = htmlToPlainText(value).isEmpty;
    final colors = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(AppRadius.md);
    return Material(
      color: _taskToolbarBackground(context),
      borderRadius: radius,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  children: [
                    Icon(
                      LucideIcons.alignLeft,
                      size: 15,
                      color: colors.onSurfaceVariant,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        tr(context, 'Описание'),
                        style: TaskDetailStyle.label(context),
                      ),
                    ),
                    Icon(
                      LucideIcons.chevronRight,
                      size: 13,
                      color: colors.onSurfaceVariant,
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                if (isEmpty)
                  Text(
                    tr(context, 'Добавить описание…'),
                    style: AppTypography.body(
                      context,
                    )?.copyWith(color: colors.onSurfaceVariant),
                  )
                else
                  TaskRichDescriptionView(value: value, maxLines: 6),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MetadataStrip extends StatelessWidget {
  const _MetadataStrip({
    required this.task,
    required this.onDeadlineTap,
    required this.onAssigneesTap,
  });

  final ProjectTaskModel task;
  final VoidCallback onDeadlineTap;
  final VoidCallback? onAssigneesTap;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 8.0;
        final halfWidth = (constraints.maxWidth - gap) / 2;
        final itemWidth =
            halfWidth < MediaQuery.textScalerOf(context).scale(112)
            ? constraints.maxWidth
            : halfWidth;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: <Widget>[
            _MetadataCard(
              width: itemWidth,
              label: 'Исполнители',
              icon: LucideIcons.users,
              onTap: onAssigneesTap,
              child: task.assignees.isEmpty
                  ? Text(tr(context, 'Не назначены'))
                  : _Assignees(assignees: task.assignees),
            ),
            _MetadataCard(
              width: itemWidth,
              label: 'Срок',
              icon: LucideIcons.calendarClock,
              onTap: onDeadlineTap,
              child: Text(
                task.end == null
                    ? tr(context, 'Без срока')
                    : formatRussianTaskDate(task.end!),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: isTaskOverdue(task, DateTime.now())
                      ? AppColors.of(context).error
                      : null,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _MetadataCard extends StatelessWidget {
  const _MetadataCard({
    required this.width,
    required this.label,
    required this.icon,
    required this.child,
    this.onTap,
  });

  final double width;
  final String label;
  final IconData icon;
  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ConstrainedBox(
      constraints: BoxConstraints(
        minWidth: width,
        maxWidth: width,
        minHeight: 68,
      ),
      child: Material(
        color: _taskToolbarBackground(context),
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadius.md),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Icon(icon, size: 15, color: AppColors.of(context).muted),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        tr(context, label),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TaskDetailStyle.label(context),
                      ),
                    ),
                    if (onTap != null) ...<Widget>[
                      const SizedBox(width: 5),
                      Icon(
                        LucideIcons.chevronRight,
                        size: 13,
                        color: AppColors.of(context).muted,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                DefaultTextStyle(
                  style: AppTypography.body(context)!.copyWith(
                    color: colors.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                  child: child,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ExpandableSection extends StatelessWidget {
  const _ExpandableSection({
    required this.expanded,
    this.onExpansionChanged,
    required this.icon,
    required this.title,
    required this.count,
    required this.child,
    this.progress,
    this.onAdd,
    this.headerAction,
  });

  final IconData icon;
  final String title;
  final int count;
  final double? progress;
  final VoidCallback? onAdd;
  final Widget? headerAction;
  final bool expanded;
  final ValueChanged<bool>? onExpansionChanged;
  final Widget child;

  Widget _progressBar(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(2),
    child: LinearProgressIndicator(
      value: progress!.clamp(0, 1),
      minHeight: 3,
      backgroundColor: AppColors.of(context).skeletonTrack,
      color: AppColors.accent,
    ),
  );

  Widget _percentage(BuildContext context) => Text(
    '${(progress! * 100).round()}%',
    style: TextStyle(
      fontSize: 11,
      fontWeight: FontWeight.w500,
      color: AppColors.of(context).muted,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final radius = BorderRadius.circular(18);
    final toggle = onExpansionChanged;
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Material(
        color: _taskToolbarBackground(context),
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final inlineProgress =
                    progress != null &&
                    constraints.maxWidth >= 276 &&
                    MediaQuery.textScalerOf(context).scale(13) <= 16;
                return Semantics(
                  button: toggle != null,
                  expanded: toggle == null ? null : expanded,
                  child: InkWell(
                    key: ValueKey('task-section-$title'),
                    onTap: toggle == null ? null : () => toggle(!expanded),
                    child: Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        12,
                        4,
                        10,
                        4,
                      ),
                      child: Column(
                        children: [
                          ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 44),
                            child: Row(
                              children: [
                                Container(
                                  width: 32,
                                  height: 32,
                                  decoration: BoxDecoration(
                                    color: expanded
                                        ? colors.primary.withValues(alpha: .13)
                                        : colors.surfaceContainerHighest,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Icon(
                                    icon,
                                    key: ValueKey('section-icon-$title'),
                                    size: 18,
                                    color: expanded
                                        ? colors.primary
                                        : colors.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          tr(context, title),
                                          style:
                                              TaskDetailStyle.heading(
                                                context,
                                              )?.copyWith(
                                                fontWeight: FontWeight.w600,
                                              ),
                                        ),
                                      ),
                                      if (count > 0 || title == 'Ресурс') ...[
                                        const SizedBox(width: 6),
                                        _CountBadge(count: count),
                                      ],
                                    ],
                                  ),
                                ),
                                if (inlineProgress) ...[
                                  const SizedBox(width: 4),
                                  _percentage(context),
                                  const SizedBox(width: 6),
                                  SizedBox(
                                    width: constraints.maxWidth >= 350
                                        ? 54
                                        : 32,
                                    child: _progressBar(context),
                                  ),
                                ],
                                if (onAdd != null ||
                                    progress != null ||
                                    title == 'Ресурс') ...[
                                  const SizedBox(width: 4),
                                  IconButton(
                                    key: ValueKey('task-section-add-$title'),
                                    tooltip: title == 'Ресурс'
                                        ? tr(context, 'Добавить ресурс')
                                        : tr(context, 'Добавить элемент'),
                                    onPressed: onAdd == null
                                        ? null
                                        : () {
                                            if (!expanded) {
                                              toggle?.call(true);
                                            }
                                            onAdd!();
                                          },
                                    icon: Container(
                                      width: 28,
                                      height: 28,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: onAdd == null
                                            ? colors.surfaceContainerHighest
                                            : colors.primary.withValues(
                                                alpha: .12,
                                              ),
                                      ),
                                      child: const Icon(
                                        LucideIcons.plus,
                                        size: 17,
                                      ),
                                    ),
                                    color: colors.primary,
                                    constraints: const BoxConstraints.tightFor(
                                      width: 44,
                                      height: 44,
                                    ),
                                    padding: EdgeInsets.zero,
                                  ),
                                ],
                                ?headerAction,
                                if (toggle != null) ...[
                                  const SizedBox(width: 6),
                                  Icon(
                                    expanded
                                        ? LucideIcons.chevronDown
                                        : LucideIcons.chevronRight,
                                    key: ValueKey('section-disclosure-$title'),
                                    size: 15,
                                    color: expanded
                                        ? colors.primary
                                        : colors.onSurfaceVariant,
                                  ),
                                ],
                              ],
                            ),
                          ),
                          if (progress != null && !inlineProgress)
                            Padding(
                              padding: const EdgeInsetsDirectional.fromSTEB(
                                42,
                                0,
                                24,
                                6,
                              ),
                              child: Row(
                                children: [
                                  _percentage(context),
                                  const SizedBox(width: 10),
                                  Expanded(child: _progressBar(context)),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
            AnimatedSize(
              duration: reducedMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 150),
              alignment: Alignment.topCenter,
              curve: Curves.easeOutCubic,
              child: expanded
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Divider(
                          height: 1,
                          indent: 12,
                          endIndent: 12,
                          color: colors.outlineVariant.withValues(alpha: .48),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                          child: child,
                        ),
                      ],
                    )
                  : const SizedBox(width: double.infinity),
            ),
          ],
        ),
      ),
    );
  }
}

class _DiscussionController extends TextEditingController {
  List<TextRange> _mentions = [];

  @override
  set value(TextEditingValue next) {
    final before = text;
    final after = next.text;
    if (_mentions.isNotEmpty && before != after) {
      var start = 0;
      while (start < before.length &&
          start < after.length &&
          before.codeUnitAt(start) == after.codeUnitAt(start)) {
        start++;
      }
      var oldEnd = before.length;
      var newEnd = after.length;
      while (oldEnd > start &&
          newEnd > start &&
          before.codeUnitAt(oldEnd - 1) == after.codeUnitAt(newEnd - 1)) {
        oldEnd--;
        newEnd--;
      }
      final shift = newEnd - oldEnd;
      _mentions = [
        for (final range in _mentions)
          if (range.end <= start)
            range
          else if (range.start >= oldEnd)
            TextRange(start: range.start + shift, end: range.end + shift),
      ];
    }
    super.value = next;
  }

  bool hasMentionAt(int offset) =>
      _mentions.any((range) => range.start == offset);

  void insertMention(int start, int end, String name, {String prefix = ''}) {
    final tag = '@$name';
    value = TextEditingValue(
      text: text.replaceRange(start, end, '$prefix$tag '),
      selection: TextSelection.collapsed(
        offset: start + prefix.length + tag.length + 1,
      ),
    );
    _mentions.add(
      TextRange(
        start: start + prefix.length,
        end: start + prefix.length + tag.length,
      ),
    );
    _mentions.sort((a, b) => a.start.compareTo(b.start));
    notifyListeners();
  }

  String get message {
    var result = text;
    for (final range in _mentions.reversed) {
      result = result.replaceRange(
        range.start,
        range.end,
        '@[${text.substring(range.start + 1, range.end)}]',
      );
    }
    return result;
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    if (_mentions.isEmpty || (withComposing && value.isComposingRangeValid)) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    final colors = AppColors.of(context);
    final children = <TextSpan>[];
    var offset = 0;
    for (final range in _mentions) {
      children.add(TextSpan(text: text.substring(offset, range.start)));
      children.add(
        TextSpan(
          text: range.textInside(text),
          style: TextStyle(color: colors.accent, fontWeight: FontWeight.w600),
        ),
      );
      offset = range.end;
    }
    children.add(TextSpan(text: text.substring(offset)));
    return TextSpan(style: style, children: children);
  }
}

class _Discussion extends StatefulWidget {
  const _Discussion({
    super.key,
    required this.fullscreen,
    required this.comments,
    this.currentUserId,
    required this.onOpenFile,
    this.onReply,
    this.currentUserName,
    this.onEdit,
    this.onReact,
  });

  final List<TaskCommentModel> comments;
  final bool fullscreen;
  final String? currentUserId;
  final ValueChanged<TaskFileModel> onOpenFile;
  final ValueChanged<String>? onReply;
  final String? currentUserName;
  final ValueChanged<TaskCommentModel>? onEdit;
  final Future<bool> Function(String, String)? onReact;

  @override
  State<_Discussion> createState() => _DiscussionState();
}

class _DiscussionState extends State<_Discussion> {
  final _scrollController = ScrollController(keepScrollOffset: false);

  @override
  void didUpdateWidget(covariant _Discussion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.comments.length <= oldWidget.comments.length &&
        widget.comments.lastOrNull?.id == oldWidget.comments.lastOrNull?.id) {
      return;
    }
    final newest = widget.comments.lastOrNull;
    if (newest == null ||
        oldWidget.comments.any((item) => item.id == newest.id)) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final duration = MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 200);
      final position = _scrollController.position;
      if (duration == Duration.zero) {
        _scrollController.jumpTo(position.minScrollExtent);
      } else {
        _scrollController.animateTo(
          position.minScrollExtent,
          duration: duration,
          curve: Curves.easeOut,
        );
      }
      Scrollable.ensureVisible(
        context,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        duration: duration,
        curve: Curves.easeOut,
      );
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  bool _isMine(TaskCommentModel comment) =>
      widget.currentUserId?.isNotEmpty == true &&
      comment.authorId == widget.currentUserId;

  bool _sameAuthor(TaskCommentModel first, TaskCommentModel second) =>
      first.authorId?.isNotEmpty == true && first.authorId == second.authorId;

  @override
  Widget build(BuildContext context) {
    final comments = widget.comments;
    if (comments.isEmpty) {
      if (widget.fullscreen) {
        return Center(child: _EmptyText(tr(context, 'Комментариев пока нет.')));
      }
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: _EmptyText(tr(context, 'Комментариев пока нет.')),
      );
    }

    final media = MediaQuery.of(context);
    final maxHeight = ((media.size.height - media.viewInsets.bottom) * .47)
        .clamp(120.0, 400.0);
    final messages = ListView.builder(
      key: const PageStorageKey('discussion-messages'),
      controller: _scrollController,
      reverse: true,
      shrinkWrap: !widget.fullscreen,
      primary: false,
      physics: const ClampingScrollPhysics(),
      padding: const EdgeInsets.symmetric(vertical: 6),
      itemCount: comments.length,
      itemBuilder: (context, index) =>
          _bubble(comments, comments.length - 1 - index),
    );
    return widget.fullscreen
        ? messages
        : ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: messages,
          );
  }

  Widget _bubble(List<TaskCommentModel> comments, int index) {
    final comment = comments[index];
    return _CommentBubble(
      comment: comment,
      startsGroup: index == 0 || !_sameAuthor(comments[index - 1], comment),
      endsGroup:
          index == comments.length - 1 ||
          !_sameAuthor(comment, comments[index + 1]),
      onOpenFile: widget.onOpenFile,
      isMine: _isMine(comment),
      currentUserName: widget.currentUserName,
      onEdit: widget.onEdit != null && _isMine(comment) && !comment.isEdited
          ? () => widget.onEdit?.call(comment)
          : null,
      onReact:
          widget.onReact == null ||
              widget.currentUserName?.trim().isNotEmpty != true
          ? null
          : (emoji) => widget.onReact?.call(comment.id, emoji),
      onReply:
          widget.onReply == null ||
              _isMine(comment) ||
              comment.author.trim().isEmpty ||
              comment.author.contains(']') ||
              comment.author.startsWith('Удалённый пользователь')
          ? null
          : () => widget.onReply?.call(comment.author.trim()),
    );
  }
}

class _DiscussionComposer extends StatelessWidget {
  const _DiscussionComposer({
    required this.controller,
    required this.inputKey,
    required this.focusNode,
    required this.isSending,
    required this.pickingFiles,
    required this.onSend,
    required this.onVoiceSend,
    required this.onRecordVideo,
    required this.onVideoHoldStart,
    required this.onVideoHoldEnd,
    required this.draftFiles,
    required this.onAttach,
    required this.onRemove,
    required this.onOpenFile,
  });
  final List<TaskFileModel> draftFiles;
  final VoidCallback onAttach;
  final ValueChanged<TaskFileModel> onRemove, onOpenFile;

  final _DiscussionController controller;
  final GlobalKey inputKey;
  final FocusNode focusNode;
  final bool isSending;
  final bool pickingFiles;
  final Future<bool> Function(String path, int seconds) onVoiceSend;
  final VoidCallback onSend, onRecordVideo, onVideoHoldStart;
  final ValueChanged<VideoNoteHoldAction> onVideoHoldEnd;

  @override
  Widget build(BuildContext context) {
    const controlHeight = 44.0;
    final colors = AppColors.of(context);
    final highContrast = MediaQuery.highContrastOf(context);
    final glass = defaultTargetPlatform == TargetPlatform.iOS && !highContrast;
    final leadingStyle = IconButton.styleFrom(
      fixedSize: const Size.square(controlHeight),
      foregroundColor: colors.ink,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );

    Widget leadingSurface(Widget child) => glass
        ? LiquidGlassContainer(
            shape: const LiquidGlassShape.rect(cornerRadius: 22),
            child: child,
          )
        : DecoratedBox(
            decoration: ShapeDecoration(
              color: colors.badgeSurface,
              shape: StadiumBorder(
                side: highContrast
                    ? BorderSide(color: colors.ink)
                    : BorderSide.none,
              ),
            ),
            child: child,
          );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (draftFiles.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: SizedBox(
              height: MediaQuery.textScalerOf(
                context,
              ).scale(62).clamp(62.0, 100.0),
              child: ListView.separated(
                key: const Key('discussion-draft-attachments'),
                scrollDirection: Axis.horizontal,
                itemCount: draftFiles.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final file = draftFiles[index];
                  return TaskDraftAttachment(
                    key: ValueKey(file.id),
                    file: file,
                    onOpen: () => onOpenFile(file),
                    onRemove: isSending ? null : () => onRemove(file),
                  );
                },
              ),
            ),
          ),
        Column(
          key: const Key('discussion_composer'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: controller,
              builder: (context, value, _) {
                final cursor = value.selection.extentOffset;
                if (isSending || cursor < 0 || cursor > value.text.length) {
                  return const SizedBox.shrink();
                }
                final match = RegExp(
                  r'(^|[\s(])@([^@\s\[\]]*)$',
                ).firstMatch(value.text.substring(0, cursor));
                if (match == null) return const SizedBox.shrink();
                final start = match.start + match.group(1)!.length;
                if (controller.hasMentionAt(start)) {
                  return const SizedBox.shrink();
                }
                return _DiscussionMentions(
                  query: match.group(2)!,
                  onSelected: (name) {
                    if (controller.value != value) return;
                    controller.insertMention(start, cursor, name);
                    focusNode.requestFocus();
                  },
                );
              },
            ),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: controller,
              child: KeyedSubtree(
                key: inputKey,
                child: TextField(
                  key: const Key('discussion_input'),
                  contextMenuBuilder: (_, editable) =>
                      AdaptiveTextSelectionToolbar.editableText(
                        editableTextState: editable,
                      ),
                  controller: controller,
                  focusNode: focusNode,
                  onTapOutside: (_) => focusNode.unfocus(),
                  enabled: !isSending,
                  minLines: 1,
                  maxLines: 4,
                  style: AppTypography.body(context),
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    hintText: tr(context, 'Комментарий…'),
                    hintMaxLines: 1,
                    filled: false,
                    isDense: true,
                    constraints: const BoxConstraints(minHeight: controlHeight),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(22),
                      borderSide: highContrast
                          ? BorderSide(color: colors.ink)
                          : BorderSide.none,
                    ),
                    focusedBorder: const OutlineInputBorder(
                      borderRadius: BorderRadius.all(Radius.circular(22)),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                ),
              ),

              builder: (context, value, field) => VoiceComposer(
                textField: field!,
                hasText: value.text.trim().isNotEmpty || draftFiles.isNotEmpty,
                isSending: isSending,
                onTextSend: onSend,
                onVoiceSend: onVoiceSend,
                textSendKey: const Key('discussion_send'),
                controlSize: controlHeight,
                leading: Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: ListenableBuilder(
                    listenable: focusNode,
                    builder: (context, _) => leadingSurface(
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            key: const Key('discussion_attach'),
                            tooltip: tr(
                              context,
                              'Прикрепить файлы к комментарию',
                            ),
                            onPressed: isSending || pickingFiles
                                ? null
                                : onAttach,
                            icon: const Icon(LucideIcons.paperclip, size: 20),
                            style: leadingStyle,
                          ),
                          if (!focusNode.hasFocus)
                            VideoNoteButton(
                              buttonKey: const Key('discussion-video-note'),
                              style: leadingStyle,
                              enabled: !isSending,
                              onTap: onRecordVideo,
                              onHoldStart: onVideoHoldStart,
                              onHoldEnd: onVideoHoldEnd,
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _DiscussionMentions extends StatefulWidget {
  const _DiscussionMentions({required this.query, required this.onSelected});

  final String query;
  final ValueChanged<String> onSelected;

  @override
  State<_DiscussionMentions> createState() => _DiscussionMentionsState();
}

class _DiscussionMentionsState extends State<_DiscussionMentions> {
  late Future<List<TaskAssigneeModel>> _people;

  @override
  void initState() {
    super.initState();
    _people = context.read<TaskDetailsCubit>().getAssigneeCandidates();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return FutureBuilder<List<TaskAssigneeModel>>(
      future: _people,
      builder: (context, snapshot) {
        final query = widget.query.toLowerCase();
        final names = <String>{};
        final matches = [
          if ('все'.contains(query))
            const TaskAssigneeModel(userId: '', name: 'все'),
          for (final person in snapshot.data ?? const <TaskAssigneeModel>[])
            if (person.name.trim().isNotEmpty &&
                !person.name.contains(']') &&
                person.name.toLowerCase().contains(query) &&
                names.add(person.name.toLowerCase()))
              person,
        ].take(6).toList();
        if (matches.isEmpty &&
            snapshot.connectionState == ConnectionState.done &&
            !snapshot.hasError) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Material(
            color: colors.subtleSurface,
            borderRadius: BorderRadius.circular(20),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 192),
              child: ListView(
                key: const Key('discussion-mentions'),
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                children: [
                  for (final person in matches)
                    ListTile(
                      minTileHeight: 44,
                      leading: person.userId.isEmpty
                          ? const Icon(LucideIcons.users)
                          : UserAvatar(
                              size: 28,
                              userId: person.userId,
                              name: person.name,
                              avatarUrl: person.avatarUrl,
                            ),
                      title: Text(
                        person.userId.isEmpty
                            ? tr(context, 'Все участники')
                            : person.name,
                      ),
                      onTap: () => widget.onSelected(person.name.trim()),
                    ),
                  if (snapshot.connectionState == ConnectionState.waiting)
                    const LinearProgressIndicator(),
                  if (snapshot.hasError)
                    TextButton(
                      onPressed: () => setState(() {
                        _people = context
                            .read<TaskDetailsCubit>()
                            .getAssigneeCandidates();
                      }),
                      child: Text(tr(context, 'Повторить')),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CommentBubble extends StatelessWidget {
  static final _mentions = RegExp(r'@\[([^\]\n]+)\]');

  const _CommentBubble({
    required this.comment,
    required this.isMine,
    required this.startsGroup,
    required this.endsGroup,
    required this.onOpenFile,
    this.onReply,
    this.currentUserName,
    this.onEdit,
    this.onReact,
  });
  final ValueChanged<TaskFileModel> onOpenFile;
  final VoidCallback? onReply, onEdit;
  final String? currentUserName;
  final ValueChanged<String>? onReact;

  Future<void> _showActions(BuildContext context) async {
    final navigator = Navigator.of(context);
    final overlay = navigator.overlay!.context.findRenderObject()! as RenderBox;
    final target = context.findRenderObject()! as RenderBox;
    final anchor =
        target.localToGlobal(Offset.zero, ancestor: overlay) & target.size;
    final canEdit =
        onEdit != null && comment.withinActionWindow(DateTime.now());
    final canReact = onReact != null && !comment.isDeleted;
    final text = htmlToPlainText(comment.text).trim();
    final actions = [
      if (onReply != null) ('reply', LucideIcons.reply, 'Ответить'),
      if (text.isNotEmpty) ('copy', LucideIcons.copy, 'Копировать'),
      if (canEdit) ('edit', LucideIcons.pencil, 'Редактировать'),
    ];
    if (actions.isEmpty && !canReact) return;

    const quickEmojis = ['👍', '❤', '😂', '😮', '😢', '🙏', '👏'];
    final messageTextStyle = DefaultTextStyle.of(context).style;
    final action = await showGeneralDialog<String>(
      context: context,
      useRootNavigator: false,
      requestFocus: false,
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: Colors.black.withValues(alpha: .16),
      transitionDuration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 160),
      transitionBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
      pageBuilder: (menuContext, _, _) {
        final media = MediaQuery.of(menuContext);
        final colors = AppColors.of(menuContext);
        final glass = !media.highContrast;
        final safeTop = overlay.globalToLocal(Offset(0, media.padding.top)).dy;
        final safeBottom = overlay
            .globalToLocal(
              Offset(
                0,
                media.size.height -
                    media.viewInsets.bottom -
                    media.padding.bottom,
              ),
            )
            .dy;
        final top = safeTop.clamp(0.0, overlay.size.height);
        final bottom = safeBottom.clamp(top, overlay.size.height);
        final alignment = isMine ? Alignment.centerRight : Alignment.centerLeft;
        final crossAlignment = isMine
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start;

        Widget surface(double radius, Widget child) {
          final borderRadius = BorderRadius.circular(radius);
          final dark = Theme.of(menuContext).brightness == Brightness.dark;
          final content = Material(
            type: MaterialType.transparency,
            child: child,
          );
          if (!glass) {
            return Material(
              color: colors.canvas,
              borderRadius: borderRadius,
              clipBehavior: Clip.antiAlias,
              child: child,
            );
          }

          final tint = colors.canvas.withValues(alpha: dark ? .52 : .55);
          final highlight = Colors.white.withValues(alpha: dark ? .17 : .50);
          final backdrop = BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
            child: ColoredBox(color: tint, child: content),
          );
          return DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: borderRadius,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: dark ? .23 : .12),
                  blurRadius: 18,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: borderRadius,
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(
                  borderRadius: borderRadius,
                  border: Border.all(color: highlight, width: .8),
                ),
                child: backdrop,
              ),
            ),
          );
        }

        return Stack(
          children: [
            Positioned.fill(
              top: top,
              bottom: overlay.size.height - bottom,
              left: 12,
              right: 12,
              child: CustomSingleChildLayout(
                delegate: _CommentMenuLayout(
                  preferredY: anchor.top - top - (canReact ? 62 : 0),
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final inset = isMine
                        ? overlay.size.width - anchor.right - 12
                        : anchor.left - 12;
                    final messageInset = inset.clamp(0.0, constraints.maxWidth);
                    final width = (constraints.maxWidth - messageInset).clamp(
                      0.0,
                      anchor.width,
                    );
                    final trayWidth = constraints.maxWidth.clamp(0.0, 352.0);
                    final quickCount = ((trayWidth / 44).floor() - 1).clamp(
                      0,
                      7,
                    );
                    return SingleChildScrollView(
                      primary: false,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: crossAlignment,
                        children: [
                          if (canReact) ...[
                            surface(
                              28,
                              SizedBox(
                                key: const Key('comment-reaction-tray'),
                                width: trayWidth,
                                height: 54,
                                child: Row(
                                  children: [
                                    for (final emoji in quickEmojis.take(
                                      quickCount,
                                    ))
                                      Expanded(
                                        child: IconButton(
                                          tooltip: emoji,
                                          onPressed: () => navigator.pop(emoji),
                                          icon: ReactionEmoji(emoji, size: 28),
                                        ),
                                      ),
                                    Expanded(
                                      child: IconButton(
                                        tooltip: tr(menuContext, 'Ещё'),
                                        padding: EdgeInsets.zero,
                                        onPressed: () => navigator.pop('more'),
                                        icon: DecoratedBox(
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: colors.accent.withValues(
                                              alpha: .13,
                                            ),
                                          ),
                                          child: const SizedBox.square(
                                            dimension: 34,
                                            child: Icon(
                                              LucideIcons.plus,
                                              size: 18,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                          ],
                          Align(
                            alignment: alignment,
                            child: Padding(
                              padding: isMine
                                  ? EdgeInsets.only(right: messageInset)
                                  : EdgeInsets.only(left: messageInset),
                              child: ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxHeight: constraints.maxHeight * .48,
                                ),
                                child: SingleChildScrollView(
                                  primary: false,
                                  child: SizedBox(
                                    width: width,
                                    child: IgnorePointer(
                                      child: Material(
                                        type: MaterialType.transparency,
                                        child: DefaultTextStyle(
                                          style: messageTextStyle,
                                          child: Builder(
                                            builder: (context) =>
                                                _bubbleContent(
                                                  context,
                                                  preview: true,
                                                ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          if (actions.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            surface(
                              24,
                              SizedBox(
                                key: const Key('comment-context-actions'),
                                width: 244,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    for (final (value, icon, label) in actions)
                                      InkWell(
                                        onTap: () => navigator.pop(value),
                                        child: ConstrainedBox(
                                          constraints: const BoxConstraints(
                                            minHeight: 48,
                                          ),
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 16,
                                              vertical: 10,
                                            ),
                                            child: _CommentMenuLabel(
                                              icon: icon,
                                              label: tr(menuContext, label),
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        );
      },
    );
    if (!context.mounted || action == null) return;
    switch (action) {
      case 'reply':
        onReply?.call();
      case 'copy':
        await Clipboard.setData(
          ClipboardData(
            text: text.replaceAllMapped(
              RegExp(r'@\[([^\]\n]+)\]'),
              (match) => '@${match.group(1)}',
            ),
          ),
        );
      case 'edit':
        onEdit?.call();
      case 'more':
        final emoji = await showModalBottomSheet<String>(
          context: context,
          useSafeArea: true,
          isScrollControlled: true,
          showDragHandle: false,
          backgroundColor: Colors.transparent,
          barrierColor: Colors.black.withValues(alpha: .22),
          builder: (_) => const TaskReactionPicker(),
        );
        if (context.mounted && emoji != null) {
          onReact?.call(emoji);
          await TaskReactionPicker.remember(emoji);
        }
      default:
        onReact?.call(action);
        await TaskReactionPicker.remember(action);
    }
  }

  final TaskCommentModel comment;
  final bool isMine, startsGroup, endsGroup;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: endsGroup ? 12 : 3),
    child: LayoutBuilder(
      builder: (context, constraints) => Align(
        key: ValueKey('comment-alignment-${comment.id}'),
        alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: constraints.maxWidth * 0.86),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (!isMine) ...[
                if (endsGroup)
                  UserAvatar(
                    size: 30,
                    userId: comment.authorId,
                    name: comment.author,
                    avatarUrl:
                        (comment.raw['authorAvatarUrl'] ??
                                comment.raw['avatarUrl'])
                            as String?,
                  )
                else
                  const SizedBox(width: 30),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Builder(
                  builder: (bubbleContext) => GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onLongPress: () => _showActions(bubbleContext),
                    child: _bubbleContent(bubbleContext),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _bubbleContent(BuildContext context, {bool preview = false}) {
    final reactions = comment.reactions;
    final viewerName = currentUserName?.trim();
    final showReply =
        !preview &&
        !comment.isDeleted &&
        onReply != null &&
        viewerName != null &&
        viewerName.isNotEmpty &&
        _mentions
            .allMatches(htmlToPlainText(comment.text))
            .any((match) => match.group(1)?.trim() == viewerName);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: isMine
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        _messageSurface(context, preview: preview),
        if (reactions.isNotEmpty)
          Transform.translate(
            offset: const Offset(0, -5),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Wrap(
                alignment: isMine ? WrapAlignment.end : WrapAlignment.start,
                spacing: -3,
                runSpacing: 4,
                children: [
                  for (final reaction in reactions)
                    _CommentReaction(
                      emoji: reaction['emoji'] as String,
                      count: int.tryParse('${reaction['count']}') ?? 1,
                      selected:
                          reaction['authors'] is List &&
                          (reaction['authors'] as List).contains(
                            currentUserName?.trim(),
                          ),
                      onTap: preview || onReact == null || comment.isDeleted
                          ? null
                          : () => onReact?.call(reaction['emoji'] as String),
                    ),
                ],
              ),
            ),
          ),
        if (showReply)
          TextButton.icon(
            key: ValueKey('comment-reply-${comment.id}'),
            onPressed: onReply,
            icon: const Icon(LucideIcons.reply, size: 16),
            label: Text(tr(context, 'Ответить')),
          ),
      ],
    );
  }

  Widget _messageSurface(BuildContext context, {required bool preview}) {
    final text = htmlToPlainText(comment.text);
    final audioMarker = RegExp(
      r'^\[\[audio:[^:]+:(\d+)\]\]$',
    ).firstMatch(text.trim());
    final audioSource = comment.raw['audioDataUrl'];
    final files = comment.files;
    final timestamp = _commentTime(comment.time);
    final mediaOnly =
        text.trim().isEmpty &&
        files.isNotEmpty &&
        files.every(
          (file) =>
              TaskCommentAttachment.isVideoNote(file) ||
              TaskCommentAttachment.hasImagePreview(file),
        );
    return Container(
      key: ValueKey(
        preview
            ? 'comment-preview-${comment.id}'
            : 'comment-bubble-${comment.id}',
      ),
      padding: mediaOnly
          ? const EdgeInsets.symmetric(vertical: 4)
          : const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: mediaOnly
            ? Colors.transparent
            : isMine
            ? AppColors.of(context).outgoingMessage
            : AppColors.of(context).subtleSurface,
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(18),
          topRight: const Radius.circular(18),
          bottomLeft: Radius.circular(!isMine && endsGroup ? 6 : 18),
          bottomRight: Radius.circular(isMine && endsGroup ? 6 : 18),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: mediaOnly && isMine
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          if (!isMine && startsGroup && comment.author.trim().isNotEmpty) ...[
            Text(
              comment.author,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: AppColors.of(context).accent,
              ),
            ),
            const SizedBox(height: 3),
          ],
          if (audioMarker != null && audioSource is String)
            VoiceMessagePlayer(
              id: comment.id,
              source: audioSource,
              durationSeconds: int.tryParse(audioMarker[1]!),
            )
          else if (text.trim().isNotEmpty)
            Text.rich(
              TextSpan(
                children: [
                  for (final part in RegExp(
                    r'@\[([^\]\n]+)\]|[^@]+|@',
                  ).allMatches(text))
                    if (part.group(1) case final name?)
                      TextSpan(
                        text: '@$name',
                        style: TextStyle(
                          color: AppColors.of(context).accent,
                          fontWeight: FontWeight.w600,
                        ),
                      )
                    else
                      TextSpan(text: part.group(0)),
                ],
              ),
              style: TextStyle(
                fontSize: 14,
                height: 1.35,
                color: AppColors.of(context).ink,
              ),
            ),
          for (final file in files)
            TaskCommentAttachment(file: file, onOpen: () => onOpenFile(file)),
          if (timestamp.isNotEmpty || comment.isEdited) ...[
            const SizedBox(height: 4),
            Text(
              [
                if (timestamp.isNotEmpty) timestamp,
                if (comment.isEdited) tr(context, 'изменено'),
              ].join(' · '),
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: AppColors.of(context).muted,
                fontWeight: FontWeight.w400,
                letterSpacing: .1,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CommentReaction extends StatelessWidget {
  const _CommentReaction({
    required this.emoji,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String emoji;
  final int count;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Semantics(
      button: onTap != null,
      selected: selected,
      child: Material(
        color: Color.alphaBlend(
          colors.ink.withValues(alpha: selected ? .11 : .045),
          colors.canvas,
        ),
        elevation: 1,
        shadowColor: colors.ink.withValues(alpha: .10),
        surfaceTintColor: Colors.transparent,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('comment-reaction-$emoji'),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 30, minHeight: 24),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ReactionEmoji(emoji, size: 18),
                  if (count > 1) ...[
                    const SizedBox(width: 4),
                    Text(
                      '$count',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: colors.ink,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CommentMenuLayout extends SingleChildLayoutDelegate {
  const _CommentMenuLayout({required this.preferredY});

  final double preferredY;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) =>
      Offset(0, preferredY.clamp(0.0, size.height - childSize.height));

  @override
  bool shouldRelayout(_CommentMenuLayout oldDelegate) =>
      preferredY != oldDelegate.preferredY;
}

class _CommentMenuLabel extends StatelessWidget {
  const _CommentMenuLabel({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: 19),
      const SizedBox(width: 12),
      Flexible(child: Text(label)),
    ],
  );
}

class _CommentEditDialog extends StatefulWidget {
  const _CommentEditDialog({required this.text});

  final String text;

  @override
  State<_CommentEditDialog> createState() => _CommentEditDialogState();
}

class _CommentEditDialogState extends State<_CommentEditDialog> {
  late final _controller = TextEditingController(text: widget.text);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppDialog(
    title: Text(tr(context, 'Редактировать')),
    content: TextField(
      key: const Key('comment-edit-input'),
      controller: _controller,
      autofocus: true,
      minLines: 1,
      maxLines: 5,
      contextMenuBuilder: (_, editable) =>
          AdaptiveTextSelectionToolbar.editableText(
            editableTextState: editable,
          ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr(context, 'Отмена')),
      ),
      ValueListenableBuilder(
        valueListenable: _controller,
        builder: (context, value, _) => FilledButton(
          onPressed:
              value.text.trim().isEmpty ||
                  value.text.trim() == widget.text.trim()
              ? null
              : () => Navigator.pop(context, value.text),
          child: Text(tr(context, 'Сохранить')),
        ),
      ),
    ],
  );
}

class _History extends StatelessWidget {
  const _History({required this.entries});

  final List<TaskHistoryEntryModel> entries;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) return _EmptyText(tr(context, 'Нет записей истории.'));
    return Column(
      children: entries
          .map((entry) => _HistoryRow(entry: entry))
          .toList(growable: false),
    );
  }
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({required this.entry});

  final TaskHistoryEntryModel entry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppColors.accent.withValues(alpha: 0.09),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              LucideIcons.zap,
              size: AppIconSizes.standard,
              color: AppColors.accent,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text.rich(
                  TextSpan(
                    children: <InlineSpan>[
                      TextSpan(
                        text: '${entry.actorName ?? 'Пользователь'} ',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      TextSpan(text: _historyLabel(entry)),
                    ],
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  _dateTime(entry.createdAt),
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.of(context).muted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SoftChip extends StatelessWidget {
  const _SoftChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.accent.withValues(alpha: 0.085),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.accent,
            ),
          ),
        ],
      ),
    );
  }
}

class _LabelChip extends StatelessWidget {
  const _LabelChip({required this.label});

  final TaskLabelModel label;

  @override
  Widget build(BuildContext context) {
    final color = _parseColor(label.color);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.11),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        label.text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

class _Assignees extends StatelessWidget {
  const _Assignees({required this.assignees});

  final List<TaskAssigneeModel> assignees;

  @override
  Widget build(BuildContext context) {
    final visible = assignees.take(3).toList(growable: false);
    return Tooltip(
      message: assignees
          .map((user) => user.name.isEmpty ? 'Исполнитель' : user.name)
          .join('\n'),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 28 + (visible.length - 1) * 18,
            height: 28,
            child: Stack(
              children: <Widget>[
                for (var index = 0; index < visible.length; index++)
                  Positioned(
                    left: index * 18,
                    child: Container(
                      padding: const EdgeInsets.all(2),
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: Color(0xFFF5F5F4),
                      ),
                      child: UserAvatar(
                        size: 24,
                        userId: visible[index].userId,
                        name: visible[index].name,
                        avatarUrl: visible[index].avatarUrl,
                        backgroundColor: AppColors.accent.withValues(
                          alpha: 0.12,
                        ),
                        foregroundColor: AppColors.accent,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (assignees.length == 1) ...[
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                assignees.first.name.trim().isEmpty
                    ? tr(context, 'Исполнитель')
                    : assignees.first.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CountBadge extends StatelessWidget {
  const _CountBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        '$count',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: AppColors.of(context).muted,
        ),
      ),
    );
  }
}

class _EmptyText extends StatelessWidget {
  const _EmptyText(this.message);

  final String message;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Text(
        message,
        style: GoogleFonts.inter(
          fontSize: 13,
          fontStyle: FontStyle.italic,
          color: AppColors.of(context).muted,
        ),
      ),
    );
  }
}

class _InlineError extends StatelessWidget {
  const _InlineError({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.of(context).error.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        message,
        style: TextStyle(color: AppColors.of(context).error),
      ),
    );
  }
}

class _TimingEditor extends StatefulWidget {
  const _TimingEditor({required this.minutes});
  final int minutes;
  @override
  State<_TimingEditor> createState() => _TimingEditorState();
}

class _TimingEditorState extends State<_TimingEditor> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _hours;
  late final TextEditingController _minutes;
  @override
  void initState() {
    super.initState();
    _hours = TextEditingController(text: '${widget.minutes ~/ 60}');
    _minutes = TextEditingController(text: '${widget.minutes % 60}');
  }

  @override
  void dispose() {
    _minutes.dispose();
    _hours.dispose();
    super.dispose();
  }

  void _save() {
    if (_form.currentState!.validate()) {
      final hours = int.tryParse(_hours.text.trim()) ?? 0;
      final minutes = int.tryParse(_minutes.text.trim()) ?? 0;
      _close(hours * 60 + minutes);
    }
  }

  void _close(int minutes) {
    FocusScope.of(context).unfocus();
    Navigator.pop(context, minutes);
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        MediaQuery.viewInsetsOf(context).bottom + 24,
      ),
      child: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              tr(context, 'Тайминг задачи'),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: AppColors.of(context).canvas,
                border: Border.all(color: AppColors.of(context).border),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      key: const Key('task-timing-hours'),
                      controller: _hours,
                      autofocus: true,
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.next,
                      decoration: _fieldDecoration('ч'),
                      validator: _validateDuration,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: TextFormField(
                      key: const Key('task-timing-minutes'),
                      controller: _minutes,
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.done,
                      decoration: _fieldDecoration('мин'),
                      validator: _validateDuration,
                      onFieldSubmitted: (_) => _save(),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _save,
              child: Text(tr(context, 'Сохранить')),
            ),
            TextButton(
              onPressed: () => _close(0),
              child: Text(tr(context, 'Убрать тайминг')),
            ),
          ],
        ),
      ),
    ),
  );

  String? _validateDuration(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return null;
    final number = int.tryParse(text);
    return number == null || number < 0
        ? tr(context, 'Введите целое число от 0')
        : null;
  }

  InputDecoration _fieldDecoration(String unit) => InputDecoration(
    hintText: '0',
    suffixText: unit,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
  );
}

class _DetailsError extends StatelessWidget {
  const _DetailsError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              LucideIcons.circleAlert,
              color: AppColors.of(context).muted,
              size: AppIconSizes.standard,
            ),
            const SizedBox(height: 10),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 10),
            TextButton(
              onPressed: onRetry,
              child: Text(tr(context, 'Повторить')),
            ),
          ],
        ),
      ),
    );
  }
}

String _historyLabel(TaskHistoryEntryModel entry) {
  final change = entry.fromValue != null || entry.toValue != null
      ? ' (${entry.fromValue ?? '—'} → ${entry.toValue ?? '—'})'
      : '';
  return switch (entry.type) {
    'title_changed' => 'изменил(а) название$change',
    'priority_changed' => 'изменил(а) приоритет$change',
    'date_changed' => 'изменил(а) срок',
    'task_completed' => 'завершил(а) задачу',
    'task_reopened' => 'вернул(а) задачу в работу',
    'progress_changed' => 'изменил(а) прогресс$change',
    'description_changed' => 'изменил(а) описание',
    'label_added' => 'добавил(а) метку ${entry.subjectName ?? ''}',
    'label_removed' => 'удалил(а) метку ${entry.subjectName ?? ''}',
    'assignee_added' => 'добавил(а) исполнителя ${entry.subjectName ?? ''}',
    'assignee_removed' => 'удалил(а) исполнителя ${entry.subjectName ?? ''}',
    'epic_added' => 'добавил(а) эпик ${entry.subjectName ?? ''}',
    'epic_removed' => 'удалил(а) эпик ${entry.subjectName ?? ''}',
    'task_created' => 'создал(а) задачу',
    _ => 'обновил(а) задачу',
  };
}

String _commentTime(String value) {
  final parsed = DateTime.tryParse(value);
  if (parsed == null) return value;
  final local = parsed.toLocal();
  if (!DateUtils.isSameDay(local, DateTime.now())) return _dateTime(local);
  final hours = local.hour.toString().padLeft(2, '0');
  final minutes = local.minute.toString().padLeft(2, '0');
  return '$hours:$minutes';
}

String _dateTime(DateTime value) {
  final local = value.toLocal();
  final hours = local.hour.toString().padLeft(2, '0');
  final minutes = local.minute.toString().padLeft(2, '0');
  return '${formatRussianTaskDate(local)}, $hours:$minutes';
}

Color _parseColor(String value) => taskLabelColor(value);

class _TaskTitleEditor extends StatefulWidget {
  const _TaskTitleEditor({
    super.key,
    required this.title,
    required this.disabled,
    required this.onSave,
  });
  final String title;
  final bool disabled;
  final Future<bool> Function(String) onSave;

  @override
  State<_TaskTitleEditor> createState() => _TaskTitleEditorState();
}

class _TaskTitleEditorState extends State<_TaskTitleEditor> {
  final _controller = TextEditingController();
  bool _editing = false;
  bool _saving = false;
  String? _error;

  void startEditing() {
    if (widget.disabled || _editing) return;
    setState(() {
      _controller.text = widget.title;
      _controller.selection = TextSelection.collapsed(
        offset: _controller.text.length,
      );
      _error = null;
      _editing = true;
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || widget.disabled) return;
    final title = _controller.text.trim();
    if (title.isEmpty) {
      setState(() => _error = 'Введите название задачи');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final success = await widget.onSave(title);
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (success) {
        _editing = false;
        FocusScope.of(context).unfocus();
      } else {
        _error = 'Не удалось сохранить. Попробуйте ещё раз.';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final style = AppTypography.pageTitle(context)?.copyWith(
      fontSize: 21,
      fontWeight: FontWeight.w700,
      height: 1.26,
      color: Theme.of(context).colorScheme.onSurface,
    );
    if (!_editing) {
      return InkWell(
        key: const Key('task-title-edit'),
        borderRadius: BorderRadius.circular(8),
        onTap: widget.disabled ? null : startEditing,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              widget.title.trim().isEmpty
                  ? tr(context, 'Без названия')
                  : widget.title,
              style: style,
            ),
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          key: const Key('task-title-field'),
          controller: _controller,
          autofocus: true,
          enabled: !_saving && !widget.disabled,
          style: style,
          minLines: 1,
          maxLines: null,
          textInputAction: TextInputAction.done,
          textCapitalization: TextCapitalization.sentences,
          onSubmitted: (_) => _save(),
          decoration: InputDecoration(
            isDense: true,
            filled: false,
            contentPadding: const EdgeInsets.symmetric(vertical: 2),
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            disabledBorder: InputBorder.none,
            focusedBorder: const UnderlineInputBorder(
              borderSide: BorderSide(color: AppColors.accent),
            ),
            errorBorder: UnderlineInputBorder(
              borderSide: BorderSide(color: AppColors.of(context).error),
            ),
            focusedErrorBorder: UnderlineInputBorder(
              borderSide: BorderSide(color: AppColors.of(context).error),
            ),
            errorText: trn(context, _error),
            errorMaxLines: 3,
          ),
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            if (_saving)
              const Padding(
                padding: EdgeInsets.all(14),
                child: SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            else
              IconButton(
                key: const Key('task-title-save'),
                tooltip: tr(context, 'Сохранить'),
                onPressed: widget.disabled ? null : _save,
                icon: const Icon(
                  LucideIcons.check,
                  size: AppIconSizes.standard,
                  color: AppColors.accent,
                ),
              ),
            IconButton(
              key: const Key('task-title-cancel'),
              tooltip: tr(context, 'Отмена'),
              onPressed: _saving || widget.disabled
                  ? null
                  : () {
                      FocusScope.of(context).unfocus();
                      setState(() {
                        _editing = false;
                        _error = null;
                      });
                    },
              icon: Icon(
                LucideIcons.x,
                size: AppIconSizes.standard,
                color: AppColors.of(context).muted,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
