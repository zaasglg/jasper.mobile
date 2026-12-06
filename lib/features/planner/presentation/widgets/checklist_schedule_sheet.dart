import 'package:flutter/material.dart';

import '../../../../core/auth/auth_session.dart';
import '../../../../core/localization/app_translations.dart';
import '../../data/planner_changes.dart';
import '../../domain/entities/planner_checklist_source.dart';
import '../../domain/repositories/planner_repository.dart';
import '../../domain/utils/planner_dates.dart';

class ChecklistScheduleSheet extends StatefulWidget {
  const ChecklistScheduleSheet({
    super.key,
    required this.repository,
    required this.source,
    required this.text,
    this.dueDate,
  });

  final PlannerChecklistRepository repository;
  final PlannerChecklistSource source;
  final String text;
  final DateTime? dueDate;

  @override
  State<ChecklistScheduleSheet> createState() => _ChecklistScheduleSheetState();
}

class _ChecklistScheduleSheetState extends State<ChecklistScheduleSheet> {
  final _session = authSession.generation;
  late final _today = plannerDate(DateTime.now());
  late DateTime _date = _initialDate();
  TimeOfDay _time = const TimeOfDay(hour: 9, minute: 0);
  bool _saving = false;
  String? _error;

  DateTime _initialDate() {
    final due = widget.dueDate;
    if (due == null) return _today;
    final day = DateTime(due.year, due.month, due.day);
    return day.isBefore(_today) ? _today : day;
  }

  Future<void> _save() async {
    if (_saving || authSession.generation != _session) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.repository.addChecklistItem(
        source: widget.source,
        text: widget.text,
        scheduledAt: DateTime(
          _date.year,
          _date.month,
          _date.day,
          _time.hour,
          _time.minute,
        ),
      );
      if (authSession.generation == _session) {
        notifyPlannerChanges();
        if (mounted) Navigator.of(context).pop(true);
      } else if (mounted) {
        Navigator.of(context).pop();
      }
    } on PlannerException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              tr(context, 'Добавить в ежедневник'),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(widget.text, maxLines: 3, overflow: TextOverflow.ellipsis),
            ListTile(
              title: Text(tr(context, 'Дата')),
              subtitle: Text(
                MaterialLocalizations.of(context).formatMediumDate(_date),
              ),
              onTap: _saving
                  ? null
                  : () async {
                      final result = await showDatePicker(
                        context: context,
                        initialDate: _date,
                        firstDate: _today,
                        lastDate: DateTime(
                          _date.year > 2100 ? _date.year : 2100,
                          12,
                          31,
                        ),
                      );
                      if (mounted && result != null) {
                        setState(() => _date = result);
                      }
                    },
            ),
            ListTile(
              title: Text(tr(context, 'Время')),
              subtitle: Text(_time.format(context)),
              onTap: _saving
                  ? null
                  : () async {
                      final result = await showTimePicker(
                        context: context,
                        initialTime: _time,
                      );
                      if (mounted && result != null) {
                        setState(() => _time = result);
                      }
                    },
            ),
            if (_error case final error?)
              Text(
                tr(context, error),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: _saving ? null : () => Navigator.of(context).pop(),
              child: Text(tr(context, 'Отмена')),
            ),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(tr(context, _saving ? 'Сохранение…' : 'Добавить')),
            ),
          ],
        ),
      ),
    ),
  );
}
