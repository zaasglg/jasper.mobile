import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/localization/app_translations.dart';
import 'video_note_capture.dart';

class VideoNoteButton extends StatefulWidget {
  const VideoNoteButton({
    super.key,
    required this.buttonKey,
    required this.style,
    required this.enabled,
    required this.onTap,
    this.onHoldStart,
    this.onHoldEnd,
    this.allowLock = false,
  });

  final bool allowLock;
  final Key buttonKey;
  final ButtonStyle style;
  final bool enabled;
  final VoidCallback onTap;
  final VoidCallback? onHoldStart;
  final ValueChanged<VideoNoteHoldAction>? onHoldEnd;

  @override
  State<VideoNoteButton> createState() => _VideoNoteButtonState();
}

class _VideoNoteButtonState extends State<VideoNoteButton> {
  bool _holding = false;

  void _finish(VideoNoteHoldAction action) {
    if (!_holding) return;
    _holding = false;
    widget.onHoldEnd?.call(action);
  }

  @override
  Widget build(BuildContext context) {
    final canHold =
        widget.enabled &&
        widget.onHoldStart != null &&
        widget.onHoldEnd != null;
    return Semantics(
      label: tr(context, 'Видеозаметка'),
      hint: canHold ? tr(context, 'Удерживайте для записи') : null,
      child: Listener(
        onPointerCancel: (_) => _finish(VideoNoteHoldAction.cancel),
        child: GestureDetector(
          onLongPressStart: canHold
              ? (_) {
                  _holding = true;
                  widget.onHoldStart!();
                }
              : null,
          onLongPressMoveUpdate: canHold
              ? (details) {
                  final offset = details.offsetFromOrigin;
                  if (offset.dx <= -60 && offset.dx.abs() >= offset.dy.abs()) {
                    _finish(VideoNoteHoldAction.cancel);
                  } else if (widget.allowLock &&
                      offset.dy <= -60 &&
                      offset.dy.abs() > offset.dx.abs()) {
                    _finish(VideoNoteHoldAction.lock);
                  }
                }
              : null,
          onLongPressEnd: canHold
              ? (_) => _finish(VideoNoteHoldAction.release)
              : null,
          onLongPressCancel: canHold
              ? () => _finish(VideoNoteHoldAction.cancel)
              : null,
          child: IconButton(
            key: widget.buttonKey,
            onPressed: widget.enabled ? widget.onTap : null,
            style: widget.style,
            icon: const Icon(LucideIcons.camera, size: 20),
          ),
        ),
      ),
    );
  }
}
