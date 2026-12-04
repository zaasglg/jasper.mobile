import '../entities/inbox_attachment.dart';
import '../entities/inbox_task_model.dart';

abstract interface class InboxAttachmentsRepository {
  Future<void> createWithFiles(String title, List<InboxAttachment> files);
  Future<InboxTaskModel> addFiles(String taskId, List<InboxAttachment> files);
  Future<InboxTaskModel> removeFile(String taskId, String fileId);
}
