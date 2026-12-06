import 'dart:async';
import '../../data/thread_typing_controller.dart';
import '../../data/models/chat_interaction_models.dart';
import '../../data/chat_list_changes.dart';
import '../../../calls/data/call_message_changes.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../data/models/chat_conversation_model.dart';
import '../../data/models/chat_message_model.dart';
import '../../domain/repositories/chat_repository.dart';

class ConversationState extends Equatable {
  const ConversationState({
    this.channel,
    this.resolvingChannel = false,
    this.messages = const [],
    this.isLoading = false,
    this.isSending = false,
    this.error,
    this.replyTo,
    this.typingUsers = const [],
    this.contactBlock,
    this.updatingContactBlock = false,
    this.contactBlockUnavailable = false,
  });
  final ChatConversationModel? channel;
  final bool resolvingChannel;
  final List<ChatMessageModel> messages;
  final bool isLoading;
  final bool isSending;
  final String? error;
  final ChatMessageModel? replyTo;
  final List<ChatTypingUser> typingUsers;
  final ContactBlockStatus? contactBlock;
  final bool updatingContactBlock;
  final bool contactBlockUnavailable;

  @override
  List<Object?> get props => [
    channel,
    resolvingChannel,
    messages,
    isLoading,
    isSending,
    error,
    replyTo,
    typingUsers,
    contactBlock,
    updatingContactBlock,
    contactBlockUnavailable,
  ];

  ConversationState copyWith({
    ChatConversationModel? channel,
    bool? resolvingChannel,
    List<ChatMessageModel>? messages,
    bool? isLoading,
    bool? isSending,
    String? error,
    bool clearError = false,
    ChatMessageModel? replyTo,
    bool clearReply = false,
    List<ChatTypingUser>? typingUsers,
    ContactBlockStatus? contactBlock,
    bool? updatingContactBlock,
    bool? contactBlockUnavailable,
  }) => ConversationState(
    channel: channel ?? this.channel,
    resolvingChannel: resolvingChannel ?? this.resolvingChannel,
    messages: messages ?? this.messages,
    isLoading: isLoading ?? this.isLoading,
    isSending: isSending ?? this.isSending,
    error: clearError ? null : error ?? this.error,
    replyTo: clearReply ? null : replyTo ?? this.replyTo,
    typingUsers: typingUsers ?? this.typingUsers,
    contactBlock: contactBlock ?? this.contactBlock,
    updatingContactBlock: updatingContactBlock ?? this.updatingContactBlock,
    contactBlockUnavailable:
        contactBlockUnavailable ?? this.contactBlockUnavailable,
  );
}

class ConversationCubit extends Cubit<ConversationState> {
  ConversationCubit(
    this._repository,
    this._initialConversation, {
    bool resolveChannel = false,
  }) : super(
         ConversationState(
           resolvingChannel:
               resolveChannel && _repository is ChannelArchiveRepository,
         ),
       ) {
    channelArchiveChanges.addListener(_onChannelsChanged);
    callMessageChanges.addListener(_onCallChange);
    if (_repository is ChatInteractionRepository) {
      _typing = ThreadTypingController(
        _repository as ChatInteractionRepository,
        conversation.threadId,
      )..addListener(_onTyping);
    }
  }
  ThreadTypingController? _typing;
  void _onTyping() {
    if (!isClosed && !_invalidated) {
      emit(state.copyWith(typingUsers: _typing!.users));
    }
  }

  void notifyTyping(String text) {
    if (canWrite) _typing?.textChanged(text);
  }

  void stopTyping() => _typing?.stop();
  void selectReply(ChatMessageModel? message) {
    if (canWrite) {
      emit(state.copyWith(replyTo: message, clearReply: message == null));
    }
  }

  void _onCallChange() {
    if (!isClosed && _active) unawaited(load(silent: true));
  }

  @override
  Future<void> close() {
    _typing?.removeListener(_onTyping);
    _typing?.dispose();
    _timer?.cancel();
    _revision++;
    channelArchiveChanges.removeListener(_onChannelsChanged);
    callMessageChanges.removeListener(_onCallChange);
    return super.close();
  }

  ChatRepository get repository => _repository;
  final ChatRepository _repository;
  final ChatConversationModel _initialConversation;
  ChatConversationModel get conversation =>
      state.channel ?? _initialConversation;
  bool get canWrite =>
      !_invalidated &&
      !isClosed &&
      !state.resolvingChannel &&
      !conversation.isReadOnly &&
      (!supportsContactBlock || state.contactBlock?.canInteract == true);

