import '../../../core/auth/auth_session.dart';
import '../../projects/domain/entities/project_model.dart';
import 'package:jospar/core/localization/app_translations.dart';
import 'mention_activity_tile.dart';
import '../../../core/widgets/app_snack_bar.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:liquid_glass_ios_widgets/liquid_glass_ios_widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../core/di/service_locator.dart';
import '../../../core/theme/app_icon_sizes.dart';
import '../../../core/theme/app_theme.dart';
import '../../chat/domain/repositories/chat_repository.dart';
import '../data/activity_repository.dart';

class ActivityState extends Equatable {
  const ActivityState({this.items = const [], this.loading = true, this.error});
  final List<ActivityEntry> items;
  final bool loading;
  final String? error;
  @override
  List<Object?> get props => [items, loading, error];
}

class ActivityCubit extends Cubit<ActivityState> {
  ActivityCubit(this.repository, this.kind) : super(const ActivityState());
  final ActivityRepository repository;
  final ActivityKind kind;
  int _revision = 0;
  final _sessionGeneration = authSession.generation;
  final _opened = <(String?, String)>{};

  Future<void> markRead(ActivityEntry entry) async {
    if (kind != ActivityKind.notifications ||
        entry.isRead ||
        isClosed ||
        authSession.generation != _sessionGeneration) {
      return;
    }
    _opened.add((entry.workspaceId, entry.id));
    emit(
      ActivityState(
        loading: state.loading,
        error: state.error,
        items: _applyOpened(state.items),
      ),
    );
    try {
      await repository.markRead(entry);
    } catch (_) {
      if (isClosed) return;
      _opened.remove((entry.workspaceId, entry.id));
      emit(
        ActivityState(
          loading: state.loading,
          error: state.error,
          items: [
            for (final item in state.items)
              if (item.workspaceId == entry.workspaceId && item.id == entry.id)
                item.copyWith(isRead: false)
              else
                item,
          ],
        ),
      );
    }
  }

  List<ActivityEntry> _applyOpened(List<ActivityEntry> items) => [
    for (final item in items)
      if (_opened.contains((item.workspaceId, item.id)))
        item.copyWith(isRead: true)
      else
        item,
  ];

  Future<void> load({bool silent = false}) async {
    if (isClosed) return;
    final revision = ++_revision;
    if (!silent) emit(ActivityState(items: state.items));
    try {
      final items = await repository.load(kind);
      if (!isClosed && revision == _revision) {
        emit(ActivityState(items: _applyOpened(items), loading: false));
      }
    } catch (_) {
      if (!isClosed && revision == _revision) {
        emit(
          ActivityState(
            items: state.items,
            loading: false,
            error: 'Не удалось загрузить данные. Повторите попытку.',
          ),
        );
      }
    }
  }
}

class ActivityScreen extends StatelessWidget {
  const ActivityScreen({required this.kind, super.key});
  final ActivityKind kind;
  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) => ActivityCubit(sl<ActivityRepository>(), kind)..load(),
    child: _ActivityBody(kind: kind),
  );
}

class _ActivityBody extends StatefulWidget {
  const _ActivityBody({required this.kind});
  final ActivityKind kind;
  @override
  State<_ActivityBody> createState() => _ActivityBodyState();
}

class _ActivityBodyState extends State<_ActivityBody> {
  bool _leaving = false;
  bool _unreadOnly = false;
  bool _opening = false;
  ActivityKind get kind => widget.kind;

  void _back() {
    if (_leaving) return;
    _leaving = true;
    final router = GoRouter.of(context);
    if (router.canPop()) {
      router.pop();
    } else {
      router.go('/messenger');
    }
  }

