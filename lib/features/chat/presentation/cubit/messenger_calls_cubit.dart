import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../data/models/chat_conversation_model.dart';
import '../../data/models/chat_message_model.dart';
import '../../domain/repositories/chat_repository.dart';

typedef MessengerCall = ({
  ChatConversationModel conversation,
  ChatMessageModel message,
});

enum MessengerCallsStatus { loading, success, failure }

class MessengerCallsState extends Equatable {
  const MessengerCallsState({
    this.status = MessengerCallsStatus.loading,
    this.calls = const [],
  });
  final MessengerCallsStatus status;
  final List<MessengerCall> calls;
  @override
  List<Object?> get props => [status, calls];
}

class MessengerCallsCubit extends Cubit<MessengerCallsState> {
  MessengerCallsCubit(this.repository, this.conversations)
    : super(const MessengerCallsState());
  final ChatRepository repository;
  final List<ChatConversationModel> conversations;
  bool _loading = false;

  Future<void> load() async {
    if (_loading || isClosed) return;
    _loading = true;
    emit(const MessengerCallsState());
    try {
      final calls = <MessengerCall>[];
      final threads = {
        for (final item in conversations)
          if (item.threadId.isNotEmpty && (item.isChannel || item.hasThread))
            item.threadId: item,
      }.values.toList();
      for (var offset = 0; offset < threads.length; offset += 4) {
        if (isClosed) return;
        final batch = threads.skip(offset).take(4);
        final results = await Future.wait(
          batch.map((conversation) async {
            final messages = await repository.getMessages(
              conversation.threadId,
            );
            return messages
                .where((message) => message.isCall)
                .map(
                  (message) => (conversation: conversation, message: message),
                )
                .toList();
          }),
        );
        calls.addAll(results.expand((items) => items));
      }
      calls.sort((a, b) => b.message.createdAt.compareTo(a.message.createdAt));
      if (!isClosed) {
        emit(
          MessengerCallsState(
            status: MessengerCallsStatus.success,
            calls: calls,
          ),
        );
      }
    } catch (_) {
      if (!isClosed) {
        emit(const MessengerCallsState(status: MessengerCallsStatus.failure));
      }
    } finally {
      _loading = false;
    }
  }
}