  bool get supportsContactBlock =>
      _repository is ContactBlockRepository &&
      !conversation.isChannel &&
      conversation.threadId.startsWith('dm:') &&
      conversation.id.isNotEmpty;
  bool get contactBlocked => state.contactBlock?.canInteract == false;
  int _blockGeneration = 0;

  void _applyContactBlock(ContactBlockStatus status) {
    emit(
      state.copyWith(
        contactBlock: status,
        contactBlockUnavailable: false,
        clearReply: !status.canInteract,
        typingUsers: status.canInteract ? null : const [],
      ),
    );
    _typing?.setActive(_active && canWrite);
  }

  Future<void> refreshContactBlock() async {
    if (!supportsContactBlock ||
        isClosed ||
        _invalidated ||
        state.updatingContactBlock) {
      return;
    }
    final generation = ++_blockGeneration;
    try {
      final status = await (_repository as ContactBlockRepository).contactBlock(
        conversation.id,
      );
      if (!isClosed && !_invalidated && generation == _blockGeneration) {
        _applyContactBlock(status);
      }
    } on ChatException {
      if (!isClosed &&
          !_invalidated &&
          generation == _blockGeneration &&
          state.contactBlock == null) {
        emit(state.copyWith(contactBlockUnavailable: true));
      }
    }
  }

  Future<bool> setContactBlock(bool blocked) async {
    final status = state.contactBlock;
    if (!supportsContactBlock ||
        status == null ||
        state.updatingContactBlock ||
        _invalidated ||
        isClosed) {
      return false;
    }
    if (status.blockedByMe == blocked) return true;
    ++_blockGeneration;
    emit(state.copyWith(updatingContactBlock: true));
    try {
      final updated = await (_repository as ContactBlockRepository)
          .setContactBlock(conversation.id, blocked);
      if (isClosed || _invalidated) return false;
      _applyContactBlock(updated);
      notifyChatListChanges();
      return true;
    } on ChatException {
      return false;
    } finally {
      if (!isClosed && !_invalidated) {
        emit(state.copyWith(updatingContactBlock: false));
      }
    }
  }

  int _channelGeneration = 0;

  void _onChannelsChanged() {
    if (!_invalidated && !isClosed && !state.resolvingChannel) {
      unawaited(_refreshChannel());
    }
  }

  Future<void> _refreshChannel() async {
    final repo = _repository;
    if (repo is! ChannelArchiveRepository ||
        (!conversation.isChannel && !state.resolvingChannel)) {
      return;
    }
    final generation = ++_channelGeneration;
    try {
      final channels = repo as ChannelArchiveRepository;
      final lists = await Future.wait([
        channels.getChannels(archived: true),
        channels.getChannels(archived: false),
      ]);
      if (isClosed || _invalidated || generation != _channelGeneration) return;
      final id = _initialConversation.id;
      final channel = lists
          .expand((items) => items)
          .where((item) => item.id == id || item.threadId == id)
          .firstOrNull;
      emit(
        state.copyWith(
          channel: channel?.copyWith(
            threadId: _initialConversation.isChannel
                ? _initialConversation.threadId
                : channel.threadId,
          ),
          resolvingChannel: false,
          clearError: state.resolvingChannel,
          clearReply: channel?.isReadOnly == true,
        ),
      );
      _typing?.setActive(_active && canWrite);
    } on ChatException {
      if (isClosed || _invalidated || generation != _channelGeneration) return;
      if (state.resolvingChannel) {
        emit(
          state.copyWith(
            error: 'Не удалось загрузить каналы.',
            isLoading: false,
          ),
        );
      }
    }
  }

  void _handleArchiveConflict(Object error, int revision) {
    if (error is ChatException &&
        error.code == 'DM_BLOCKED' &&
        supportsContactBlock &&
        !isClosed &&
        !_invalidated &&
        revision == _revision) {
      _applyContactBlock((
        blockedByMe: state.contactBlock?.blockedByMe ?? false,
        canInteract: false,
      ));
      unawaited(refreshContactBlock());
      return;
    }
    if (error is! ChatException ||
        error.code != 'CHANNEL_ARCHIVED' ||
        isClosed ||
        _invalidated ||
        revision != _revision) {
      return;
    }
    _channelGeneration++;
    emit(
      state.copyWith(
        channel: conversation.copyWith(canWrite: false),
        clearReply: true,
        error: error.message,
      ),
    );
    _typing?.setActive(false);
    notifyChannelArchiveChanges();
  }