  @override
  Widget build(
    BuildContext context,
  ) => BlocBuilder<ActivityCubit, ActivityState>(
    builder: (context, state) {
      final visible = _unreadOnly
          ? state.items.where((item) => !item.isRead).toList()
          : state.items;
      return Scaffold(
        backgroundColor: AppColors.of(context).canvas,
        appBar: AppBar(
          leading: BackButton(onPressed: _back),
          centerTitle: kind == ActivityKind.mentions ? false : null,
          titleTextStyle: kind == ActivityKind.mentions
              ? Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                )
              : null,
          bottom: kind == ActivityKind.notifications
              ? PreferredSize(
                  preferredSize: const Size.fromHeight(54),
                  child: _notificationTabs(context),
                )
              : null,
          title: Text(switch (kind) {
            ActivityKind.notifications => tr(context, 'Уведомления'),
            ActivityKind.mentions => tr(context, 'Упоминания и реакции'),
            ActivityKind.discussions => tr(context, 'Обсуждения'),
            ActivityKind.saved => tr(context, 'Сохранённое'),
          }),
        ),
        body: RefreshIndicator(
          onRefresh: context.read<ActivityCubit>().load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: kind == ActivityKind.notifications
                ? const EdgeInsets.only(bottom: 24)
                : const EdgeInsets.all(16),
            children: [
              if (state.loading) const LinearProgressIndicator(minHeight: 2),
              if (state.error != null)
                TextButton(
                  onPressed: context.read<ActivityCubit>().load,
                  child: Text(tr(context, state.error!)),
                ),
              if (!state.loading && state.error == null && visible.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 64, 24, 24),
                  child: Column(
                    children: [
                      Icon(
                        LucideIcons.bell,
                        size: 32,
                        color: AppColors.of(context).muted,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        kind == ActivityKind.notifications
                            ? tr(
                                context,
                                _unreadOnly
                                    ? 'Нет непрочитанных уведомлений'
                                    : 'Новых уведомлений пока нет',
                              )
                            : tr(context, 'Пока ничего нет'),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              if (kind == ActivityKind.notifications && visible.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
                  child: Text(
                    tr(context, 'Последние события'),
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.of(context).muted,
                    ),
                  ),
                ),
              for (final entry in visible)
                if (kind == ActivityKind.notifications)
                  _NotificationTile(
                    entry: entry,
                    onTap: () => _open(context, entry),
                    onReply: entry.taskId != null || entry.threadId != null
                        ? () => _open(context, entry, reply: true)
                        : null,
                    onWorkspace:
                        entry.workspaceName != null && entry.workspaceId != null
                        ? () => context.push(
                            '/manage/workspaces/${Uri.encodeComponent(entry.workspaceId!)}',
                          )
                        : null,
                    onProject:
                        entry.projectName != null && entry.projectId != null
                        ? () => context.push(
                            '/activity/project/${Uri.encodeComponent(entry.projectId!)}',
                            extra: ProjectModel(
                              id: entry.projectId!,
                              name: entry.projectName!,
                              workspaceId: entry.workspaceId ?? '',
                              code: '',
                              start: null,
                              end: null,
                            ),
                          )
                        : null,
                  )
                else if (kind == ActivityKind.mentions)
                  MentionActivityTile(
                    entry: entry,
                    onTap: () => _open(context, entry),
                  )
                else
                  ListTile(
                    leading: Icon(
                      kind == ActivityKind.saved
                          ? LucideIcons.bookmark
                          : LucideIcons.messageSquare,
                      size: AppIconSizes.standard,
                    ),
                    title: Text(
                      entry.title.isEmpty
                          ? (entry.taskId == null ? 'Сообщение' : 'Задача')
                          : entry.title,
                    ),
                    subtitle: Text(
                      entry.text.isEmpty ? tr(context, 'Вложение') : entry.text,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () => _open(context, entry),
                  ),
            ],
          ),
        ),
      );
    },
  );
  Widget _notificationTabs(BuildContext context) {
    final labels = [tr(context, 'Все'), tr(context, 'Непрочитанные')];
    final native =
        defaultTargetPlatform == TargetPlatform.iOS &&
        !MediaQuery.highContrastOf(context) &&
        MediaQuery.textScalerOf(context).scale(13) <= 16;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
      child: SizedBox(
        width: double.infinity,
        child: native
            ? LiquidGlassSegmentedControl(
                expand: true,
                segments: [
                  for (final label in labels) LiquidGlassSegment(label: label),
                ],
                selectedIndex: _unreadOnly ? 1 : 0,
                onChanged: (index) => setState(() => _unreadOnly = index == 1),
              )
            : SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(value: false, label: Text(labels[0])),
                  ButtonSegment(value: true, label: Text(labels[1])),
                ],
                selected: {_unreadOnly},
                onSelectionChanged: (value) =>
                    setState(() => _unreadOnly = value.single),
              ),
      ),
    );
  }

  Future<void> _open(
    BuildContext context,
    ActivityEntry entry, {
    bool reply = false,
  }) async {
    if (_opening) return;
    _opening = true;
    try {
      await _openEntry(context, entry, reply: reply);
    } finally {
      _opening = false;
    }
  }

  Future<void> _openEntry(
    BuildContext context,
    ActivityEntry entry, {
    required bool reply,
  }) async {
    final cubit = context.read<ActivityCubit>();
    if (kind == ActivityKind.notifications) await cubit.markRead(entry);
    if (!context.mounted) return;
    if (entry.taskId != null) {
      await context.push(
        Uri(
          pathSegments: ['', 'tasks', entry.taskId!],
          queryParameters: reply ? {'reply': '1'} : null,
        ).toString(),
      );
      if (kind == ActivityKind.notifications) await cubit.load(silent: true);
      return;
    }
    if (entry.threadId == null) return;
    try {
      final repository = sl<ChatRepository>();
      final workspaceId = entry.workspaceId;
      final chats = repository is WorkspaceChatLookup && workspaceId != null
          ? await (repository as WorkspaceChatLookup).getWorkspaceConversations(
              workspaceId,
            )
          : await repository.getConversations();
      final matches = chats.where(
        (chat) => chat.threadId == entry.threadId || chat.id == entry.threadId,
      );
      if (!context.mounted) return;
      if (matches.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          appSnackBar(
            context: context,
            tone: AppSnackBarTone.info,
            content: Text(tr(context, 'Обсуждение больше недоступно.')),
          ),
        );
        return;
      }
      final chat = matches.first;
      await context.push(
        Uri(
          pathSegments: ['', 'messenger', chat.id],
          queryParameters: {
            'workspaceId': ?workspaceId,
            'messageId': ?entry.messageId,
            if (reply) 'reply': '1',
          },
        ).toString(),
        extra: chat,
      );
      if (kind == ActivityKind.notifications) await cubit.load(silent: true);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          appSnackBar(
            context: context,
            tone: AppSnackBarTone.error,
            content: Text(tr(context, 'Не удалось открыть обсуждение.')),
          ),
        );
      }
    }
  }
}

