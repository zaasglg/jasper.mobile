import '../widgets/contact_block_confirmation.dart';
import '../../data/services/chat_gallery_picker.dart';
import 'package:jospar/core/localization/app_translations.dart';
import '../../../../core/widgets/app_action_menu.dart';
import '../../domain/repositories/channel_image_repository.dart';
import '../channel_photo_strings.dart';
import '../widgets/channel_avatar.dart';
import '../widgets/channel_info_sheet.dart';
import '../../../../core/widgets/app_back_button.dart';
import '../../../../core/widgets/app_composer_surface.dart';
import '../../../../core/widgets/app_snack_bar.dart';
import '../../../../core/widgets/app_settings_group.dart';
import '../widgets/messenger_refresh_lifecycle.dart';
import '../widgets/message_interactions.dart';
import '../../../calls/domain/entities/call_room.dart';
import '../../../calls/presentation/call_cubit.dart';
import '../../../../core/storage/workspace_selection_storage.dart';
import '../../../storage/domain/entities/storage_scope.dart';
import '../../../storage/domain/entities/storage_enums.dart';
import '../widgets/message_actions.dart';
import '../../../../core/theme/app_icon_sizes.dart';
import 'dart:io';
import 'dart:ui' show ImageFilter;
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import '../../data/services/chat_media_payload.dart';
import '../widgets/file_attachment_sheet.dart';
import '../widgets/video_note_capture.dart';
import '../widgets/video_note_message.dart';
import '../widgets/voice_composer.dart';
import '../widgets/voice_message.dart';
import '../widgets/chat_wallpaper.dart';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import '../../data/services/chat_attachment_loader.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:go_router/go_router.dart';

import '../../../profile/domain/repositories/profile_repository.dart';
import '../../domain/repositories/chat_repository.dart';
import '../widgets/shared_task_message.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/app_ui_tokens.dart';
import '../../../../core/widgets/user_avatar.dart';
import '../../../../core/di/service_locator.dart';
import '../../data/models/chat_conversation_model.dart';
import '../../data/models/chat_message_model.dart';
import '../chat_display_text.dart';
import '../cubit/conversation_cubit.dart';

class _DeliveryIndicator extends StatelessWidget {
  const _DeliveryIndicator({required this.message});
  final ChatMessageModel message;
  @override
  Widget build(BuildContext context) {
    final kk = Localizations.localeOf(context).languageCode == 'kk';
    final status = message.deliveryStatus;
    final label = switch (status) {
      'sending' => kk ? 'Жіберілуде' : 'Отправляется',
      'failed' => kk ? 'Жіберілмеді' : 'Не отправлено',
      'read' => kk ? 'Оқылды' : 'Прочитано',
      'delivered' => kk ? 'Жеткізілді' : 'Доставлено',
      _ => kk ? 'Жіберілді' : 'Отправлено',
    };
    final color = status == 'failed'
        ? Theme.of(context).colorScheme.error
        : status == 'read'
        ? AppColors.accent
        : AppColors.of(context).muted;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (status == 'sending')
            const SizedBox(
              width: 12,
              height: 12,
              child: CircularProgressIndicator(strokeWidth: 1.5),
            )
          else
            Tooltip(
              message: label,
              child: Icon(
                status == 'failed'
                    ? LucideIcons.circleAlert
                    : status == 'read' || status == 'delivered'
                    ? LucideIcons.checkCheck
                    : LucideIcons.check,
                size: 14,
                color: color,
              ),
            ),
          if (message.isPending) ...[
            const SizedBox(width: 4),
            Text(label, style: TextStyle(fontSize: 10, color: color)),
          ],
          if (status == 'failed')
            TextButton(
              onPressed: () =>
                  context.read<ConversationCubit>().retryMessage(message),
              child: Text(tr(context, 'Повторить')),
            ),
        ],
      ),
    );
  }
}

class ConversationScreen extends StatefulWidget {
  const ConversationScreen({
    super.key,
    required this.conversation,
    this.initialMessageId,
    this.focusComposer = false,
  });
  final String? initialMessageId;
  final bool focusComposer;
  final ChatConversationModel conversation;

  @override
  State<ConversationScreen> createState() => _ConversationScreenState();
}