  Timer? _timer;
  bool _active = false, _loading = false, _pending = false;
  int _revision = 0;
  int _boundedRefreshes = 0;
  bool _allowRead = true, _invalidated = false;
  String? _readThrough;
  void setAutoRefresh(bool active) {
    _allowRead = active;
    if (_active == active) return;
    _active = active && !_invalidated;
    _typing?.setActive(_active && canWrite);
    _timer?.cancel();
    if (_active) {
      if (!state.resolvingChannel) _onChannelsChanged();
      unawaited(load(silent: true));
      _timer = Timer.periodic(const Duration(seconds: 10), (_) {
        if (!state.resolvingChannel) _onChannelsChanged();
        unawaited(load(silent: true));
      });
    }
  }

  void invalidate() {
    _boundedRefreshes = 0;
    _invalidated = true;
    _revision++;
    _readThrough = null;
    _pending = false;
    setAutoRefresh(false);
    if (!isClosed) emit(const ConversationState());
  }

  void _mutating() {
    stopTyping();
    _revision++;
  }

  Future<bool> interact(String id, {String? emoji}) async {
    final repository = _repository;
    if (!canWrite ||
        isClosed ||
        state.isSending ||
        repository is! ChatInteractionRepository) {
      return false;
    }
    _mutating();
    final revision = _revision;
    emit(state.copyWith(isSending: true, clearError: true));
    try {
      final updated = emoji == null
          ? await (repository as ChatInteractionRepository).togglePin(id)
          : await (repository as ChatInteractionRepository).react(id, emoji);
      if (isClosed || revision != _revision) return false;
      emit(
        state.copyWith(
          isSending: false,
          messages: state.messages
              .map(
                (m) => m.id == id
                    ? m.copyWith(
                        pinned: updated.pinned,
                        reactions: updated.reactions,
                      )
                    : m,
              )
              .toList(),
        ),
      );
      _changed();
      return true;
    } catch (error) {
      _handleArchiveConflict(error, revision);
      if (!isClosed && revision == _revision) {
        emit(
          state.copyWith(
            isSending: false,
            error: error is ChatException
                ? error.message
                : 'Не удалось сохранить действие.',
          ),
        );
      }
      return false;
    }
  }

  Future<List<ChatConversationModel>> forwardTargets() =>
      _repository.getConversations();
  Future<bool> forward(
    ChatMessageModel message,
    ChatConversationModel target,
  ) async {
    final repository = _repository;
    if (!canWrite ||
        isClosed ||
        !message.canForward ||
        state.isSending ||
        repository is! ChatInteractionRepository) {
      return false;
    }
    _mutating();
    final revision = _revision;
    emit(state.copyWith(isSending: true, clearError: true));
    try {
      final forwarded = await (repository as ChatInteractionRepository)
          .forwardMessage(message, target);
      if (isClosed || revision != _revision) return false;
      emit(
        state.copyWith(
          isSending: false,
          messages: target.threadId == conversation.threadId
              ? _unique([...state.messages, forwarded])
              : state.messages,
        ),
      );
      _changed();
      return true;
    } catch (error) {
      if (error is ChatException &&
          (error.code == 'CHANNEL_ARCHIVED' || error.code == 'DM_BLOCKED')) {
        notifyChannelArchiveChanges();
      }
      if (!isClosed && revision == _revision) {
        emit(
          state.copyWith(
            isSending: false,
            error: error is ChatException
                ? error.message
                : 'Не удалось переслать сообщение.',
          ),
        );
      }
      return false;
    }
  }

  void _changed() {
    notifyChatListChanges();
    _pending = false;
  }

  List<ChatMessageModel> _unique(List<ChatMessageModel> messages) =>
      {for (final message in messages) message.id: message}.values.toList();

