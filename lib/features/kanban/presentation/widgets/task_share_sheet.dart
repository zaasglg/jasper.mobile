import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../core/di/service_locator.dart';
import '../../../../core/localization/app_translations.dart';
import '../../../../core/widgets/app_snack_bar.dart';
import '../../../chat/domain/repositories/chat_repository.dart';
import '../../../chat/presentation/widgets/forward_message_sheet.dart';
import '../../../projects/domain/entities/project_task_model.dart';

Future<void> showTaskShareSheet(
  BuildContext context,
  ProjectTaskModel task,
) async {
  final external = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    builder: (context) => SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(LucideIcons.messageCircle),
            title: Text(tr(context, 'В мессенджере Jospar')),
            onTap: () => Navigator.pop(context, false),
          ),
          ListTile(
            leading: const Icon(LucideIcons.share2),
            title: Text(tr(context, 'В другом приложении')),
            onTap: () => Navigator.pop(context, true),
          ),
        ],
      ),
    ),
  );
  if (external == null || !context.mounted) return;
  final link = Uri.https('jospar.me', '/tasks', {
    'project': task.projectId,
    'taskId': task.id,
  });
  final text =
      '${task.displayId.isEmpty ? '' : '${task.displayId}: '}${task.title}\n$link';
  if (!external) {
    final repository = sl<ChatRepository>();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => ForwardMessageSheet.share(
        loadTargets: repository.getConversations,
        onSend: (target) async {
          await repository.sendMessage(conversation: target, text: text);
          return true;
        },
      ),
    );
    return;
  }
  try {
    final box = context.findRenderObject() as RenderBox?;
    await SharePlus.instance.share(
      ShareParams(
        text: text,
        subject: task.title,
        sharePositionOrigin: box == null
            ? null
            : box.localToGlobal(Offset.zero) & box.size,
      ),
    );
  } catch (_) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      appSnackBar(
        context: context,
        tone: AppSnackBarTone.error,
        content: Text(tr(context, 'Не удалось открыть меню отправки.')),
      ),
    );
  }
}
