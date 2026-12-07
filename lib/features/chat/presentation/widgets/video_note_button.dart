import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/localization/app_translations.dart';
import 'video_note_capture.dart';

class VideoNoteButton extends StatelessWidget {
  const VideoNoteButton({
    super.key,
    required this.buttonKey,
    required this.style,
    required this.enabled,
    required this.onTap,
    this.onHoldStart,
    this.onHoldEnd,
  });

  final Key buttonKey;
  final ButtonStyle style;
  final bool enabled;
  final VoidCallback onTap;
  final VoidCallback? onHoldStart;
  final ValueChanged<VideoNoteHoldAction>? onHoldEnd;

  @override
  Widget build(BuildContext context) {
    final canHold = enabled && onHoldStart != null && onHoldEnd != null;
    return Semantics(
      label: tr(context, 'Видеозаметка'),
      hint: canHold ? tr(context, 'Удерживайте для записи') : null,
      child: Listener(
        onPointerCancel: canHold
            ? (_) => onHoldEnd!(VideoNoteHoldAction.cancel)
            : null,
        child: GestureDetector(
          onLongPressStart: canHold ? (_) => onHoldStart!() : null,
          onLongPressMoveUpdate: canHold
              ? (details) {
                  if (details.offsetFromOrigin.dx <= -60) {
                    onHoldEnd!(VideoNoteHoldAction.cancel);
                  }
                }
              : null,
          onLongPressEnd: canHold
              ? (_) => onHoldEnd!(VideoNoteHoldAction.release)
              : null,
          onLongPressCancel: canHold
              ? () => onHoldEnd!(VideoNoteHoldAction.cancel)
              : null,
          child: IconButton(
            key: buttonKey,
            onPressed: enabled ? onTap : null,
            style: style,
            icon: const Icon(LucideIcons.camera, size: 20),
          ),
        ),
      ),
    );
  }
}