  Future<bool> messageAction(String id, String action, {String? text}) async {
    if (action == 'edit' &&
        !state.messages.any(
          (message) => message.id == id && message.canEditText,
        )) {
      return false;
    }
    final repository = _repository;
    final deleteForEveryone =
        contactBlocked &&
        action == 'delete' &&
        repository is ContactBlockRepository;
    if ((!canWrite && !deleteForEveryone) ||
        repository is! ChatActionsRepository ||
        state.isSending) {
      return false;
    }
    _mutating();
    final revision = _revision;
    emit(state.copyWith(isSending: true, isLoading: false, clearError: true));
    try {
      final actions = repository as ChatActionsRepository;
      if (action == 'favorite') {
        await actions.toggleFavorite(id);
      } else if (action == 'edit' && text != null && text.trim().isNotEmpty) {
        await actions.editMessage(id, text);
      } else if (deleteForEveryone) {
        await (repository as ContactBlockRepository).deleteMessageForEveryone(
          id,
        );
      } else if (action == 'delete') {
        await actions.deleteMessage(id);
      } else {
        throw const ChatException('Недоступное действие.');
      }
      if (isClosed || revision != _revision) return false;
      final messages = state.messages
          .where((e) => action != 'delete' || e.id != id)
          .map(
            (e) => e.id == id
                ? e.copyWith(
                    text: action == 'edit' ? text!.trim() : null,
                    favorited: action == 'favorite' ? !e.favorited : null,
                  )
                : e,
          )
          .toList();
      emit(state.copyWith(messages: messages, isSending: false));
      _changed();
      return true;
    } catch (e) {
      _handleArchiveConflict(e, revision);
      if (!isClosed && revision == _revision) {
        emit(
          state.copyWith(
            isSending: false,
            error: e is ChatException
                ? e.message
                : 'Не удалось сохранить сообщение.',
          ),
        );
      }
      return false;
    }
  }

  Future<void> load({bool silent = false}) async {
    if (isClosed || _invalidated) return;
    if (_loading || state.isSending) {
      _pending = true;
      return;
    }
    _loading = true;
    unawaited(refreshContactBlock());
    final revision = _revision;
    if (!silent) emit(state.copyWith(isLoading: true, clearError: true));
    try {
      if (state.resolvingChannel) {
        await _refreshChannel();
        if (isClosed ||
            _invalidated ||
            revision != _revision ||
            state.resolvingChannel) {
          return;
        }
      }
      final repository = _repository;
      if (repository is ChatOutboxRepository) {
        final pending = await (repository as ChatOutboxRepository)
            .pendingMessages(conversation.threadId)
            .catchError((Object _) => <ChatMessageModel>[]);
        if (isClosed || revision != _revision) return;
        emit(
          state.copyWith(
            messages: _unique([...state.messages, ...pending]),
            isLoading: false,
          ),
        );
      }
      final useWindow =
          silent &&
          repository is ChatRefreshRepository &&
          state.messages.isNotEmpty &&
          _boundedRefreshes < 5;
      final messages = _unique(
        useWindow
            ? await (repository as ChatRefreshRepository).refreshMessages(
                conversation.threadId,
                state.messages,
              )
            : await repository.getMessages(conversation.threadId),
      );
      if (isClosed || revision != _revision) return;
      _boundedRefreshes = useWindow ? _boundedRefreshes + 1 : 0;
      final serverClients = messages
          .map((e) => e.clientId)
          .whereType<String>()
          .toSet();
      emit(
        state.copyWith(
          messages: _unique([
            ...messages,
            ...state.messages.where(
              (e) => e.isPending && !serverClients.contains(e.clientId),
            ),
          ]),
          isLoading: false,
          clearError: true,
        ),
      );
      final last = messages.lastOrNull?.id;
      if (_allowRead &&
          last != null &&
          last != _readThrough &&
          repository is ChatActionsRepository) {
        try {
          await (repository as ChatActionsRepository).markRead(
            conversation.threadId,
          );
          if (!isClosed && revision == _revision && _allowRead) {
            _readThrough = last;
            notifyChatListChanges();
          }
        } catch (_) {
          /* Retry read receipt after network recovery. */
        }
      }
    } catch (error) {
      _handleArchiveConflict(error, revision);
      if (!isClosed && revision == _revision && !silent) {
        emit(
          state.copyWith(
            isLoading: false,
            error: error is ChatException
                ? error.message
                : 'Не удалось обновить сообщения.',
          ),
        );
      }
    } finally {
      _loading = false;
      if (_pending && !isClosed && !state.isSending) {
        _pending = false;
        if (_active) unawaited(load(silent: true));
      }
    }
  }

