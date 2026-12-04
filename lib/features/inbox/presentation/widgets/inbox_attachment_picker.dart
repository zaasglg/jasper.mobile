import 'package:flutter/widgets.dart';
import '../../../tasks/presentation/widgets/task_attachment_picker.dart';
import '../../domain/entities/inbox_attachment.dart';

Future<List<InboxAttachment>> pickInboxAttachments(BuildContext context) async {
  final files = await pickTaskAttachments(context);
  return files.map((file) => InboxAttachment.fromJson(file.toJson())).toList();
}
