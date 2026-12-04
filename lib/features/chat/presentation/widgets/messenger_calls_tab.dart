import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/localization/app_translations.dart';
import '../../../../core/widgets/user_avatar.dart';
import '../../data/models/chat_conversation_model.dart';
import '../../domain/repositories/chat_repository.dart';
import '../cubit/messenger_calls_cubit.dart';
import 'channel_avatar.dart';

class MessengerCallsTab extends StatelessWidget {
  const MessengerCallsTab({
    super.key,
    required this.repository,
    required this.conversations,
    required this.query,
    required this.onOpen,
  });
  final ChatRepository repository;
  final List<ChatConversationModel> conversations;
  final String query;
  final ValueChanged<ChatConversationModel> onOpen;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) => MessengerCallsCubit(repository, conversations)..load(),
    child: BlocBuilder<MessengerCallsCubit, MessengerCallsState>(
      builder: (context, state) {
        if (state.status == MessengerCallsStatus.loading) {
          return const Center(child: CircularProgressIndicator());
        }
        if (state.status == MessengerCallsStatus.failure) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(tr(context, 'Не удалось загрузить звонки.')),
                TextButton(
                  onPressed: context.read<MessengerCallsCubit>().load,
                  child: Text(tr(context, 'Повторить')),
                ),
              ],
            ),
          );
        }
        final search = query.trim().toLowerCase();
        final calls = state.calls
            .where(
              (entry) =>
                  entry.conversation.title.toLowerCase().contains(search) ||
                  (entry.message.callTitle ?? '').toLowerCase().contains(
                    search,
                  ),
            )
            .toList();
        return RefreshIndicator(
          onRefresh: context.read<MessengerCallsCubit>().load,
          child: calls.isEmpty
              ? CustomScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(
                        child: Text(
                          tr(
                            context,
                            search.isEmpty
                                ? 'Звонков пока нет'
                                : 'Ничего не найдено',
                          ),
                        ),
                      ),
                    ),
                  ],
                )
              : ListView.separated(
                  key: const Key('messenger-calls'),
                  physics: const AlwaysScrollableScrollPhysics(),
                  itemCount: calls.length,
                  separatorBuilder: (context, _) => Divider(
                    height: 1,
                    indent: 76,
                    endIndent: 16,
                    color: Theme.of(
                      context,
                    ).colorScheme.outlineVariant.withValues(alpha: .3),
                  ),
                  itemBuilder: (context, index) {
                    final entry = calls[index];
                    final conversation = entry.conversation;
                    final message = entry.message;
                    final time = message.createdAt.toLocal();
                    final colors = Theme.of(context).colorScheme;
                    final now = DateUtils.dateOnly(DateTime.now());
                    final day = DateUtils.dateOnly(time);
                    final String date;
                    if (day == now) {
                      date = tr(context, 'Сегодня');
                    } else if (day ==
                        DateTime(now.year, now.month, now.day - 1)) {
                      date = tr(context, 'Вчера');
                    } else {
                      date =
                          '${time.day.toString().padLeft(2, '0')}.${time.month.toString().padLeft(2, '0')}${time.year == now.year ? '' : '.${time.year}'}';
                    }
                    final video = message.callMode == 'video';
                    return InkWell(
                      key: ValueKey(
                        'messenger-call-${conversation.threadId}-${message.id}',
                      ),
                      onTap: () => onOpen(conversation),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 76),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          child: Row(
                            children: [
                              if (conversation.isChannel)
                                ChannelAvatar(
                                  channelId: conversation.id,
                                  name: conversation.title,
                                  imageUrl: conversation.imageUrl,
                                  size: 48,
                                )
                              else
                                UserAvatar(
                                  userId: conversation.id,
                                  name: conversation.title,
                                  avatarUrl: conversation.avatarUrl,
                                  size: 48,
                                ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      conversation.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodyLarge
                                          ?.copyWith(
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ),
                                    const SizedBox(height: 4),
                                    Row(
                                      children: [
                                        Icon(
                                          video
                                              ? Icons.videocam_rounded
                                              : Icons.call_rounded,
                                          size: 15,
                                          color: colors.onSurfaceVariant,
                                        ),
                                        const SizedBox(width: 5),
                                        Expanded(
                                          child: Text(
                                            [
                                              tr(
                                                context,
                                                video
                                                    ? 'Видеозвонок'
                                                    : 'Звонок',
                                              ),
                                              if (message.formattedDuration !=
                                                  null)
                                                message.formattedDuration!,
                                            ].join(' · '),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodySmall
                                                ?.copyWith(
                                                  color:
                                                      colors.onSurfaceVariant,
                                                ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    date,
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall
                                        ?.copyWith(
                                          color: colors.onSurfaceVariant,
                                        ),
                                  ),
                                  const SizedBox(height: 5),
                                  Text(
                                    TimeOfDay.fromDateTime(
                                      time,
                                    ).format(context),
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall
                                        ?.copyWith(
                                          color: colors.onSurfaceVariant,
                                        ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        );
      },
    ),
  );
}