  Future<bool> sendVoice(String dataUrl, int duration) async {
    if (!canWrite || state.isSending || !dataUrl.startsWith('data:audio/')) {
      return false;
    }
    _mutating();
    final revision = _revision;
    emit(state.copyWith(isSending: true, isLoading: false, clearError: true));
    try {
      final message = await _repository.sendMessage(
        conversation: conversation,
        text: '',
        kind: ChatMessageKind.audio,
        transcript: dataUrl,
        duration: duration,
      );
      if (isClosed || revision != _revision) return false;
      emit(
        state.copyWith(
          messages: _unique([...state.messages, message]),
          isSending: false,
        ),
      );
      _changed();
      return true;
    } catch (error) {
      _handleArchiveConflict(error, revision);
      if (!isClosed && revision == _revision) {
        emit(
          state.copyWith(
            isSending: false,
            error: error is ChatException
                ? error.message
                : 'Не удалось отправить запись. Повторите отправку.',
          ),
        );
      }
      return false;
    }
  }

  Future<bool> sendAttachment({
    required String text,
    required String dataUrl,
    int? duration,
  }) async {
    if (!canWrite || state.isSending || !dataUrl.startsWith('data:')) {
      return false;
    }
    _mutating();
    final revision = _revision;
    emit(state.copyWith(isSending: true, isLoading: false, clearError: true));
    try {
      final message = await _repository.sendMessage(
        conversation: conversation,
        text: text,
        kind: ChatMessageKind.text,
        mention: dataUrl,
        duration: duration,
      );
      if (isClosed || revision != _revision) return false;
      emit(
        state.copyWith(
          messages: _unique([...state.messages, message]),
          isSending: false,
        ),
      );
      _changed();
      return true;
    } catch (error) {
      _handleArchiveConflict(error, revision);
      if (!isClosed && revision == _revision) {
        emit(
          state.copyWith(
            isSending: false,
            error: error is ChatException
                ? error.message
                : 'Не удалось отправить вложение. Повторите отправку.',
          ),
        );
      }
      return false;
    }
  }

  Future<bool> send(String text) async {
    if (!canWrite || text.trim().isEmpty || state.isSending) return false;
    _mutating();
    stopTyping();
    final reply = state.replyTo;
    final excerpt = reply == null
        ? ''
        : String.fromCharCodes(reply.preview.runes.take(80));
    final payload = reply == null
        ? text.trim()
        : '↩ @${reply.authorName}: «$excerpt${reply.preview.runes.length > 80 ? '…' : ''}»\n\n${text.trim()}';
    final repository = _repository;
    if (repository is ChatOutboxRepository) {
      try {
        final message = await (repository as ChatOutboxRepository)
            .enqueueMessage(conversation.threadId, payload);
        if (isClosed || _invalidated) return false;
        emit(
          state.copyWith(
            messages: _unique([...state.messages, message]),
            clearReply: true,
          ),
        );
        unawaited(retryMessage(message));
        return true;
      } catch (_) {
        if (!isClosed) {
          emit(state.copyWith(error: 'Не удалось сохранить сообщение.'));
        }
        return false;
      }
    }
    final revision = _revision;
    emit(state.copyWith(isSending: true, isLoading: false, clearError: true));
    try {
      final message = await _repository.sendMessage(
        conversation: conversation,
        text: payload,
      );
      if (isClosed || revision != _revision) return false;
      emit(
        state.copyWith(
          messages: _unique([...state.messages, message]),
          isSending: false,
          clearReply: true,
        ),
      );
      _changed();
      return true;
    } catch (error) {
      _handleArchiveConflict(error, revision);
      if (!isClosed && revision == _revision) {
        emit(
          state.copyWith(
            isSending: false,
            error: error is ChatException
                ? error.message
                : 'Не удалось отправить сообщение.',
          ),
        );
      }
      return false;
    }
  }

  Future<void> retryMessage(ChatMessageModel message) async {
    final repository = _repository;
    if (!canWrite || isClosed || repository is! ChatOutboxRepository) return;
    if (state.messages.any(
          (e) => e.id == message.id && e.deliveryStatus == 'sending',
        ) &&
        _activeSends.contains(message.id)) {
      return;
    }
    if (!_activeSends.add(message.id)) return;
    void replace(ChatMessageModel next) {
      if (!isClosed && !_invalidated) {
        emit(
          state.copyWith(
            messages: _unique(
              state.messages.map((e) => e.id == message.id ? next : e).toList(),
            ),
          ),
        );
      }
    }

    final revision = _revision;
    replace(message.copyWith(deliveryStatus: 'sending'));
    try {
      final sent = await (repository as ChatOutboxRepository).sendPending(
        message,
      );
      replace(sent);
      _changed();
    } catch (error) {
      _handleArchiveConflict(error, revision);
      replace(message.copyWith(deliveryStatus: 'failed'));
    } finally {
      _activeSends.remove(message.id);
    }
  }

  final _activeSends = <String>{};
}