class _ConversationScreenState extends State<ConversationScreen>
    with MessengerRefreshLifecycle<ConversationScreen> {
  late ConversationCubit _refreshCubit;
  @override
  String get messengerRefreshPath => '/messenger/${widget.conversation.id}';
  @override
  bool get isMessengerConversation => true;
  @override
  void setMessengerRefresh(bool active) => _refreshCubit.setAutoRefresh(active);
  @override
  void invalidateMessenger() => _refreshCubit.invalidate();
  final _controller = TextEditingController();
  final _composerFocus = FocusNode();
  final _videoHold = ValueNotifier(VideoNoteHoldAction.holding);
  bool _showHeldVideo = false;
  String? _focusedReplyId;
  bool _initialReplySelected = false;
  final _messageScroll = ScrollController();
  bool _hasText = false;
  bool _searching = false;
  String _searchQuery = '';
  String? _storageMessageId;
  String? _currentUserId;
  List<ChatConversationModel> _people = [];
  final _sentMessageIds = <String>{};

  @override
  void initState() {
    super.initState();
    _refreshCubit = context.read<ConversationCubit>();
    _composerFocus.addListener(_onComposerFocus);
    _storageMessageId = widget.initialMessageId;
    _loadPeople();
    if (widget.focusComposer) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _refreshCubit.canWrite) _composerFocus.requestFocus();
      });
    }
  }

  void _onComposerFocus() {
    if (!_composerFocus.hasFocus) _refreshCubit.stopTyping();
  }

  Future<void> _loadPeople() async {
    await Future.wait([
      if (sl.isRegistered<ProfileRepository>())
        (() async {
          try {
            final profile = await sl<ProfileRepository>().getCurrentUser();
            if (mounted) setState(() => _currentUserId = profile.id);
          } catch (_) {
            /* Messages remain readable if profile loading fails. */
          }
        })(),
      (() async {
        try {
          final chats = await _refreshCubit.repository.getConversations();
          if (mounted) {
            setState(
              () => _people = chats.where((chat) => !chat.isChannel).toList(),
            );
          }
        } catch (_) {
          /* Unresolved mentions still display their names. */
        }
      })(),
    ]);
  }

  Future<String?> _conversationWorkspaceId() {
    final repository = _refreshCubit.repository;
    return repository is ChatInteractionRepository
        ? (repository as ChatInteractionRepository).interactionWorkspaceId()
        : sl<WorkspaceSelectionStorage>().read();
  }

  Future<void> _toggleContactBlock() async {
    final status = _refreshCubit.state.contactBlock;
    if (status == null) return;
    if (!status.blockedByMe && !await confirmContactBlock(context)) return;
    if (!mounted) return;
    final updated = await _refreshCubit.setContactBlock(!status.blockedByMe);
    if (!updated && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr(context, 'Не удалось обновить блокировку'))),
      );
    }
  }

  Future<void> _startCall(bool video) async {
    if (!_refreshCubit.canWrite) return;
    final calls = sl<CallCubit>();
    if (calls.state.busy) {
      await context.push('/call');
      return;
    }
    if (calls.state.incoming != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        appSnackBar(
          context: context,
          tone: AppSnackBarTone.info,
          content: Text(tr(context, 'Сначала ответьте на входящий звонок.')),
        ),
      );
      return;
    }
    try {
      final repository = _refreshCubit.repository;
      final workspaceId = await _conversationWorkspaceId();
      if (workspaceId == null) {
        throw const ChatException('Выберите workspace.');
      }
      final chat = _refreshCubit.conversation;
      List<String> invitees = [chat.id];
      if (chat.isChannel) {
        if (repository is! ChatActionsRepository) {
          throw const ChatException('Не удалось загрузить участников канала.');
        }
        final userId =
            _currentUserId ??
            (await sl<ProfileRepository>().getCurrentUser()).id;
        final members =
            (await (repository as ChatActionsRepository).channelMembers(
              chat.id,
            )).where((e) => e.userId != userId).toList();
        if (members.isEmpty) {
          throw const ChatException('В канале нет других участников.');
        }
        if (!mounted) return;
        final selected = members.map((e) => e.userId).toSet();
        final result = await showModalBottomSheet<List<String>>(
          context: context,
          isScrollControlled: true,
          showDragHandle: true,
          builder: (context) => StatefulBuilder(
            builder: (context, setSheetState) => SafeArea(
              child: SizedBox(
                height: MediaQuery.sizeOf(context).height * .65,
                child: Column(
                  children: [
                    Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(
                        tr(context, 'Участники звонка'),
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Expanded(
                      child: ListView(
                        children: [
                          for (final member in members)
                            CheckboxListTile(
                              title: Text(member.name),
                              value: selected.contains(member.userId),
                              onChanged: (value) => setSheetState(() {
                                if (value == true) {
                                  selected.add(member.userId);
                                } else {
                                  selected.remove(member.userId);
                                }
                              }),
                            ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: FilledButton(
                        onPressed: selected.isEmpty
                            ? null
                            : () => context.pop(selected.toList()),
                        child: Text(tr(context, 'Позвонить')),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        if (result == null) return;
        invitees = result;
      }
      if (!mounted || !_refreshCubit.canWrite) return;
      final connection = calls.start(
        workspaceId: workspaceId,
        invitees: invitees,
        video: video,
        threadId: chat.threadId,
        title: chat.title,
      );
      await context.push('/call');
      await connection;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          appSnackBar(
            context: context,
            tone: AppSnackBarTone.error,
            content: Text(
              e is ChatException
                  ? e.message
                  : tr(context, 'Не удалось начать звонок.'),
            ),
          ),
        );
      }
    }
  }

  Future<void> _openStorage() async {
    final workspaceId = await _conversationWorkspaceId();
    if (!mounted || workspaceId == null) return;
    final messageId = await context.push<String>(
      '/storage',
      extra: StorageScope(
        source: StorageSource.chat,
        id: _refreshCubit.conversation.threadId,
        workspaceId: workspaceId,
        title: _refreshCubit.conversation.title,
      ),
    );
    if (!mounted) return;
    await context.read<ConversationCubit>().load();
    if (mounted && messageId != null) {
      setState(() {
        _storageMessageId = messageId;
        _searchQuery = '';
        _searching = false;
      });
    }
  }

  Future<void> _openContactInfo(ChatConversationModel chat) async {
    _composerFocus.unfocus();
    final action = await Navigator.of(context).push<_ContactAction>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _ContactInfoPage(
          contact: chat,
          showCalls: _refreshCubit.canWrite && sl.isRegistered<CallCubit>(),
          blockStatus: _refreshCubit.state.contactBlock,
          updatingBlock: _refreshCubit.state.updatingContactBlock,
        ),
      ),
    );
    if (!mounted) return;
    switch (action) {
      case _ContactAction.audio:
        await _startCall(false);
      case _ContactAction.video:
        await _startCall(true);
      case _ContactAction.storage:
        await _openStorage();
      case _ContactAction.search:
        await _headerAction('search');
      case _ContactAction.block:
        await _toggleContactBlock();
      case null:
        break;
    }
  }

  Future<void> _headerAction(String action) async {
    if (action == 'storage') {
      _openStorage();
    } else if (action == 'search') {
      setState(() {
        _searching = true;
        _searchQuery = '';
      });
    } else if (action == 'block') {
      await _toggleContactBlock();
    } else if (action == 'info' &&
        _refreshCubit.repository is ChannelImageRepository) {
      await showChannelInfo(
        context,
        _refreshCubit.conversation,
        _refreshCubit.repository as ChannelImageRepository,
      );
    }
  }

  @override
  void dispose() {
    _composerFocus.removeListener(_onComposerFocus);
    _composerFocus.dispose();
    _videoHold.dispose();
    _messageScroll.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final (blockStatus, updatingBlock) = context.select(
      (ConversationCubit cubit) =>
          (cubit.state.contactBlock, cubit.state.updatingContactBlock),
    );
    context.select(
      (ConversationCubit cubit) =>
          (cubit.state.channel, cubit.state.resolvingChannel),
    );
    final chat = _refreshCubit.conversation;
    final canWrite = _refreshCubit.canWrite;
    final colors = AppColors.of(context);
    final theme = Theme.of(context).colorScheme;
    final highContrast = MediaQuery.highContrastOf(context);
    final channelRepository = _refreshCubit.repository is ChannelImageRepository
        ? _refreshCubit.repository as ChannelImageRepository
        : null;
    final showCalls = !_searching && canWrite && sl.isRegistered<CallCubit>();
    final headerHeight = (MediaQuery.textScalerOf(context).scale(36) + 14)
        .clamp(62.0, double.infinity);
    final conversation = Scaffold(
      extendBodyBehindAppBar: true,
      backgroundColor: theme.surface,
      appBar: AppBar(
        toolbarHeight: headerHeight,
        leadingWidth: 60,
        centerTitle: false,
        backgroundColor: Colors.transparent,
        foregroundColor: theme.onSurface,
        systemOverlayStyle: colors.dark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        flexibleSpace: ClipRect(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
            enabled: !highContrast,
            child: ColoredBox(
              color: highContrast
                  ? theme.surface
                  : theme.surface.withValues(alpha: colors.dark ? 0.80 : 0.72),
            ),
          ),
        ),
        leading: Center(
          child: AppComposerSurface(
            circular: true,
            child: SizedBox.square(
              dimension: 48,
              child: AppBackButton(
                key: const Key('conversation-back'),
                tooltip: tr(context, 'Назад'),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          ),
        ),
        titleSpacing: 0,
        title: _searching
            ? TextField(
                key: const Key('conversation-search'),
                autofocus: true,
                decoration: InputDecoration(
                  hintText: tr(context, 'Поиск в переписке'),
                  border: InputBorder.none,
                ),
                onChanged: (value) =>
                    setState(() => _searchQuery = value.trim()),
              )
            : AppComposerSurface(
                child: Material(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(24),
                  child: InkWell(
                    key: Key(
                      chat.isChannel
                          ? 'channel-header-info'
                          : 'conversation-contact-info',
                    ),
                    borderRadius: BorderRadius.circular(24),
                    onTap: chat.isChannel
                        ? channelRepository == null
                              ? null
                              : () => showChannelInfo(
                                  context,
                                  chat,
                                  channelRepository,
                                )
                        : () => _openContactInfo(chat),
                    child: Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        6,
                        6,
                        10,
                        6,
                      ),
                      child: Row(
                        children: [
                          _Avatar(
                            conversation: chat,
                            size: 34,
                            repository: channelRepository,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  chat.isChannel
                                      ? chat.title.replaceFirst(
                                          RegExp(r'^#\s*'),
                                          '',
                                        )
                                      : chat.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTypography.body(context)?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: theme.onSurface,
                                  ),
                                ),
                                Text(
                                  chat.isChannel
                                      ? tr(context, 'Канал')
                                      : chat.isOnline
                                      ? tr(context, 'в сети')
                                      : tr(context, 'Личная переписка'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTypography.caption(context)
                                      ?.copyWith(
                                        color: !chat.isChannel && chat.isOnline
                                            ? colors.success
                                            : theme.onSurfaceVariant,
                                      ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
        actions: [
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 6, end: 8),
            child: AppComposerSurface(
              circular: !showCalls,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (showCalls) ...[
                    IconButton(
                      tooltip: tr(context, 'Аудиозвонок'),
                      onPressed: () => _startCall(false),
                      icon: const Icon(LucideIcons.phone, size: 20),
                    ),
                    IconButton(
                      key: const Key('conversation-video-call'),
                      tooltip: tr(context, 'Видеозвонок'),
                      onPressed: () => _startCall(true),
                      icon: const Icon(LucideIcons.video, size: 24),
                    ),
                  ],
                  if (_searching)
                    IconButton(
                      tooltip: tr(context, 'Закрыть поиск'),
                      onPressed: () => setState(() {
                        _searching = false;
                        _searchQuery = '';
                      }),
                      icon: const Icon(
                        LucideIcons.x,
                        size: AppIconSizes.standard,
                      ),
                    )
                  else
                    AppActionMenuButton<String>(
                      key: const Key('conversation-more'),
                      title: chat.title,
                      tooltip: tr(context, 'Действия переписки'),
                      groups: [
                        [
                          if (chat.isChannel &&
                              _refreshCubit.repository
                                  is ChannelImageRepository)
                            AppMenuAction(
                              value: 'info',
                              label: ChannelPhotoStrings.of(context).info,
                              icon: LucideIcons.info,
                            ),
                          AppMenuAction(
                            value: 'search',
                            label: tr(context, 'Поиск в переписке'),
                            icon: LucideIcons.search,
                          ),
                          AppMenuAction(
                            value: 'storage',
                            label: tr(context, 'Кладовка'),
                            icon: LucideIcons.archive,
                          ),
                        ],
                        if (blockStatus != null)
                          [
                            AppMenuAction(
                              value: 'block',
                              label: tr(
                                context,
                                blockStatus.blockedByMe
                                    ? 'Разблокировать контакт'
                                    : 'Заблокировать контакт',
                              ),
                              icon: blockStatus.blockedByMe
                                  ? LucideIcons.lockOpen
                                  : LucideIcons.ban,
                              enabled: !updatingBlock,
                              destructive: !blockStatus.blockedByMe,
                            ),
                          ],
                      ],
                      onSelected: _headerAction,
                      child: const SizedBox.square(
                        dimension: 48,
                        child: Icon(
                          LucideIcons.ellipsis,
                          size: AppIconSizes.standard,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
      body: ChatWallpaper(
        child: SafeArea(
          child: BlocConsumer<ConversationCubit, ConversationState>(
            listenWhen: (previous, current) =>
                previous.replyTo?.id != current.replyTo?.id ||
                previous.contactBlock != current.contactBlock ||
                previous.messages.lastOrNull?.id !=
                    current.messages.lastOrNull?.id ||
                (previous.error != current.error &&
                    current.error != null &&
                    (previous.isSending || current.messages.isNotEmpty)),
            listener: (context, state) {
              if (!_refreshCubit.canWrite) _composerFocus.unfocus();
              final initialMessageId = widget.initialMessageId;
              if (_refreshCubit.canWrite &&
                  widget.focusComposer &&
                  initialMessageId != null &&
                  !_initialReplySelected) {
                final original = state.messages
                    .where((message) => message.id == initialMessageId)
                    .firstOrNull;
                if (original != null) {
                  _initialReplySelected = true;
                  if (state.replyTo == null) {
                    _refreshCubit.selectReply(original);
                  }
                }
              }
              if (_focusedReplyId != state.replyTo?.id) {
                _focusedReplyId = state.replyTo?.id;
                if (_focusedReplyId != null) _composerFocus.requestFocus();
              }
              if (state.error != null) {
                ScaffoldMessenger.of(context).showSnackBar(
                  appSnackBar(
                    context: context,
                    tone: AppSnackBarTone.error,
                    content: Text(tr(context, state.error!)),
                  ),
                );
              }
              if (_messageScroll.hasClients &&
                  _messageScroll.position.pixels > 80) {
                final offset = _messageScroll.position.pixels;
                final extent = _messageScroll.position.maxScrollExtent;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!mounted || !_messageScroll.hasClients) return;
                  final position = _messageScroll.position;
                  // Keep the same part of history visible when newer rows arrive.
                  _messageScroll.jumpTo(
                    (offset + position.maxScrollExtent - extent).clamp(
                      position.minScrollExtent,
                      position.maxScrollExtent,
                    ),
                  );
                });
              }
            },
            builder: (context, state) => Column(
              children: [
                PinnedMessagesBar(
                  messages: state.messages,
                  onSelect: (id) => setState(() => _storageMessageId = id),
                ),
                if (_storageMessageId != null)
                  MaterialBanner(
                    content: Text(tr(context, 'Выбранное сообщение')),
                    actions: [
                      TextButton(
                        onPressed: () =>
                            setState(() => _storageMessageId = null),
                        child: Text(tr(context, 'Показать все')),
                      ),
                    ],
                  ),
                Expanded(
                  child: _MessageList(
                    scrollController: _messageScroll,
                    state: state,
                    conversation: chat,
                    currentUserId: _currentUserId,
                    sentMessageIds: _sentMessageIds,
                    people: _people,
                    searchQuery: _searchQuery,
                    focusedMessageId: _storageMessageId,
                  ),
                ),
                if (canWrite && state.typingUsers.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 5,
                    ),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '${state.typingUsers.take(3).map((e) => e.name).join(', ')} ${state.typingUsers.length == 1 ? 'печатает…' : 'печатают…'}',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.of(context).muted,
                        ),
                      ),
                    ),
                  ),
                if (canWrite && state.replyTo != null)
                  ListTile(
                    dense: true,
                    leading: const Icon(
                      Icons.reply,
                      size: 18,
                      color: AppColors.accent,
                    ),
                    title: Text(
                      tr(context, "Ответ: {p0}", {
                        'p0': state.replyTo!.authorName,
                      }),
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.accent,
                      ),
                    ),
                    subtitle: Text(
                      state.replyTo!.preview,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: IconButton(
                      tooltip: tr(context, 'Отменить ответ'),
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () => _refreshCubit.selectReply(null),
                    ),
                  ),
                if (state.contactBlock?.canInteract == false)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          LucideIcons.ban,
                          size: 15,
                          color: AppColors.of(context).muted,
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            tr(context, 'Отправка сообщений недоступна'),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: AppColors.of(context).muted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                else if (state.contactBlockUnavailable)
                  TextButton(
                    onPressed: _refreshCubit.refreshContactBlock,
                    child: Text(
                      tr(context, 'Не удалось загрузить статус блокировки'),
                    ),
                  )
                else if (chat.isReadOnly)
                  ListTile(
                    dense: true,
                    leading: const Icon(LucideIcons.lock),
                    title: Text(tr(context, 'Только чтение')),
                  )
                else if (canWrite)
                  _Composer(
                    focusNode: _composerFocus,
                    controller: _controller,
                    hasText: _hasText,
                    isSending: state.isSending,
                    channelName: chat.isChannel ? chat.title : null,
                    onChanged: (value) {
                      _refreshCubit.notifyTyping(value);
                      setState(() => _hasText = value.trim().isNotEmpty);
                    },
                    onSend: _send,
                    onVoiceSend: _sendVoice,
                    onFiles: _pickFiles,
                    onGallery: () => _pickFiles(gallery: true),
                    onVideo: _recordVideo,
                    onVideoHoldStart: _startVideoHold,
                    onVideoHoldEnd: _finishVideoHold,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(excluding: _showHeldVideo, child: conversation),
        if (_showHeldVideo)
          VideoNoteCapture(
            maxFileBytes: ChatMediaPayload.maxFileBytes,
            holdAction: _videoHold,
            allowHoldLock: true,
            sendOnStop: true,
            glassBackground: true,
            onClose: () => setState(() => _showHeldVideo = false),
            onSend: _sendVideo,
          ),
      ],
    );
  }

  void _startVideoHold() {
    if (_showHeldVideo || !_refreshCubit.canWrite) return;
    _composerFocus.unfocus();
    _videoHold.value = VideoNoteHoldAction.holding;
    setState(() => _showHeldVideo = true);
  }

  void _finishVideoHold(VideoNoteHoldAction action) {
    if (_showHeldVideo && _videoHold.value == VideoNoteHoldAction.holding) {
      _videoHold.value = action;
    }
  }

  Future<bool> _sendMedia(String text, String dataUrl, {int? seconds}) async {
    if (!mounted) return false;
    final cubit = context.read<ConversationCubit>();
    final sent = await cubit.sendAttachment(
      text: text,
      dataUrl: dataUrl,
      duration: seconds,
    );
    if (sent && mounted) {
      setState(() => _sentMessageIds.add(cubit.state.messages.last.id));
    }
    return sent;
  }

  Future<void> _pickFiles({bool gallery = false}) async {
    FocusManager.instance.primaryFocus?.unfocus();
    try {
      final files = gallery
          ? await ChatGalleryPicker.pick()
          : await FilePicker.pickFiles();
      if (!mounted || files.isEmpty) return;
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        isDismissible: false,
        enableDrag: false,
        builder: (_) => FileAttachmentSheet(files: files, onSend: _sendMedia),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          appSnackBar(
            context: context,
            tone: AppSnackBarTone.error,
            content: Text(
              tr(
                context,
                gallery
                    ? 'Не удалось открыть галерею. Проверьте доступ к фото в настройках приложения.'
                    : 'Не удалось выбрать файлы. Попробуйте ещё раз.',
              ),
            ),
          ),
        );
      }
    }
  }

  Future<void> _recordVideo() async {
    if (!_refreshCubit.canWrite) return;
    _composerFocus.unfocus();
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.transparent,
      useSafeArea: false,
      builder: (_) => Dialog.fullscreen(
        backgroundColor: Colors.transparent,
        child: VideoNoteCapture(
          quickTap: true,
          sendOnStop: true,
          glassBackground: true,
          maxFileBytes: ChatMediaPayload.maxFileBytes,
          onSend: _sendVideo,
        ),
      ),
    );
  }

  Future<bool> _sendVideo(String path, int seconds) async {
    final file = File(path);
    final bytes = await ChatMediaPayload.readBytes(file.openRead());
    final url = ChatMediaPayload.dataUrl(
      'video.mp4',
      bytes,
      mimeType: 'video/mp4',
    );
    return _sendMedia('📹 видео $secondsс', url, seconds: seconds);
  }

  Future<bool> _sendVoice(String path, int seconds) async {
    final cubit = context.read<ConversationCubit>();
    final data = await File(path).readAsBytes();
    if (data.isEmpty) {
      throw const FormatException('Запись не содержит аудио');
    }
    if (!mounted) return false;
    final sent = await cubit.sendVoice(
      'data:audio/mp4;base64,${base64Encode(data)}',
      seconds,
    );
    if (sent && mounted) {
      setState(() {
        _sentMessageIds.add(cubit.state.messages.last.id);
      });
    }
    return sent;
  }

  Future<void> _send() async {
    if (!_hasText) return;
    final sent = await context.read<ConversationCubit>().send(_controller.text);
    if (sent && mounted) {
      _controller.clear();
      setState(() {
        _hasText = false;
        final messages = context.read<ConversationCubit>().state.messages;
        if (messages.isNotEmpty) _sentMessageIds.add(messages.last.id);
      });
    }
  }
}

class ConversationSections extends StatelessWidget {
  const ConversationSections({super.key, required this.onStoragePressed});

  final VoidCallback onStoragePressed;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.of(context).canvas,
        border: Border(bottom: BorderSide(color: AppColors.of(context).border)),
      ),
      child: SizedBox(
        height: AppSpacing.touchTarget,
        child: Row(
          children: <Widget>[
            Expanded(
              child: ConversationSectionButton(
                label: tr(context, 'Переписка'),
                icon: LucideIcons.messageCircle,
                selected: true,
              ),
            ),
            Expanded(
              child: ConversationSectionButton(
                key: const Key('conversation-storage'),
                label: tr(context, 'Кладовка'),
                icon: LucideIcons.archive,
                onPressed: onStoragePressed,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ConversationSectionButton extends StatelessWidget {
  const ConversationSectionButton({
    super.key,
    required this.label,
    required this.icon,
    this.selected = false,
    this.onPressed,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.accent : AppColors.of(context).muted;
    return Semantics(
      selected: selected,
      button: true,
      label: label,
      child: InkWell(
        onTap: selected ? null : onPressed,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: selected
                ? const Border(
                    bottom: BorderSide(
                      color: AppColors.accent,
                      width: AppSpacing.xxs,
                    ),
                  )
                : null,
          ),
          child: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(icon, size: AppIconSizes.standard, color: color),
                const SizedBox(width: AppSpacing.sm),
                Text(
                  label,
                  style: AppTypography.body(context)?.copyWith(
                    color: color,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MessageList extends StatefulWidget {
  const _MessageList({
    required this.scrollController,
    required this.state,
    required this.conversation,
    required this.currentUserId,
    required this.sentMessageIds,
    required this.people,
    this.searchQuery = '',
    this.focusedMessageId,
  });
  final String? currentUserId;
  final String searchQuery;
  final String? focusedMessageId;
  final Set<String> sentMessageIds;
  final ScrollController scrollController;
  final List<ChatConversationModel> people;
  final ConversationState state;
  final ChatConversationModel conversation;

  @override
  State<_MessageList> createState() => _MessageListState();
}

class _MessageListState extends State<_MessageList> {
  late List<ChatMessageModel> _messages;
  late Map<String, int> _indices;
  bool _focusedMessageMissing = false;

  @override
  void initState() {
    super.initState();
    _updateMessages();
  }

  @override
  void didUpdateWidget(covariant _MessageList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.state.messages, widget.state.messages) ||
        oldWidget.searchQuery != widget.searchQuery ||
        oldWidget.focusedMessageId != widget.focusedMessageId) {
      _updateMessages();
    }
  }

  void _updateMessages() {
    final query = widget.searchQuery.toLowerCase();
    final messages =
        widget.state.messages
            .where(
              (message) =>
                  query.isEmpty ||
                  '${message.text} ${message.authorName}'
                      .toLowerCase()
                      .contains(query),
            )
            .toList()
          ..sort((left, right) => right.createdAt.compareTo(left.createdAt));
    final focusedId = widget.focusedMessageId;
    final focusedIndex = focusedId == null
        ? 0
        : messages.indexWhere((message) => message.id == focusedId);
    _focusedMessageMissing = focusedIndex < 0;
    if (focusedIndex > 0) messages.removeRange(0, focusedIndex);
    _messages = messages;
    _indices = <String, int>{};
    for (var index = 0; index < messages.length; index++) {
      _indices.putIfAbsent(messages[index].id, () => index);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final conversation = widget.conversation;
    if (state.isLoading && state.messages.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (state.error != null && state.messages.isEmpty) {
      return _CenteredState(
        icon: LucideIcons.wifiOff,
        title: state.error!,
        action: TextButton(
          onPressed: context.read<ConversationCubit>().load,
          child: Text(tr(context, 'Повторить')),
        ),
      );
    }
    if (state.messages.isEmpty) {
      return _CenteredState(
        icon: conversation.isChannel
            ? LucideIcons.hash
            : LucideIcons.messageCircle,
        title: conversation.isChannel
            ? 'Это начало канала #${conversation.title}'
            : 'Начните переписку с ${conversation.title}',
      );
    }
    if (_focusedMessageMissing) {
      return _CenteredState(
        icon: LucideIcons.messageCircle,
        title: tr(context, 'Исходное сообщение больше недоступно'),
      );
    }
    final messages = _messages;
    final indices = _indices;
    if (messages.isEmpty) {
      return _CenteredState(
        icon: LucideIcons.search,
        title: tr(context, 'Сообщения не найдены'),
      );
    }
    bool sameDay(DateTime a, DateTime b) =>
        a.year == b.year && a.month == b.month && a.day == b.day;
    bool grouped(ChatMessageModel a, ChatMessageModel b) =>
        a.authorId == b.authorId &&
        sameDay(a.createdAt, b.createdAt) &&
        a.createdAt.difference(b.createdAt).inMinutes.abs() < 5;
    String dateLabel(DateTime date) {
      final now = DateTime.now();
      if (sameDay(date, now)) return 'Сегодня';
      if (sameDay(date, now.subtract(const Duration(days: 1)))) return 'Вчера';
      const months = [
        'января',
        'февраля',
        'марта',
        'апреля',
        'мая',
        'июня',
        'июля',
        'августа',
        'сентября',
        'октября',
        'ноября',
        'декабря',
      ];
      return '${date.day} ${months[date.month - 1]}${date.year == now.year ? '' : ' ${date.year}'}';
    }

    return RefreshIndicator(
      onRefresh: context.read<ConversationCubit>().load,
      child: ListView.builder(
        controller: widget.scrollController,
        key: PageStorageKey(
          'conversation-messages-${conversation.threadId}-${widget.focusedMessageId ?? ''}',
        ),
        reverse: true,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.sm,
          AppSpacing.md,
          AppSpacing.smMd,
        ),
        itemCount: messages.length,
        findChildIndexCallback: (key) {
          if (key is! ValueKey<String>) return null;
          return indices[key.value];
        },
        itemBuilder: (context, index) {
          final message = messages[index];
          final older = index + 1 < messages.length
              ? messages[index + 1]
              : null;
          final newer = index > 0 ? messages[index - 1] : null;
          final groupStart = older == null || !grouped(message, older);
          final groupEnd = newer == null || !grouped(message, newer);
          return Column(
            key: ValueKey(message.id),
            children: [
              if (older == null || !sameDay(message.createdAt, older.createdAt))
                ConversationDateDivider(label: dateLabel(message.createdAt)),
              _MessageRow(
                message: messages[index],
                people: widget.people,
                showAuthor: conversation.isChannel && groupStart,
                showAvatar: conversation.isChannel && groupEnd,
                reserveAvatar: conversation.isChannel,
                groupStart: groupStart,
                groupEnd: groupEnd,
                isMine:
                    messages[index].isPending ||
                    (widget.currentUserId != null &&
                        widget.currentUserId!.isNotEmpty &&
                        messages[index].authorId == widget.currentUserId) ||
                    widget.sentMessageIds.contains(messages[index].id),
              ),
            ],
          );
        },
      ),
    );
  }
}

class ConversationDateDivider extends StatelessWidget {
  const ConversationDateDivider({super.key, required this.label});
  final String label;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Center(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Theme.of(context).brightness == Brightness.dark
              ? const Color(0xFF34404C)
              : const Color(0xFFD0D9DF),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 11,
              height: 1.2,
              fontWeight: FontWeight.w600,
              color: Theme.of(context).brightness == Brightness.dark
                  ? Colors.white70
                  : const Color(0xFF536674),
            ),
          ),
        ),
      ),
    ),
  );
}

class _MessageRow extends StatelessWidget {
  const _MessageRow({
    required this.message,
    required this.isMine,
    required this.people,
    this.showAuthor = true,
    this.showAvatar = true,
    this.reserveAvatar = true,
    this.groupStart = true,
    this.groupEnd = true,
  });
  final ChatMessageModel message;
  final bool isMine;
  final bool showAuthor, showAvatar, reserveAvatar, groupStart, groupEnd;
  final List<ChatConversationModel> people;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final time = TimeOfDay.fromDateTime(message.createdAt).format(context);
    return Padding(
      key: Key('message-row-${message.id}'),
      padding: EdgeInsets.only(
        top: groupStart ? 6 : 2,
        bottom: groupEnd ? 3 : 1,
      ),
      child: GestureDetector(
        onLongPress:
            (context.read<ConversationCubit>().canWrite ||
                (isMine && context.read<ConversationCubit>().contactBlocked))
            ? () => showMessageActions(context, message, isMine)
            : null,
        child: Row(
          mainAxisAlignment: isMine
              ? MainAxisAlignment.end
              : MainAxisAlignment.start,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (!isMine && reserveAvatar) ...[
              if (showAvatar)
                Padding(
                  padding: EdgeInsets.only(
                    bottom: message.reactions.isEmpty ? 0 : 32,
                  ),
                  child: _MessageAvatar(message: message),
                )
              else
                const SizedBox(width: AppSpacing.xl),
              const SizedBox(width: AppSpacing.sm),
            ],
            Flexible(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width * 0.82,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: isMine
                      ? CrossAxisAlignment.end
                      : CrossAxisAlignment.start,
                  children: [
                    Container(
                      key: Key('message-bubble-${message.id}'),
                      constraints: const BoxConstraints(minWidth: 60),
                      padding: EdgeInsets.fromLTRB(
                        10,
                        7,
                        10,
                        message.reactions.isEmpty ? 5 : 9,
                      ),
                      decoration: BoxDecoration(
                        color: message.kind == ChatMessageKind.videoMessage
                            ? Colors.transparent
                            : isMine
                            ? (dark
                                  ? const Color(0xFF352D55)
                                  : const Color(0xFFEEE9FF))
                            : (dark ? const Color(0xFF202B36) : Colors.white),
                        borderRadius: BorderRadius.only(
                          topLeft: Radius.circular(
                            !isMine && !groupStart
                                ? AppRadius.xs
                                : AppRadius.lg,
                          ),
                          topRight: Radius.circular(
                            isMine && !groupStart ? AppRadius.xs : AppRadius.lg,
                          ),
                          bottomLeft: Radius.circular(
                            !isMine && groupEnd ? AppRadius.xs : AppRadius.lg,
                          ),
                          bottomRight: Radius.circular(
                            isMine && groupEnd ? AppRadius.xs : AppRadius.lg,
                          ),
                        ),
                      ),
                      child: Stack(
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(bottom: 15),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (!isMine && showAuthor) ...[
                                  Text(
                                    message.authorName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.inter(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.accent,
                                    ),
                                  ),
                                  const SizedBox(height: AppSpacing.xs),
                                ],
                                _MessageBody(
                                  message: message,
                                  people: people,
                                  isMine: isMine,
                                ),
                              ],
                            ),
                          ),
                          Positioned(
                            right: 0,
                            bottom: 0,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (message.pinned) ...[
                                  Icon(
                                    Icons.push_pin_outlined,
                                    size: 12,
                                    color: AppColors.of(context).muted,
                                  ),
                                  const SizedBox(width: 4),
                                ],
                                if (message.favorited) ...[
                                  const Icon(
                                    LucideIcons.bookmark,
                                    size: AppIconSizes.standard,
                                    color: AppColors.accent,
                                  ),
                                  const SizedBox(width: 4),
                                ],
                                Text(
                                  time,
                                  style: GoogleFonts.inter(
                                    fontSize: 10,
                                    color: AppColors.of(context).muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (isMine && context.read<ConversationCubit>().canWrite)
                      _DeliveryIndicator(message: message),
                    if (message.reactions.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(6, 0, 6, 0),
                        child: Transform.translate(
                          offset: const Offset(0, -7),
                          child: IgnorePointer(
                            ignoring: !context
                                .read<ConversationCubit>()
                                .canWrite,
                            child: MessageReactionBar(message: message),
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
    );
  }
}

class _MessageBody extends StatelessWidget {
  const _MessageBody({
    required this.message,
    required this.people,
    this.renderTask = true,
    this.isMine = false,
  });
  final bool renderTask;
  final bool isMine;
  final List<ChatConversationModel> people;

  final ChatMessageModel message;

  @override
  Widget build(BuildContext context) {
    final quote = message.quote;
    if (message.text.startsWith('↪ ')) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: Text(
              tr(context, 'Переслано'),
              style: TextStyle(
                fontSize: 11,
                color: AppColors.of(context).muted,
              ),
            ),
          ),
          _MessageBody(
            message: message.copyWith(text: message.text.substring(2)),
            people: people,
            renderTask: renderTask,
            isMine: isMine,
          ),
        ],
      );
    }
    if (quote != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.smMd,
              vertical: AppSpacing.sm,
            ),
            decoration: BoxDecoration(
              color: Theme.of(context).brightness == Brightness.dark
                  ? Theme.of(context).colorScheme.surfaceContainerHighest
                  : AppColors.of(context).quoteSurface,
              borderRadius: BorderRadius.circular(AppRadius.sm),
              border: const Border(
                left: BorderSide(color: AppColors.accent, width: AppSpacing.xs),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  quote.author,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.accent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  chatDisplayText(quote.excerpt),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          _MessageBody(
            message: message.copyWith(text: quote.body),
            people: people,
            renderTask: renderTask,
            isMine: isMine,
          ),
        ],
      );
    }
    if (message.kind == ChatMessageKind.videoMessage) {
      return VideoNoteMessage(key: ValueKey(message.id), message: message);
    }
    if (message.kind == ChatMessageKind.audio) {
      return VoiceMessage(message: message);
    }
    if (message.isCall) return _CallMessage(message: message, isMine: isMine);
    if (message.isFile) {
      final caption = chatDisplayText(message.attachmentCaption);
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _AttachmentMessage(message: message),
          if (caption.trim().isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(caption, style: AppTypography.body(context)),
          ],
        ],
      );
    }
    if (renderTask) {
      final link = sharedTaskLink(message.text, message.taskRef);
      if (link != null) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (link.before.trim().isNotEmpty) ...[
              _MessageBody(
                message: message.copyWith(text: link.before),
                people: people,
                renderTask: false,
              ),
              const SizedBox(height: 8),
            ],
            SharedTaskMessage(
              taskId: link.taskId,
              title: link.title,
              displayId: link.displayId,
              projectId: link.projectId,
            ),
            if (link.after.trim().isNotEmpty) ...[
              const SizedBox(height: 8),
              _MessageBody(
                message: message.copyWith(text: link.after),
                people: people,
                renderTask: false,
              ),
            ],
          ],
        );
      }
    }
    final style = AppTypography.body(context)!.copyWith(
      fontSize: 15,
      height: 1.35,
      color: Theme.of(context).colorScheme.onSurface,
    );
    final text = chatDisplayText(message.text);
    final matches = RegExp(r'@\[([^\]]+)\]').allMatches(text);
    final spans = <InlineSpan>[];
    var position = 0;
    for (final match in matches) {
      if (match.start > position) {
        spans.add(TextSpan(text: text.substring(position, match.start)));
      }
      final name = match.group(1)!;
      final candidates = people
          .where(
            (person) =>
                person.title.trim().toLowerCase() == name.trim().toLowerCase(),
          )
          .toList();
      final person = candidates.length == 1 ? candidates.single : null;
      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: InkWell(
            key: Key('mention-${message.id}-${match.start}'),
            borderRadius: BorderRadius.circular(6),
            onTap: () => _showMention(context, name, person),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width * 0.73 - 30,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _Avatar(
                      conversation:
                          person ??
                          ChatConversationModel(
                            id: '',
                            threadId: '',
                            title: name,
                            isChannel: false,
                          ),
                      size: 18,
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        '@$name',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: style.copyWith(
                          color: AppColors.accent,
                          fontWeight: FontWeight.w600,
                          decoration: TextDecoration.underline,
                          decorationColor: AppColors.accent.withValues(
                            alpha: 0.4,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      position = match.end;
    }
    spans.add(TextSpan(text: text.substring(position)));
    return Text.rich(
      TextSpan(style: style, children: spans),
      textWidthBasis: TextWidthBasis.longestLine,
    );
  }
}

enum _ContactAction { audio, video, storage, search, block }

class _ContactInfoPage extends StatelessWidget {
  const _ContactInfoPage({
    required this.contact,
    required this.showCalls,
    required this.blockStatus,
    required this.updatingBlock,
  });

  final ChatConversationModel contact;
  final bool showCalls;
  final ContactBlockStatus? blockStatus;
  final bool updatingBlock;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final theme = Theme.of(context).colorScheme;
    final username = contact.username?.trim().replaceFirst(RegExp(r'^@+'), '');
    final email = contact.email?.trim();
    final details = <(String, String)>[
      if (username != null && username.isNotEmpty)
        ('Имя пользователя', '@$username'),
      if (email != null && email.isNotEmpty) ('Электронная почта', email),
    ];
    final status = blockStatus;

    return Scaffold(
      key: const Key('contact-info-page'),
      backgroundColor: AppSettingsGroup.pageColor(context),
      appBar: AppBar(
        leadingWidth: 64,
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        foregroundColor: theme.onSurface,
        systemOverlayStyle: colors.dark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
        leading: Center(
          child: AppComposerSurface(
            circular: true,
            child: SizedBox.square(
              dimension: 48,
              child: AppBackButton(
                key: const Key('contact-info-back'),
                tooltip: tr(context, 'Назад'),
              ),
            ),
          ),
        ),
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
          children: [
            Center(child: _Avatar(conversation: contact, size: 104)),
            const SizedBox(height: 14),
            Text(
              contact.title,
              textAlign: TextAlign.center,
              style: AppTypography.pageTitle(context),
            ),
            if (contact.isOnline) ...[
              const SizedBox(height: 4),
              Text(
                tr(context, 'в сети'),
                textAlign: TextAlign.center,
                style: AppTypography.body(
                  context,
                )?.copyWith(color: colors.success),
              ),
            ],
            if (showCalls) ...[
              const SizedBox(height: 24),
              Row(
                key: const Key('contact-info-call-actions'),
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final (icon, label, result) in [
                    (LucideIcons.phone, 'Звонок', _ContactAction.audio),
                    (LucideIcons.video, 'Видео', _ContactAction.video),
                  ])
                    Flexible(
                      child: SizedBox(
                        width: 104,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AppComposerSurface(
                              circular: true,
                              child: SizedBox.square(
                                dimension: 56,
                                child: IconButton(
                                  tooltip: tr(context, label),
                                  onPressed: () =>
                                      Navigator.pop(context, result),
                                  icon: Icon(icon, size: AppIconSizes.standard),
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              tr(context, label),
                              textAlign: TextAlign.center,
                              style: AppTypography.caption(context),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ],
            if (details.isNotEmpty) ...[
              const SizedBox(height: 26),
              AppSettingsGroup(
                radius: 24,
                children: [
                  for (final (label, value) in details)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      child: SizedBox(
                        width: double.infinity,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              tr(context, label),
                              style: AppTypography.caption(
                                context,
                              )?.copyWith(color: theme.onSurfaceVariant),
                            ),
                            const SizedBox(height: 2),
                            SelectableText(
                              value,
                              style: AppTypography.body(context),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 20),
            AppComposerSurface(
              child: AppSettingsGroup(
                key: const Key('contact-info-menu'),
                color: Colors.transparent,
                radius: 24,
                dividerInset: 52,
                children: [
                  ListTile(
                    key: const Key('contact-info-storage'),
                    leading: const Icon(LucideIcons.archive),
                    title: Text(tr(context, 'Кладовка')),
                    trailing: const Icon(LucideIcons.chevronRight, size: 18),
                    onTap: () => Navigator.pop(context, _ContactAction.storage),
                  ),
                  ListTile(
                    leading: const Icon(LucideIcons.search),
                    title: Text(tr(context, 'Поиск в переписке')),
                    trailing: const Icon(LucideIcons.chevronRight, size: 18),
                    onTap: () => Navigator.pop(context, _ContactAction.search),
                  ),
                  if (status != null)
                    ListTile(
                      enabled: !updatingBlock,
                      iconColor: status.blockedByMe ? null : colors.error,
                      textColor: status.blockedByMe ? null : colors.error,
                      leading: Icon(
                        status.blockedByMe
                            ? LucideIcons.lockOpen
                            : LucideIcons.ban,
                      ),
                      title: Text(
                        tr(
                          context,
                          status.blockedByMe
                              ? 'Разблокировать контакт'
                              : 'Заблокировать контакт',
                        ),
                      ),
                      onTap: () => Navigator.pop(context, _ContactAction.block),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _showMention(
  BuildContext context,
  String name,
  ChatConversationModel? person,
) async {
  final username = person?.username?.trim().replaceFirst(RegExp(r'^@+'), '');
  final email = person?.email?.trim();
  final openChat = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) {
      final colors = Theme.of(sheetContext).colorScheme;
      final details = <String>[
        if (person?.isOnline == true) tr(sheetContext, 'В сети'),
        if (username != null && username.isNotEmpty && '@$username' != name)
          '@$username',
        if (email != null && email.isNotEmpty && email != name) email,
      ];
      return SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                leading: _Avatar(
                  conversation:
                      person ??
                      ChatConversationModel(
                        id: '',
                        threadId: '',
                        title: name,
                        isChannel: false,
                      ),
                  size: 44,
                ),
                title: Text(
                  name,
                  style: AppTypography.body(sheetContext)?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: colors.onSurface,
                  ),
                ),
                subtitle: details.isEmpty
                    ? null
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [for (final detail in details) Text(detail)],
                      ),
              ),
              if (person != null) ...[
                const SizedBox(height: AppSpacing.md),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.tonal(
                    key: const Key('mention-open-chat'),
                    onPressed: () => Navigator.pop(sheetContext, true),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 48),
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                        vertical: AppSpacing.smMd,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppRadius.md),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        const Icon(
                          LucideIcons.messageCircle,
                          size: AppIconSizes.standard,
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Flexible(
                          child: Text(
                            tr(sheetContext, 'Написать сообщение'),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    },
  );
  if (openChat == true && context.mounted && person != null) {
    await context.push(
      '/messenger/${Uri.encodeComponent(person.id)}',
      extra: person,
    );
  }
}

class _AttachmentMessage extends StatefulWidget {
  const _AttachmentMessage({required this.message});
  final ChatMessageModel message;

  @override
  State<_AttachmentMessage> createState() => _AttachmentMessageState();
}

class _AttachmentMessageState extends State<_AttachmentMessage> {
  Future<Uint8List>? _bytes;
  bool _opening = false;
  ChatMessageModel get message => widget.message;

  @override
  void initState() {
    super.initState();
    if (message.isImageAttachment) _reload();
  }

  void _reload() {
    final dataUrl = message.attachmentDataUrl;
    if (dataUrl != null) {
      _bytes = Future.sync(() => ChatAttachmentLoader.decodePayload(dataUrl));
      return;
    }
    _bytes = sl.isRegistered<Dio>()
        ? ChatAttachmentLoader(sl<Dio>()).load(message.id)
        : Future.error(StateError('Нет подключения к серверу'));
  }

  @override
  Widget build(BuildContext context) {
    if (!message.isImageAttachment) {
      return InkWell(
        onTap: _opening ? null : _openFile,
        child: _opening
            ? const SizedBox(
                width: 180,
                height: 60,
                child: Center(child: CircularProgressIndicator()),
              )
            : _FileCard(message: message),
      );
    }
    return FutureBuilder<Uint8List>(
      future: _bytes,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return InkWell(
            onTap: () => setState(_reload),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _FileCard(message: message, failedPreview: true),
                Text(tr(context, 'Повторить загрузку')),
              ],
            ),
          );
        }
        if (!snapshot.hasData) {
          return const SizedBox(
            width: 260,
            height: 160,
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          );
        }
        final bytes = snapshot.data!;
        return InkWell(
          key: Key('image-attachment-${message.id}'),
          onTap: () => _showImage(bytes),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.memory(
              bytes,
              width: 280,
              height: 200,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) =>
                  _FileCard(message: message, failedPreview: true),
            ),
          ),
        );
      },
    );
  }

  Future<void> _openFile() async {
    setState(() => _opening = true);
    try {
      final bytes = message.attachmentDataUrl != null
          ? ChatAttachmentLoader.decodePayload(message.attachmentDataUrl!)
          : await ChatAttachmentLoader(sl<Dio>()).load(message.id);
      final directory = await getTemporaryDirectory();
      final safeId = message.id.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      final folder = await Directory(
        '${directory.path}/chat-attachments/$safeId',
      ).create(recursive: true);
      final name = (message.fileName ?? 'attachment').replaceAll(
        RegExp(r'[/\\]'),
        '_',
      );
      final file = await File(
        '${folder.path}/$name',
      ).writeAsBytes(bytes, flush: true);
      final result = await OpenFilex.open(file.path);
      if (result.type != ResultType.done) throw Exception(result.message);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          appSnackBar(
            context: context,
            tone: AppSnackBarTone.error,
            content: Text(
              tr(context, 'Не удалось открыть файл. Попробуйте ещё раз.'),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  void _showImage(Uint8List bytes) {
    showDialog<void>(
      context: context,
      builder: (context) => Dialog.fullscreen(
        backgroundColor: Colors.black,
        child: SafeArea(
          child: Stack(
            children: [
              Positioned.fill(
                child: InteractiveViewer(
                  minScale: 0.8,
                  maxScale: 5,
                  child: Center(
                    child: Image.memory(bytes, fit: BoxFit.contain),
                  ),
                ),
              ),
              Positioned(
                top: 8,
                right: 8,
                child: IconButton.filledTonal(
                  tooltip: tr(context, 'Закрыть'),
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(LucideIcons.x, size: AppIconSizes.standard),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FileCard extends StatelessWidget {
  const _FileCard({required this.message, this.failedPreview = false});

  final ChatMessageModel message;
  final bool failedPreview;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: Key('file-attachment-${message.id}'),
      constraints: const BoxConstraints(maxWidth: 320),
      padding: const EdgeInsets.all(AppSpacing.smMd),
      decoration: BoxDecoration(
        color: Theme.of(context).brightness == Brightness.dark
            ? Theme.of(context).colorScheme.surfaceContainerHighest
            : AppColors.of(context).quoteSurface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.of(context).border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: AppSpacing.touchTarget,
            height: AppSpacing.touchTarget,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppColors.accent.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Icon(
              failedPreview ? LucideIcons.imageOff : LucideIcons.file,
              color: AppColors.accent,
              size: AppIconSizes.standard,
            ),
          ),
          const SizedBox(width: AppSpacing.smMd),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  message.fileName ?? message.attachmentLabel,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.body(context)?.copyWith(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (message.fileSize case final size?) ...[
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    size,
                    style: AppTypography.caption(
                      context,
                    )?.copyWith(color: AppColors.of(context).muted),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CallMessage extends StatelessWidget {
  const _CallMessage({required this.message, required this.isMine});

  final ChatMessageModel message;
  final bool isMine;

  @override
  Widget build(BuildContext context) {
    final video = message.callMode?.toLowerCase() == 'video';
    final status = message.callStatus?.toLowerCase();
    final missed = status == 'missed' || status == 'unanswered';
    final declined = status == 'declined' || status == 'rejected';
    final failed =
        status == 'failed' || status == 'cancelled' || status == 'canceled';
    final color = missed || declined || failed
        ? AppColors.of(context).error
        : AppColors.accent;
    final title = video ? 'Видеозвонок' : 'Аудиозвонок';
    final detail = missed
        ? 'Пропущенный'
        : declined
        ? 'Отклонён'
        : failed
        ? 'Отменён'
        : message.formattedDuration ??
              (status == 'ended'
                  ? 'Завершён'
                  : (isMine ? 'Исходящий' : 'Входящий'));
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap:
          !context.read<ConversationCubit>().canWrite ||
              !sl.isRegistered<CallCubit>()
          ? null
          : () async {
              final calls = sl<CallCubit>();
              if (calls.state.busy) {
                await context.push('/call');
                return;
              }
              if (status != 'started' && status != 'active') {
                await context
                    .findAncestorStateOfType<_ConversationScreenState>()
                    ?._startCall(video);
                return;
              }
              try {
                final payload = jsonDecode(message.text);
                final id = payload is Map ? payload['callId'] : null;
                final workspaceId = await sl<WorkspaceSelectionStorage>()
                    .read();
                if (id is! String || workspaceId == null || !context.mounted) {
                  return;
                }
                final room = CallRoom(
                  id: id,
                  workspaceId: workspaceId,
                  mode: video ? 'video' : 'audio',
                  title: message.callTitle ?? title,
                  threadId: message.threadId,
                );
                final pending = calls.accept(room, creator: isMine);
                await context.push('/call');
                await pending;
              } catch (_) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    appSnackBar(
                      context: context,
                      tone: AppSnackBarTone.info,
                      content: Text(tr(context, 'Звонок недоступен.')),
                    ),
                  );
                }
              }
            },
      child: Padding(
        key: Key('call-message-${message.id}'),
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.10),
                shape: BoxShape.circle,
              ),
              child: Icon(
                video ? LucideIcons.video : LucideIcons.phone,
                color: color,
                size: AppIconSizes.standard,
              ),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: GoogleFonts.inter(
                      color: Theme.of(context).colorScheme.onSurface,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        isMine
                            ? LucideIcons.arrowUpRight
                            : LucideIcons.arrowDownLeft,
                        size: AppIconSizes.standard,
                        color: color,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          detail,
                          style: GoogleFonts.inter(
                            color: AppColors.of(context).muted,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (status == 'ended')
              IconButton(
                tooltip: tr(context, 'Протокол звонка'),
                icon: const Icon(Icons.description_outlined, size: 20),
                onPressed: () async {
                  try {
                    final payload = jsonDecode(message.text);
                    final id = payload is Map ? payload['callId'] : null;
                    final workspaceId = await sl<WorkspaceSelectionStorage>()
                        .read();
                    if (id is! String ||
                        id.isEmpty ||
                        workspaceId == null ||
                        !context.mounted) {
                      return;
                    }
                    await context.push(
                      '/call/protocol',
                      extra: CallRoom(
                        id: id,
                        workspaceId: workspaceId,
                        threadId: message.threadId,
                        title: message.callTitle ?? title,
                        status: 'ended',
                      ),
                    );
                  } catch (_) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            tr(context, 'Протокол звонка недоступен.'),
                          ),
                        ),
                      );
                    }
                  }
                },
              ),
            const SizedBox(width: 14),
          ],
        ),
      ),
    );
  }
}

class _MessageAvatar extends StatelessWidget {
  const _MessageAvatar({required this.message});
  final ChatMessageModel message;
  @override
  Widget build(BuildContext context) => UserAvatar(
    size: AppSpacing.xl,
    userId: message.authorId,
    name: message.authorName,
    avatarUrl: message.authorAvatarUrl,
  );
}

class _Avatar extends StatelessWidget {
  const _Avatar({
    required this.conversation,
    required this.size,
    this.repository,
  });
  final ChannelImageRepository? repository;
  final ChatConversationModel conversation;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (conversation.isChannel) {
      return ChannelAvatar(
        channelId: conversation.id,
        size: size,
        imageUrl: conversation.imageUrl,
        repository: repository,
      );
    }
    return UserAvatar(
      size: size,
      userId: conversation.id,
      name: conversation.title,
      avatarUrl: conversation.avatarUrl,
    );
  }
}

class _CenteredState extends StatelessWidget {
  const _CenteredState({required this.icon, required this.title, this.action});
  final IconData icon;
  final String title;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: AppColors.of(context).muted, size: 34),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(
              color: Theme.of(context).colorScheme.onSurface,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          ?action,
        ],
      ),
    ),
  );
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.hasText,
    required this.isSending,
    required this.onChanged,
    required this.onSend,
    required this.onVoiceSend,
    required this.onFiles,
    required this.onGallery,
    required this.onVideo,
    required this.onVideoHoldStart,
    required this.onVideoHoldEnd,
    this.channelName,
    required this.focusNode,
  });
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool hasText;
  final bool isSending;
  final ValueChanged<String> onChanged;
  final VoidCallback onSend;
  final Future<bool> Function(String, int) onVoiceSend;
  final VoidCallback onFiles;
  final VoidCallback onGallery;
  final VoidCallback onVideo;
  final VoidCallback onVideoHoldStart;
  final ValueChanged<VideoNoteHoldAction> onVideoHoldEnd;
  final String? channelName;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(
      AppSpacing.sm,
      AppSpacing.sm,
      AppSpacing.smMd,
      AppSpacing.smMd,
    ),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surface,
      border: Border(
        top: BorderSide(
          color: Theme.of(
            context,
          ).colorScheme.outlineVariant.withValues(alpha: .35),
        ),
      ),
    ),
    child: VoiceComposer(
      hasText: hasText,
      isSending: isSending,
      onTextSend: onSend,
      onVoiceSend: onVoiceSend,
      onFiles: onFiles,
      onGallery: onGallery,
      onVideo: onVideo,
      onVideoHoldStart: onVideoHoldStart,
      onVideoHoldEnd: onVideoHoldEnd,
      textField: TextField(
        focusNode: focusNode,
        key: const Key('conversation-composer'),
        controller: controller,
        minLines: 1,
        maxLines: 5,
        onChanged: onChanged,
        onSubmitted: (_) => onSend(),
        decoration: InputDecoration(
          hintText: tr(context, 'Сообщение'),
          filled: false,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.smMd,
          ),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
        ),
      ),
    ),
  );
}