class _NotificationTile extends StatelessWidget {
  const _NotificationTile({
    required this.entry,
    required this.onTap,
    required this.onReply,
    required this.onProject,
    required this.onWorkspace,
  });
  final ActivityEntry entry;
  final VoidCallback onTap;
  final VoidCallback? onReply, onProject, onWorkspace;

  @override
  Widget build(BuildContext context) {
    final reaction = entry.id.startsWith('reaction:');
    final mention = entry.id.startsWith('mention:');
    final parts = entry.title.split(' · ');
    final hasEmoji = parts.first.runes.any(
      (rune) => rune >= 0x1F000 || (rune >= 0x2600 && rune <= 0x27BF),
    );
    final emoji = reaction && parts.length > 1 && hasEmoji ? parts.first : null;
    final author = emoji == null ? entry.title : parts.skip(1).join(' · ');
    final label = reaction
        ? 'Реакция на сообщение'
        : mention
        ? 'Упомянули вас'
        : 'Новое сообщение';
    final date = entry.createdAt?.toLocal();
    final now = DateTime.now();
    final sameDay =
        date != null &&
        date.year == now.year &&
        date.month == now.month &&
        date.day == now.day;
    String two(int value) => value.toString().padLeft(2, '0');
    final time = date == null
        ? null
        : sameDay
        ? '${two(date.hour)}:${two(date.minute)}'
        : '${two(date.day)}.${two(date.month)}.${date.year}';
    final preview = entry.text.replaceAllMapped(
      RegExp(r'@\[([^\]\r\n]+)\]'),
      (match) => '@${match[1]}',
    );
    final canOpen = entry.taskId != null || entry.threadId != null;
    final colors = AppColors.of(context);
    return Material(
      color: entry.isRead ? colors.canvas : colors.quietSurface,
      child: InkWell(
        onTap: canOpen || !entry.isRead ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(color: AppColors.of(context).border),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 32,
                  height: 32,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: colors.accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: emoji != null
                      ? ExcludeSemantics(
                          child: Text(
                            emoji,
                            style: const TextStyle(fontSize: 22),
                          ),
                        )
                      : Icon(
                          mention
                              ? LucideIcons.atSign
                              : LucideIcons.messageSquare,
                          size: 17,
                          color: colors.accent,
                        ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 2,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            tr(context, label),
                            style: TextStyle(
                              fontSize: 11,
                              color: AppColors.of(context).muted,
                            ),
                          ),
                          Text(
                            tr(
                              context,
                              entry.isRead ? 'Прочитано' : 'Непрочитано',
                            ),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: entry.isRead
                                  ? FontWeight.normal
                                  : FontWeight.w600,
                              color: entry.isRead
                                  ? colors.muted
                                  : colors.accent,
                            ),
                          ),
                          if (time != null)
                            Text(
                              time,
                              style: TextStyle(
                                fontSize: 11,
                                color: AppColors.of(context).muted,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        author.isEmpty ? tr(context, 'Сообщение') : author,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: AppColors.of(context).ink,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        preview.isEmpty ? tr(context, 'Вложение') : preview,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.4,
                          color: AppColors.of(context).muted,
                        ),
                      ),
                      if (onWorkspace != null ||
                          onProject != null ||
                          onReply != null)
                        Wrap(
                          spacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (onWorkspace != null)
                              _NotificationAction(
                                icon: LucideIcons.building2,
                                label: entry.workspaceName!,
                                onTap: onWorkspace!,
                              ),
                            if (onProject != null)
                              _NotificationAction(
                                icon: LucideIcons.folder,
                                label: entry.projectName!,
                                onTap: onProject!,
                              ),
                            if (onReply != null)
                              _NotificationAction(
                                icon: LucideIcons.reply,
                                label: tr(context, 'Ответить'),
                                onTap: onReply!,
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
                if (canOpen) ...[
                  const SizedBox(width: 8),
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Icon(
                      LucideIcons.chevronRight,
                      size: 16,
                      color: AppColors.of(context).muted,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NotificationAction extends StatelessWidget {
  const _NotificationAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return TextButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 14),
      label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      style: TextButton.styleFrom(
        foregroundColor: colors.accent,
        backgroundColor: colors.accent.withValues(alpha: .09),
        minimumSize: const Size(0, 28),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    );
  }
}
