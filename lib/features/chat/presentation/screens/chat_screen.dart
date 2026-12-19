import '../../domain/repositories/chat_repository.dart';
import 'package:jospar/core/localization/app_translations.dart';
import 'dart:math' as math;
import '../messenger_list_strings.dart';
import '../widgets/channel_avatar.dart';
import '../widgets/messenger_calls_tab.dart';
import '../../domain/repositories/channel_image_repository.dart';
import '../../../../core/widgets/app_snack_bar.dart';
import '../widgets/conversation_menu.dart';
import '../widgets/messenger_refresh_lifecycle.dart';
import '../../../../core/widgets/app_collapsible_group_header.dart';
import '../../../../core/widgets/app_form_surface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/user_avatar.dart';
import '../../data/models/chat_conversation_model.dart';
import '../../data/models/chat_message_model.dart';
import '../cubit/chat_cubit.dart';
import '../../../dashboard/presentation/widgets/dashboard_app_bar.dart';
import '../../../workspaces/domain/entities/workspace_model.dart';
import '../../../workspaces/presentation/cubit/workspace_cubit.dart';
import '../../../workspaces/presentation/cubit/workspace_state.dart';

enum _ChatFolder { all, participants, calls }

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen>
    with MessengerRefreshLifecycle<ChatScreen> {
  late ChatCubit _refreshCubit;
  @override
  String get messengerRefreshPath => '/messenger';
  @override
  void setMessengerRefresh(bool active) => _refreshCubit.setAutoRefresh(active);
  @override
  void invalidateMessenger() => _refreshCubit.invalidate();
  @override
  void initState() {
    super.initState();
    _refreshCubit = context.read<ChatCubit>();
  }

  final _pages = PageController();
  _ChatFolder _folder = _ChatFolder.all;
  bool _archiveExpanded = false;
  bool _channelsExpanded = true;
  final Set<String> _expandedChannels = {};
  final Set<String?> _collapsedWorkspaces = {};
  bool _peopleExpanded = true;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final strings = MessengerListStrings.of(context);
    final workspaceState = context.watch<WorkspaceCubit?>()?.state;
    final selectedWorkspaceIds = workspaceState is WorkspaceLoaded
        ? workspaceState.effectiveSelectedIds
        : const <String>{};
    final groupChannels = selectedWorkspaceIds.length > 1;
    final workspaceNames = <String, String>{
      if (workspaceState is WorkspaceLoaded && groupChannels)
        for (final workspace in workspaceState.workspaces)
          if (selectedWorkspaceIds.contains(workspace.id))
            workspace.id: workspace.name,
    };
    return Scaffold(
      backgroundColor: colors.surface,
      appBar: const DashboardAppBar(),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Container(
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: colors.outlineVariant.withValues(alpha: .4),
                  ),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final folder in _ChatFolder.values)
                            Semantics(
                              selected: _folder == folder,
                              button: true,
                              child: InkWell(
                                key: ValueKey(
                                  'messenger-folder-${folder.name}',
                                ),
                                onTap: () => _pages.jumpToPage(folder.index),
                                child: Container(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    12,
                                    16,
                                    11,
                                  ),
                                  decoration: BoxDecoration(
                                    border: Border(
                                      bottom: BorderSide(
                                        width: 3,
                                        color: _folder == folder
                                            ? AppColors.accent
                                            : Colors.transparent,
                                      ),
                                    ),
                                  ),
                                  child: Text(
                                    strings.folder(folder.name),
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: _folder == folder
                                          ? AppColors.accent
                                          : colors.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: PageView.builder(
                key: const Key('messenger-pages'),
                controller: _pages,
                itemCount: _ChatFolder.values.length,
                onPageChanged: (index) =>
                    setState(() => _folder = _ChatFolder.values[index]),
                itemBuilder: (context, index) {
                  final folder = _ChatFolder.values[index];
                  return BlocBuilder<ChatCubit, ChatState>(
                    builder: (context, state) {
                      if (state is ChatLoading) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      if (state is ChatFailure) {
                        return _LoadError(
                          message: state.message,
                          onRetry: context.read<ChatCubit>().load,
                        );
                      }
                      final conversations = (state as ChatLoaded).conversations;
                      if (folder == _ChatFolder.calls) {
                        return MessengerCallsTab(
                          repository: context.read<ChatCubit>().repository,
                          conversations: conversations,
                          query: '',
                          onOpen: _openConversation,
                        );
                      }
                      if (folder == _ChatFolder.participants) {
                        final participants = conversations
                            .where((item) => !item.isChannel)
                            .toList();
                        return RefreshIndicator(
                          onRefresh: () =>
                              context.read<ChatCubit>().load(silent: true),
                          child: ListView(
                            key: const Key('messenger-participants'),
                            physics: const AlwaysScrollableScrollPhysics(),
                            children: [
                              if (participants.isEmpty)
                                Padding(
                                  padding: const EdgeInsets.all(20),
                                  child: Text(
                                    tr(
                                      context,
                                      'В этом workspace пока нет доступных коллег.',
                                    ),
                                  ),
                                ),
                              for (final person in participants)
                                ListTile(
                                  key: ValueKey(
                                    'messenger-participant-${person.id}',
                                  ),
                                  leading: _Avatar(person),
                                  title: Text(person.title),
                                  subtitle: Text(tr(context, 'Начать диалог')),
                                  onTap: () => _openConversation(person),
                                ),
                            ],
                          ),
                        );
                      }
                      final allChannels = conversations
                          .where((item) => item.isChannel)
                          .toList();
                      final channelsById = {
                        for (final channel in allChannels) channel.id: channel,
                      };
                      final channelGroups =
                          <String?, List<ChatConversationModel>>{
                            if (groupChannels)
                              for (final id in workspaceNames.keys) id: [],
                          };
                      for (final channel in allChannels) {
                        final workspaceId = _channelWorkspace(
                          channel,
                          channelsById,
                        );
                        if (workspaceId != null &&
                            selectedWorkspaceIds.isNotEmpty &&
                            !selectedWorkspaceIds.contains(workspaceId)) {
                          continue;
                        }
                        final groupId = groupChannels ? workspaceId : null;
                        channelGroups
                            .putIfAbsent(groupId, () => [])
                            .add(
                              workspaceId != channel.workspaceId
                                  ? channel.copyWith(workspaceId: workspaceId)
                                  : channel,
                            );
                      }
                      final channelCount = channelGroups.values.fold(
                        0,
                        (count, channels) => count + channels.length,
                      );
                      final people = conversations
                          .where((item) => !item.isChannel && (item.hasThread))
                          .toList();
                      final titles = {
                        for (final item in conversations) item.id: item.title,
                      };
                      return RefreshIndicator(
                        onRefresh: () =>
                            context.read<ChatCubit>().load(silent: true),
                        child: CustomScrollView(
                          key: const Key('messenger-list'),
                          physics: const AlwaysScrollableScrollPhysics(),
                          slivers: [
                            if (channelCount == 0 &&
                                people.isEmpty &&
                                state.archived.isEmpty)
                              SliverToBoxAdapter(
                                child: _NoResults(isSearch: false),
                              ),
                            for (final isChannel in [true, false])
                              if (isChannel
                                  ? channelCount > 0
                                  : people.isNotEmpty) ...[
                                SliverToBoxAdapter(
                                  child: _ConversationGroupHeader(
                                    key: ValueKey(
                                      'messenger-section-${isChannel ? 'channels' : 'people'}',
                                    ),
                                    title: isChannel
                                        ? strings.folder('channels')
                                        : strings.personalMessages,
                                    count: isChannel
                                        ? channelCount
                                        : people.length,
                                    expanded: (isChannel
                                        ? _channelsExpanded
                                        : _peopleExpanded),
                                    onToggle: () => setState(() {
                                      if (isChannel) {
                                        _channelsExpanded = !_channelsExpanded;
                                      } else {
                                        _peopleExpanded = !_peopleExpanded;
                                      }
                                    }),
                                    onAdd: () => isChannel
                                        ? _showCreateChannel(
                                            conversations
                                                .where((e) => e.isChannel)
                                                .toList(),
                                          )
                                        : _showPeople(
                                            conversations
                                                .where((e) => !e.isChannel)
                                                .toList(),
                                          ),
                                    addLabel: isChannel
                                        ? strings.addChannel
                                        : strings.addPerson,
                                  ),
                                ),
                                if (isChannel && _channelsExpanded)
                                  for (final group in channelGroups.entries)
                                    if (group.value.isNotEmpty) ...[
                                      if (groupChannels)
                                        SliverToBoxAdapter(
                                          child: _ConversationGroupHeader(
                                            key: ValueKey(
                                              'messenger-workspace-${group.key}',
                                            ),
                                            title:
                                                workspaceNames[group.key]
                                                        ?.trim()
                                                        .isNotEmpty ==
                                                    true
                                                ? workspaceNames[group.key]!
                                                : tr(context, 'Другие каналы'),
                                            count: group.value.length,
                                            expanded: !_collapsedWorkspaces
                                                .contains(group.key),
                                            nested: true,
                                            onToggle: () => setState(() {
                                              if (!_collapsedWorkspaces.add(
                                                group.key,
                                              )) {
                                                _collapsedWorkspaces.remove(
                                                  group.key,
                                                );
                                              }
                                            }),
                                          ),
                                        ),
                                      if (!groupChannels ||
                                          !_collapsedWorkspaces.contains(
                                            group.key,
                                          ))
                                        _conversationRows(
                                          _orderedChannels(group.value),
                                          channelsById: {
                                            for (final item in group.value)
                                              item.id: item,
                                          },
                                          showChannelPrefix: groupChannels,
                                        ),
                                    ],
                                if (!isChannel && _peopleExpanded)
                                  _conversationRows(people),
                              ],
                            if (context.read<ChatCubit>().repository
                                is ChannelArchiveRepository) ...[
                              SliverToBoxAdapter(
                                child: _ConversationGroupHeader(
                                  key: const Key('messenger-section-archive'),
                                  title: tr(context, 'Архив'),
                                  count: state.archived.length,
                                  expanded: _archiveExpanded,
                                  onToggle: () => setState(
                                    () => _archiveExpanded = !_archiveExpanded,
                                  ),
                                ),
                              ),
                              if (_archiveExpanded) ...[
                                if (state.archiveError != null ||
                                    state.archived.isEmpty)
                                  SliverToBoxAdapter(
                                    child: ListTile(
                                      title: Text(
                                        tr(
                                          context,
                                          state.archiveError ??
                                              'В архиве пока нет каналов.',
                                        ),
                                      ),
                                    ),
                                  ),
                                SliverList.builder(
                                  itemCount: state.archived.length,
                                  itemBuilder: (context, index) {
                                    final item = state.archived[index];
                                    return _Conversation(
                                      item: item,
                                      isChannel: true,
                                      workspaceName:
                                          workspaceNames[item.workspaceId],
                                      onTap: () => _openConversation(item),
                                      parentTitle:
                                          titles[item.parentId] ??
                                          state.archived
                                              .where(
                                                (parent) =>
                                                    parent.id == item.parentId,
                                              )
                                              .firstOrNull
                                              ?.title,
                                      parentArchived: state.archived.any(
                                        (parent) => parent.id == item.parentId,
                                      ),
                                    );
                                  },
                                ),
                              ],
                            ],
                            const SliverToBoxAdapter(
                              child: SizedBox(height: 88),
                            ),
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _conversationRows(
    List<ChatConversationModel> items, {
    Map<String, ChatConversationModel> channelsById = const {},
    bool showChannelPrefix = false,
  }) {
    final color = Theme.of(
      context,
    ).colorScheme.outlineVariant.withValues(alpha: .4);
    final parentsWithChildren = channelsById.values
        .map((item) => item.parentId)
        .toSet();
    return SliverList.builder(
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        final next = index + 1 < items.length ? items[index + 1] : null;
        final parent = channelsById[item.parentId];
        final depth = _channelDepth(item, channelsById);
        return Column(
          children: [
            _Conversation(
              item: item,
              isChannel: item.isChannel,
              showChannelPrefix: showChannelPrefix,
              depth: depth,
              hasChildren: parentsWithChildren.contains(item.id),
              childrenExpanded: _expandedChannels.contains(item.id),
              onToggleChildren: () => setState(() {
                if (!_expandedChannels.add(item.id)) {
                  _expandedChannels.remove(item.id);
                }
              }),
              continuesBranch:
                  item.isChannel &&
                  next != null &&
                  next.parentId == item.parentId,
              parentTitle: parent?.title,
              onTap: () => _openConversation(item),
            ),
            if (next != null && next.parentId != item.id)
              Divider(
                height: 1,
                thickness: .5,
                indent: 82 + depth * 36,
                color: color,
              ),
          ],
        );
      },
    );
  }

  String? _channelWorkspace(
    ChatConversationModel item,
    Map<String, ChatConversationModel> channels,
  ) {
    final visited = <String>{};
    ChatConversationModel? current = item;
    while (current != null && visited.add(current.id)) {
      final id = current.workspaceId;
      if (id != null && id.isNotEmpty) return id;
      current = channels[current.parentId];
    }
    return null;
  }

  void _openConversation(ChatConversationModel item) {
    final uri = Uri(path: '/messenger/${Uri.encodeComponent(item.id)}');
    context.push(uri.toString(), extra: item);
  }

  int _channelDepth(
    ChatConversationModel item,
    Map<String, ChatConversationModel> channels,
  ) {
    final visited = <String>{item.id};
    var parent = channels[item.parentId];
    var depth = 0;
    while (parent != null && depth < 2 && visited.add(parent.id)) {
      depth++;
      parent = channels[parent.parentId];
    }
    return depth;
  }

  List<ChatConversationModel> _orderedChannels(
    List<ChatConversationModel> channels,
  ) {
    final byParent = <String?, List<ChatConversationModel>>{};
    for (final channel in channels) {
      byParent.putIfAbsent(channel.parentId, () => []).add(channel);
    }
    final result = <ChatConversationModel>[];
    final visited = <String>{};
    final ids = channels.map((item) => item.id).toSet();
    void append(ChatConversationModel item, bool visible) {
      if (!visited.add(item.id)) return;
      if (visible) result.add(item);
      final showChildren = visible && _expandedChannels.contains(item.id);
      for (final child in byParent[item.id] ?? <ChatConversationModel>[]) {
        append(child, showChildren);
      }
    }

    for (final item in channels) {
      if (item.parentId == null || !ids.contains(item.parentId)) {
        append(item, true);
      }
    }
    // Retain accessible entries even if the server sends a cyclic hierarchy.
    for (final item in channels) {
      if (!visited.contains(item.id)) append(item, true);
    }
    return result;
  }

  Future<void> _showCreateChannel(List<ChatConversationModel> channels) async {
    final cubit = context.read<ChatCubit>();
    final workspaceState = context.read<WorkspaceCubit?>()?.state;
    final workspaces = [
      if (workspaceState is WorkspaceLoaded)
        for (final workspace in workspaceState.workspaces)
          if (workspaceState.effectiveSelectedIds.contains(workspace.id))
            workspace,
    ];
    final channelsById = {for (final channel in channels) channel.id: channel};
    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      useSafeArea: true,
      builder: (_) => _CreateChannelSheet(
        channels: [
          for (final channel in channels)
            channel.copyWith(
              workspaceId: _channelWorkspace(channel, channelsById),
            ),
        ],
        workspaces: workspaces,
        cubit: cubit,
      ),
    );
    if (created == true && mounted) {
      _pages.jumpToPage(_ChatFolder.all.index);
    }
  }

  Future<void> _showPeople(List<ChatConversationModel> people) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
              child: Text(
                tr(context, 'Начать диалог'),
                style: GoogleFonts.inter(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ),
            if (people.isEmpty)
              Padding(
                padding: EdgeInsets.all(20),
                child: Text(
                  tr(context, 'В этом workspace пока нет доступных коллег.'),
                ),
              )
            else
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: people.length,
                  itemBuilder: (context, index) {
                    final person = people[index];
                    return ListTile(
                      leading: _Avatar(person),
                      title: Text(person.title),
                      onTap: () {
                        Navigator.pop(sheetContext);
                        _openConversation(person);
                      },
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ConversationGroupHeader extends StatelessWidget {
  const _ConversationGroupHeader({
    super.key,
    required this.title,
    required this.count,
    required this.expanded,
    required this.onToggle,
    this.onAdd,
    this.addLabel,
    this.nested = false,
  });
  final String title;
  final String? addLabel;
  final int count;
  final bool expanded;
  final bool nested;
  final VoidCallback onToggle;
  final VoidCallback? onAdd;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    if (nested) {
      return Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 4),
        child: AppCollapsibleGroupHeader(
          title: title,
          count: count,
          expanded: expanded,
          onToggle: onToggle,
        ),
      );
    }
    return Material(
      color: colors.onSurface.withValues(alpha: .025),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              button: true,
              expanded: expanded,
              child: InkWell(
                onTap: onToggle,
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(16, 13, 8, 13),
                  child: Row(
                    children: [
                      Icon(
                        expanded
                            ? LucideIcons.chevronDown
                            : LucideIcons.chevronRight,
                        size: 16,
                        color: colors.onSurfaceVariant,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          title,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '$count',
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.onSurfaceVariant.withValues(alpha: .7),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (onAdd != null)
            IconButton(
              tooltip: addLabel,
              onPressed: onAdd,
              icon: Icon(
                LucideIcons.plus,
                size: 19,
                color: colors.onSurfaceVariant,
              ),
            ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }
}

class _Conversation extends StatelessWidget {
  const _Conversation({
    required this.item,
    required this.isChannel,
    required this.onTap,
    this.parentTitle,
    this.workspaceName,
    this.showChannelPrefix = false,
    this.parentArchived = false,
    this.depth = 0,
    this.hasChildren = false,
    this.childrenExpanded = false,
    this.onToggleChildren,
    this.continuesBranch = false,
  });
  final bool parentArchived;
  final ChatConversationModel item;
  final bool isChannel;
  final VoidCallback onTap;
  final String? parentTitle;
  final String? workspaceName;
  final bool showChannelPrefix;
  final int depth;
  final bool hasChildren, continuesBranch, childrenExpanded;
  final VoidCallback? onToggleChildren;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final strings = MessengerListStrings.of(context);
    final lastMessage = item.lastMessage;
    final isForwarded =
        lastMessage?.kind == ChatMessageKind.text &&
        lastMessage!.text.startsWith('↪ ');
    final previewMessage = isForwarded
        ? lastMessage.copyWith(text: lastMessage.text.substring(2).trimLeft())
        : lastMessage;
    final subtitleText = previewMessage != null
        ? strings.preview(previewMessage, isChannel: isChannel)
        : isChannel
        ? (parentTitle == null
              ? strings.channel
              : '${strings.subchannel} · $parentTitle')
        : item.isOnline
        ? strings.online
        : strings.personal;
    final row = ListTile(
      onTap: onTap,
      minTileHeight: depth > 0 ? 74 : 78,
      minVerticalPadding: 12,
      horizontalTitleGap: 12,
      contentPadding: EdgeInsets.only(left: 16 + depth * 36, right: 8),
      leading: isChannel
          ? ChannelAvatar(
              channelId: item.id,
              size: 54,
              imageUrl: item.imageUrl,
              repository:
                  context.read<ChatCubit>().repository is ChannelImageRepository
                  ? context.read<ChatCubit>().repository
                        as ChannelImageRepository
                  : null,
            )
          : _Avatar(item),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            showChannelPrefix && !item.title.startsWith('#')
                ? '#${item.title}'
                : item.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: colors.onSurface,
            ),
          ),
          if (isChannel && workspaceName != null && workspaceName!.isNotEmpty)
            Text(
              workspaceName!,
              key: ValueKey('channel-workspace-${item.id}'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                height: 1.35,
                color: colors.onSurfaceVariant,
              ),
            ),
        ],
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Row(
          children: [
            if (isForwarded) ...[
              ExcludeSemantics(
                child: Icon(
                  LucideIcons.forward,
                  key: ValueKey('forwarded-preview-${item.id}'),
                  size: 15,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 5),
            ],
            Expanded(
              child: Text(
                subtitleText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.3,
                  color: item.lastMessage == null && !isChannel && item.isOnline
                      ? AppColors.accent
                      : colors.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (item.unreadCount > 0) _Badge(item.unreadCount),
          if (hasChildren)
            Semantics(
              expanded: childrenExpanded,
              child: IconButton(
                key: ValueKey('channel-expand-${item.id}'),
                tooltip: tr(
                  context,
                  childrenExpanded ? 'Скрыть подканалы' : 'Показать подканалы',
                ),
                onPressed: onToggleChildren,
                icon: Icon(
                  childrenExpanded
                      ? LucideIcons.chevronDown
                      : LucideIcons.chevronRight,
                  size: 18,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
          ConversationMenuButton(
            key: ValueKey('conversation-menu-${item.id}'),
            parentArchived: parentArchived,
            conversation: item,
            repository: context.read<ChatCubit>().repository,
            chats: context.read<ChatCubit>().state is ChatLoaded
                ? (context.read<ChatCubit>().state as ChatLoaded).conversations
                : [],
            onOpen: onTap,
            onChanged: () => context.read<ChatCubit>().load(silent: true),
          ),
        ],
      ),
    );
    return Material(
      key: ValueKey('messenger-channel-row-${item.id}'),
      color: depth > 0
          ? AppColors.accent.withValues(
              alpha: Theme.of(context).brightness == Brightness.dark
                  ? .055
                  : .025,
            )
          : Colors.transparent,
      child: CustomPaint(
        painter: _ChannelBranchPainter(
          depth: depth,
          hasChildren: hasChildren && childrenExpanded,
          continuesBranch: continuesBranch,
          color: colors.outlineVariant.withValues(alpha: .85),
        ),
        child: row,
      ),
    );
  }
}

class _ChannelBranchPainter extends CustomPainter {
  const _ChannelBranchPainter({
    required this.depth,
    required this.hasChildren,
    required this.continuesBranch,
    required this.color,
  });
  final int depth;
  final bool hasChildren, continuesBranch;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.25
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    if (depth > 0) {
      final rail = 43.0 + (depth - 1) * 36;
      final center = size.height / 2;
      final avatarStart = 16.0 + depth * 36;
      final path = Path()
        ..moveTo(rail, 0)
        ..lineTo(rail, center - 6)
        ..quadraticBezierTo(rail, center, rail + 6, center)
        ..lineTo(avatarStart - 3, center);
      canvas.drawPath(path, paint);
      if (continuesBranch) {
        canvas.drawLine(
          Offset(rail, math.max(0, center - 6)),
          Offset(rail, size.height),
          paint,
        );
      }
    }
    if (hasChildren) {
      final center = 43.0 + depth * 36;
      canvas.drawLine(
        Offset(center, size.height / 2 + 28),
        Offset(center, size.height),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_ChannelBranchPainter old) =>
      old.depth != depth ||
      old.hasChildren != hasChildren ||
      old.continuesBranch != continuesBranch ||
      old.color != color;
}

class _Avatar extends StatelessWidget {
  const _Avatar(this.item);
  final ChatConversationModel item;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        UserAvatar(
          size: 54,
          userId: item.id,
          name: item.title,
          avatarUrl: item.avatarUrl,
        ),
        if (item.isOnline)
          Positioned(
            right: -2,
            bottom: -2,
            child: Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                color: const Color(0xFF2BAC76),
                shape: BoxShape.circle,
                border: Border.all(
                  color: Theme.of(context).colorScheme.surface,
                  width: 2,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.count);
  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 22),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      height: 22,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppColors.accent,
        borderRadius: BorderRadius.circular(11),
      ),
      child: Text(
        count > 999 ? '999+' : '$count',
        style: GoogleFonts.inter(
          color: Colors.white,
          fontSize: 10,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _NoResults extends StatelessWidget {
  const _NoResults({required this.isSearch});
  final bool isSearch;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isSearch ? LucideIcons.searchX : LucideIcons.messagesSquare,
              size: 34,
              color: const Color(0xFF887A89),
            ),
            const SizedBox(height: 15),
            Text(
              isSearch
                  ? tr(context, 'Ничего не найдено')
                  : tr(context, 'Чатов пока нет'),
              style: GoogleFonts.inter(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              isSearch
                  ? tr(context, 'Попробуйте другое имя или название канала.')
                  : tr(
                      context,
                      'Каналы и коллеги вашего workspace появятся здесь.',
                    ),
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                fontSize: 13,
                height: 1.45,
                color: AppColors.of(context).muted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.message, required this.onRetry});
  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              LucideIcons.wifiOff,
              size: 34,
              color: AppColors.of(context).muted,
            ),
            const SizedBox(height: 14),
            Text(
              message,
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                color: Theme.of(context).colorScheme.onSurface,
                fontSize: 14,
              ),
            ),
            const SizedBox(height: 14),
            FilledButton.tonal(
              onPressed: onRetry,
              child: Text(tr(context, 'Повторить')),
            ),
          ],
        ),
      ),
    );
  }
}

class _CreateChannelSheet extends StatefulWidget {
  const _CreateChannelSheet({
    required this.channels,
    required this.workspaces,
    required this.cubit,
  });
  final List<WorkspaceModel> workspaces;
  final List<ChatConversationModel> channels;
  final ChatCubit cubit;
  @override
  State<_CreateChannelSheet> createState() => _CreateChannelSheetState();
}

class _CreateChannelSheetState extends State<_CreateChannelSheet> {
  final _controller = TextEditingController();
  late String? _workspaceId = widget.workspaces.length == 1
      ? widget.workspaces.single.id
      : null;
  String? _parentId;
  bool _saving = false;
  bool get _needsWorkspace =>
      widget.workspaces.length > 1 && _workspaceId == null;

  List<ChatConversationModel> get _parents => widget.channels
      .where((channel) {
        if (channel.parentId != null) return false;
        if (widget.workspaces.isEmpty) return true;
        return channel.workspaceId == _workspaceId && !_needsWorkspace ||
            widget.workspaces.length == 1 && channel.workspaceId == null;
      })
      .toList(growable: false);
  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving || _needsWorkspace) return;
    setState(() => _saving = true);
    final success = await widget.cubit.createChannel(
      _controller.text,
      parentId: _parentId,
      workspaceId: _workspaceId,
    );
    if (!mounted) return;
    if (success) {
      Navigator.pop(context, true);
    } else {
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        appSnackBar(
          context: context,
          tone: AppSnackBarTone.error,
          content: Text(tr(context, 'Введите название или повторите попытку.')),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final parents = _parents;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        16,
        20,
        MediaQuery.viewInsetsOf(context).bottom + 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr(context, 'Новый канал'),
            style: GoogleFonts.inter(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 16),
          AppFormField(
            label: tr(context, 'Название канала'),
            child: TextField(
              key: const Key('channel-name-field'),
              controller: _controller,
              autofocus: true,
              decoration: InputDecoration(
                hintText: tr(context, 'Название канала'),
                prefixText: '# ',
              ),
            ),
          ),
          if (widget.workspaces.length > 1) ...[
            const SizedBox(height: 12),
            AppFormField(
              label: tr(context, 'Рабочее пространство'),
              child: DropdownButtonFormField<String>(
                key: const Key('channel-workspace-field'),
                isExpanded: true,
                initialValue: _workspaceId,
                hint: Text(tr(context, 'Выберите воркспейс…')),
                items: [
                  for (final workspace in widget.workspaces)
                    DropdownMenuItem(
                      value: workspace.id,
                      child: Text(
                        workspace.name,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: _saving
                    ? null
                    : (value) => setState(() {
                        _workspaceId = value;
                        _parentId = null;
                      }),
              ),
            ),
          ],
          if (parents.isNotEmpty) ...[
            const SizedBox(height: 12),
            AppFormField(
              label: tr(context, 'Родительский канал'),
              child: DropdownButtonFormField<String?>(
                key: ValueKey('channel-parent-$_workspaceId'),
                isExpanded: true,
                initialValue: _parentId,
                decoration: InputDecoration(
                  hintText: tr(context, 'Родительский канал'),
                ),
                items: [
                  DropdownMenuItem<String?>(
                    value: null,
                    child: Text(tr(context, 'Без вложенности')),
                  ),
                  for (final channel in parents)
                    DropdownMenuItem<String?>(
                      value: channel.id,
                      child: Text(
                        '# ${channel.title}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: _saving
                    ? null
                    : (value) => setState(() => _parentId = value),
              ),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('create-channel-button'),
            onPressed: _saving || _needsWorkspace ? null : _submit,
            child: Text(tr(context, 'Создать канал')),
          ),
        ],
      ),
    );
  }
}
