import 'package:equatable/equatable.dart';

class InboxVoiceClip extends Equatable {
  const InboxVoiceClip({
    required this.id,
    required this.dataUrl,
    required this.durationSeconds,
  });

  static const maxSeconds = 120;
  static const maxBytes = 5 * 1024 * 1024;

  final String id;
  final String dataUrl;
  final int durationSeconds;

  static InboxVoiceClip? fromAttachment(Map file) {
    final id = file['id'];
    final type = file['type'];
    final source = file['dataUrl'];
    final seconds = num.tryParse(file['durationSeconds'].toString());
    if (id is! String ||
        id.isEmpty ||
        type is! String ||
        !type.startsWith('audio/') ||
        seconds == null ||
        !seconds.isFinite ||
        seconds < 1 ||
        seconds > maxSeconds) {
      return null;
    }
    return InboxVoiceClip(
      id: id,
      dataUrl: source is String ? source : '',
      durationSeconds: seconds.toInt(),
    );
  }

  @override
  List<Object?> get props => [id, dataUrl, durationSeconds];
}
