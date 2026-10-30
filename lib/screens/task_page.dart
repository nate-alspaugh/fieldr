import 'package:flutter/material.dart';

import '../app_services.dart';
import '../app_theme.dart';
import '../call_reminders.dart';
import '../design_tokens.dart';
import '../note_models.dart';
import '../tasks.dart';
import '../widgets/parts.dart';
import '../your_day.dart';
import 'day_parts.dart';
import 'pick_day_sheet.dart';
import 'summary_screen.dart';

class TaskPage extends StatefulWidget {
  const TaskPage({super.key, required this.taskId});

  final int taskId;

  @override
  State<TaskPage> createState() => _TaskPageState();
}

class _TaskPageState extends State<TaskPage> {
  PulledTask? _task;
  Map<String, NoteSummary> _notes = const {};
  List<CallReminder> _reminders = const [];
  final TextEditingController _notesField = TextEditingController();
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    _load();
  }

  @override
  void dispose() {
    _notesField.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final services = Services.of(context);
    final book = services.book;
    final task = await book.tasks.task(widget.taskId);
    final notes = {for (final n in await book.summaries()) n.id: n};
    final reminders = task != null && task.kind == TaskKind.call
        ? await CallReminders.load(book, task, now: services.now())
        : const <CallReminder>[];
    if (!mounted) return;
    setState(() {
      _task = task;
      _notes = notes;
      _reminders = reminders;
      if (task != null && _notesField.text.isEmpty) {
        _notesField.text = task.notes;
      }
    });
  }

  Future<void> _saveNotes() async {
    final task = _task;
    if (task == null || task.kind != TaskKind.other) return;
    if (_notesField.text == task.notes) return;
    await Services.of(context).book.setTaskNotes(task.id!, _notesField.text);
  }

  Future<void> _toggleDone() async {
    final task = _task!;
    final book = Services.of(context).book;
    await _saveNotes();
    if (task.done) {
      await book.reopenTask(task.id!);
      await _load();
      return;
    }
    await book.tickTask(task.id!);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _move() async {
    final task = _task!;
    final picked = await showPickDay(
      context,
      selected: task.day,
      choose: true,
      bucket: task.bucket,
      at: task.at,
    );
    if (picked == null || !mounted) return;
    final services = Services.of(context);
    await services.book.moveTask(
      task.id!,
      picked.day,
      bucket: picked.bucket,
      at: picked.at,
    );
    await _load();
    if (mounted) {
      showToast(context, 'Moved to ${addLabel(picked.day, services.now())}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final task = _task;
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _saveNotes();
      },
      child: Scaffold(
        body: SafeArea(
          child: task == null
              ? const LoadingState()
              : Column(
                  children: [
                    TopBar(
                      leading: RoundIconButton(
                        icon: Icons.arrow_back,
                        label: 'Back',
                        onTap: () => Navigator.of(context).maybePop(),
                      ),
                      title: task.kind.label,
                    ),
                    Expanded(child: _body(t, task)),
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        t.gutter,
                        t.s8,
                        t.gutter,
                        t.s16,
                      ),
                      child: task.done
                          ? GreyButton(
                              label: 'Mark not done',
                              icon: Icons.undo,
                              onTap: _toggleDone,
                            )
                          : Row(
                              children: [
                                Expanded(
                                  child: GreyButton(
                                    label: 'Move',
                                    icon: Icons.calendar_today_outlined,
                                    onTap: _move,
                                  ),
                                ),
                                SizedBox(width: t.s12),
                                Expanded(
                                  child: BlackButton(
                                    label: 'Done',
                                    icon: Icons.check,
                                    onTap: _toggleDone,
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _body(Tokens t, PulledTask task) {
    final now = Services.of(context).now();
    final when = [
      fromToday(task.day, now) == 'today' ? 'Today' : shortDay(task.day),
      task.at == null ? 'Anytime' : clockText(task.at!),
    ].join(' · ');
    return ListView(
      padding: EdgeInsets.fromLTRB(t.gutter, t.s16, t.gutter, t.s24),
      children: [
        Text(TaskText.title(task), style: t.title),
        SizedBox(height: t.s8),
        Row(
          children: [
            Icon(Icons.event_outlined, size: 16, color: t.muted),
            SizedBox(width: t.s6),
            Text(when, style: t.secondary),
            if (task.done) ...[
              SizedBox(width: t.s12),
              Icon(Icons.check_circle, size: 16, color: t.accent),
              SizedBox(width: t.s4),
              Text(
                task.doneHow == DoneHow.visitRecorded
                    ? 'Done · visit recorded'
                    : 'Done',
                style: t.secondary.copyWith(color: t.accent),
              ),
            ],
          ],
        ),
        if (task.checkThis) ...[
          SizedBox(height: t.s12),
          Card2(
            fill: t.liveSoft,
            child: Row(
              children: [
                Icon(Icons.error_outline, color: t.live),
                SizedBox(width: t.s12),
                Expanded(
                  child: Text(
                    'The day you said didn’t match the calendar, so this is on '
                    'today. Move it if it belongs on another day.',
                    style: t.caption.copyWith(color: t.live),
                  ),
                ),
              ],
            ),
          ),
        ],
        if (task.why.isNotEmpty) ...[
          SizedBox(height: t.s20),
          const MicroLabelText('Why'),
          SizedBox(height: t.s6),
          Text(task.why, style: t.body),
        ],
        SizedBox(height: t.s20),
        if (task.kind == TaskKind.other) ...[
          const MicroLabelText('Notes'),
          SizedBox(height: t.s8),
          TextField(
            key: const Key('other-notes'),
            controller: _notesField,
            minLines: 4,
            maxLines: 10,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              hintText: 'Add notes',
              filled: true,
              fillColor: t.surface,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(t.rLg),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ] else
          Card2(
            child: Row(
              children: [
                IconTile(
                  icon: taskIcon(task.kind, channel: task.channel),
                  fill: t.bg,
                ),
                SizedBox(width: t.s12),
                Expanded(
                  child: Text(
                    'The full ${task.kind.label.toLowerCase()} page comes in a '
                    'later update. For now you can mark it done here.',
                    style: t.caption,
                  ),
                ),
              ],
            ),
          ),
        if (_reminders.isNotEmpty) ...[
          SizedBox(height: t.s24),
          SectionHeader(
            title: 'Cover on this call',
            trailing:
                '${_reminders.length} reminder${_reminders.length == 1 ? '' : 's'}',
          ),
          for (final (i, r) in _reminders.indexed) _reminder(t, r, i),
        ],
        if (task.sources.isNotEmpty) ...[
          SizedBox(height: t.s24),
          MicroLabelText(
            task.sources.length == 1 ? 'From your note' : 'From your notes',
          ),
          SizedBox(height: t.s8),
          for (final s in task.sources) _source(t, s, now),
        ],
      ],
    );
  }

  Widget _reminder(Tokens t, CallReminder r, int i) => Tap(
        key: ValueKey('reminder-$i'),
        onTap: r.noteId == null
            ? null
            : () => Navigator.of(context).push(
                fieldrRoute<void>((_) => SummaryScreen(noteId: r.noteId!))),
        label: r.noteId == null ? null : r.title,
        child: Container(
          padding: EdgeInsets.symmetric(vertical: t.s16),
          decoration: BoxDecoration(
            border: i == _reminders.length - 1
                ? null
                : Border(bottom: BorderSide(color: t.line, width: t.hairline)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: EdgeInsets.only(top: t.s4),
                child: Icon(Icons.lightbulb_outline, size: 20, color: t.muted),
              ),
              SizedBox(width: t.s16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(r.title, style: t.rowTitle.copyWith(fontSize: 17)),
                    SizedBox(height: t.s2),
                    Text(r.detail, style: t.secondary),
                  ],
                ),
              ),
            ],
          ),
        ),
      );

  Widget _source(Tokens t, TaskSource s, DateTime now) {
    final note = _notes[s.noteId];
    return Padding(
      padding: EdgeInsets.only(bottom: t.s8),
      child: Tap(
        onTap: note == null
            ? null
            : () => Navigator.of(
                context,
              ).push(fieldrRoute<void>((_) => SummaryScreen(noteId: note.id))),
        label: note?.title ?? 'Note',
        child: Card2(
          child: Row(
            children: [
              const IconTile(icon: Icons.article_outlined),
              SizedBox(width: t.s12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      note == null
                          ? 'A deleted note'
                          : '${note.title} · ${dayText(note.createdAt, now)}',
                      style: t.rowTitle,
                    ),
                    SizedBox(height: t.s2),
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(text: '“${s.quote}”'),
                          if (s.saidAtMs != null)
                            TextSpan(
                              text: '  ${clockMs(s.saidAtMs)}',
                              style: t.meta.copyWith(color: t.muted),
                            ),
                        ],
                      ),
                      style: t.caption,
                    ),
                  ],
                ),
              ),
              if (note != null) Icon(Icons.chevron_right, color: t.faint),
            ],
          ),
        ),
      ),
    );
  }
}
