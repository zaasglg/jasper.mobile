import '../entities/inbox_voice_clip.dart';

abstract interface class InboxVoiceRepository {
  Future<String> loadVoiceSource(String taskId, String fileId);
  Future<void> createVoice(String title, InboxVoiceClip clip);
  Future<String> transcribeVoice(String taskId, String fileId, String language);
}
