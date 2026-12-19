import '../../domain/repositories/channel_image_repository.dart';
import 'dart:async';
import 'package:equatable/equatable.dart';
import '../../data/chat_list_changes.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/storage/workspace_selection_storage.dart';
import '../../data/models/chat_conversation_model.dart';
import '../../domain/repositories/chat_repository.dart';

sealed class ChatState extends Equatable {
  const ChatState();
  @override
  List<Object?> get props => [];
}

class ChatLoading extends ChatState {
  const ChatLoading();
}

class ChatLoaded extends ChatState {
  const ChatLoaded(
    this.conversations, {
    this.isCreating = false,
    this.archived = const [],
    this.archiveError,
  });
  final List<ChatConversationModel> conversations;
  final bool isCreating;
  final List<ChatConversationModel> archived;
  final String? archiveError;
  @override
  List<Object?> get props => [
    conversations,
    isCreating,
    archived,
    archiveError,
  ];
}

class ChatFailure extends ChatState {
  const ChatFailure(this.message);
  final String message;
  @override
  List<Object?> get props => [message];
}

class ChatCubit extends Cubit<ChatState> {
  ChatCubit(
    this._repository, {
    WorkspaceSelectionStorage? workspaceSelection,
    OpenWorkspaceChat? openWorkspaceChat,
  }) : _openWorkspaceChat = openWorkspaceChat,
       super(const ChatLoading()) {
    _workspaceSubscription = workspaceSelection?.selectionChanges.listen((_) {
      invalidate();
      unawaited(load());
    });
    chatListChanges.addListener(_changed);
    channelArchiveChanges.addListener(_changed);
    final images = _repository;
    if (images is ChannelImageRepository) {
      _imageSubscription = (images as ChannelImageRepository)
          .channelImageChanges
          .listen((update) {
            final current = state;
            if (isClosed || current is! ChatLoaded) return;
            emit(
              ChatLoaded(
                [
                  for (final item in current.conversations)
                    if (item.isChannel && item.id == update.channelId)
                      item.copyWith(imageUrl: update.imageUrl)
                    else
                      item,
                ],
                isCreating: current.isCreating,
                archived: current.archived,
                archiveError: current.archiveError,
              ),
            );
          });
    }
  }
  StreamSubscription<ChannelImageUpdate>? _imageSubscription;
  StreamSubscription<void>? _workspaceSubscription;
  Timer? _timer;
  bool _active = false, _loading = false, _pending = false;
  int _revision = 0;
  int _loadGeneration = 0;
  void _changed() {
    if (_active) unawaited(load(silent: true));
  }

  void setAutoRefresh(bool active) {
    if (_active == active) return;
    _active = active;
    _timer?.cancel();
    if (active) {
      unawaited(load(silent: true));
      _timer = Timer.periodic(const Duration(seconds: 15), (_) => _changed());
    }
  }

  void invalidate() {
    _revision++;
    _loadGeneration++;
    _loading = false;
    _pending = false;
    if (!isClosed) emit(const ChatLoading());
  }

  @override
  Future<void> close() {
    _timer?.cancel();
    _imageSubscription?.cancel();
    _workspaceSubscription?.cancel();
    chatListChanges.removeListener(_changed);
    channelArchiveChanges.removeListener(_changed);
    _revision++;
    return super.close();
  }

  final ChatRepository _repository;
  final OpenWorkspaceChat? _openWorkspaceChat;
  ChatRepository get repository => _repository;

  Future<void> load({bool silent = false}) async {
    if (isClosed) return;
    if (_loading || (state is ChatLoaded && (state as ChatLoaded).isCreating)) {
      _pending = true;
      return;
    }
    _loading = true;
    final generation = ++_loadGeneration;
    final revision = _revision;
    final previous = state;
    final hadData = previous is ChatLoaded;
    if (!silent || !hadData) emit(const ChatLoading());
    try {
      late List<ChatConversationModel> conversations;
      final repository = _repository;
      var archived = hadData ? previous.archived : <ChatConversationModel>[];
      String? archiveError;
      await Future.wait<void>([
        _repository.getConversations().then<void>((items) {
          conversations = items;
        }),
        if (repository is ChannelArchiveRepository)
          (() async {
            try {
              archived = await (repository as ChannelArchiveRepository)
                  .getChannels(archived: true);
            } catch (error) {
              archiveError = error is ChatException
                  ? error.message
                  : 'Не удалось загрузить каналы.';
            }
          })(),
      ]);
      if (!isClosed && revision == _revision) {
        emit(
          ChatLoaded(
            conversations,
            archived: archived,
            archiveError: archiveError,
          ),
        );
      }
    } catch (error) {
      if (!isClosed && revision == _revision && !(silent && hadData)) {
        emit(
          ChatFailure(
            error is ChatException
                ? error.message
                : 'Не удалось загрузить чаты.',
          ),
        );
      }
    } finally {
      if (generation == _loadGeneration) {
        _loading = false;
        if (_pending && !isClosed) {
          _pending = false;
          if (_active) unawaited(load(silent: true));
        }
      }
    }
  }

  Future<bool> createChannel(
    String name, {
    String? parentId,
    String? workspaceId,
  }) async {
    final current = state;
    if (current is! ChatLoaded || current.isCreating || name.trim().isEmpty) {
      return false;
    }
    final parentWorkspace = current.conversations
        .where((channel) => channel.isChannel && channel.id == parentId)
        .firstOrNull
        ?.workspaceId;
    if (workspaceId != null &&
        (_openWorkspaceChat == null ||
            parentWorkspace != null && parentWorkspace != workspaceId)) {
      return false;
    }
    final targetWorkspace = workspaceId ?? parentWorkspace;
    final revision = ++_revision;
    emit(
      ChatLoaded(
        current.conversations,
        isCreating: true,
        archived: current.archived,
        archiveError: current.archiveError,
      ),
    );
    (ChatRepository, Future<void> Function())? scoped;
    try {
      if (targetWorkspace != null) {
        scoped = _openWorkspaceChat?.call(targetWorkspace);
      }
      final channel = await (scoped?.$1 ?? _repository).createChannel(
        name: name,
        parentId: parentId,
      );
      if (isClosed || revision != _revision) return false;
      emit(
        ChatLoaded(
          [
            ...current.conversations,
            channel.workspaceId == null && targetWorkspace != null
                ? channel.copyWith(workspaceId: targetWorkspace)
                : channel,
          ],
          archived: current.archived,
          archiveError: current.archiveError,
        ),
      );
      notifyChatListChanges();
      return true;
    } catch (_) {
      if (!isClosed && revision == _revision) {
        emit(current);
      }
      return false;
    } finally {
      await scoped?.$2();
    }
  }
}
