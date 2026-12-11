import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/localization/app_translations.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../chat/presentation/widgets/voice_message.dart';
import '../../domain/entities/inbox_voice_clip.dart';
import '../../domain/exceptions/inbox_exception.dart';
import '../cubit/inbox_cubit.dart';

class InboxVoiceNote extends StatefulWidget {
  const InboxVoiceNote({
    super.key,
    required this.taskId,
    required this.clip,
    this.onEditTitle,
  });

  final String taskId;
  final InboxVoiceClip clip;
  final VoidCallback? onEditTitle;

  @override
  State<InboxVoiceNote> createState() => _InboxVoiceNoteState();
}

class _InboxVoiceNoteState extends State<InboxVoiceNote> {
  final _transcripts = <String, String>{};
  String _language = 'ru';
  String? _error;
  bool _busy = false;
  bool _expanded = false;

  Future<void> _transcribe() async {
    if (_busy) return;
    final language = _language;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final text = await context.read<InboxCubit>().transcribeVoice(
        widget.taskId,
        widget.clip.id,
        language,
      );
      if (mounted) _transcripts[language] = text;
    } on InboxException catch (error) {
      _error = error.message;
    } catch (_) {
      _error = 'Не удалось расшифровать запись. Попробуйте ещё раз.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copy(String text) async {
    try {
      await Clipboard.setData(ClipboardData(text: text));
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(tr(context, 'Текст скопирован'))));
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Не удалось скопировать текст.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = _transcripts[_language];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        VoiceMessagePlayer(
          id: widget.clip.id,
          source: widget.clip.dataUrl,
          loadSource: () => context.read<InboxCubit>().loadVoiceSource(
            widget.taskId,
            widget.clip.id,
          ),
          durationSeconds: widget.clip.durationSeconds,
          compact: true,
        ),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            TextButton.icon(
              onPressed: _busy
                  ? null
                  : () => setState(() => _expanded = !_expanded),
              icon: const Icon(LucideIcons.captions),
              label: Text(
                tr(context, text == null ? 'Расшифровать' : 'Расшифровка'),
              ),
            ),
            if (widget.onEditTitle != null)
              IconButton(
                tooltip: tr(context, 'Изменить название'),
                onPressed: widget.onEditTitle,
                icon: const Icon(LucideIcons.pencil, size: 16),
              ),
          ],
        ),
        if (_expanded)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.of(context).quietSurface,
              border: Border.all(color: AppColors.of(context).border),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: _language,
                  decoration: InputDecoration(
                    labelText: tr(context, 'Язык записи'),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'ru', child: Text('Русский')),
                    DropdownMenuItem(value: 'kk', child: Text('Қазақша')),
                    DropdownMenuItem(value: 'en', child: Text('English')),
                  ],
                  onChanged: _busy
                      ? null
                      : (value) => setState(() {
                          _language = value ?? 'ru';
                          _error = null;
                        }),
                ),
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: _busy ? null : _transcribe,
                  child: Text(
                    _busy
                        ? tr(context, 'Расшифровываем запись…')
                        : text != null || _error != null
                        ? tr(context, 'Расшифровать ещё раз')
                        : tr(context, 'Расшифровать'),
                  ),
                ),
                if (_busy) const LinearProgressIndicator(),
                if (_error case final error?)
                  Text(
                    tr(context, error),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                if (!_busy && text != null)
                  if (text.trim().isEmpty)
                    Text(tr(context, 'В записи не удалось распознать речь.'))
                  else ...[
                    SelectableText(text),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton.icon(
                        onPressed: () => _copy(text),
                        icon: const Icon(LucideIcons.copy),
                        label: Text(tr(context, 'Копировать текст')),
                      ),
                    ),
                  ],
              ],
            ),
          ),
      ],
    );
  }
}
