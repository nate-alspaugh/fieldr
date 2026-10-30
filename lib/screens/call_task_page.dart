import 'package:flutter/material.dart';

import '../app_services.dart';
import '../app_theme.dart';
import '../call_reminders.dart';
import '../design_tokens.dart';
import '../hand_off.dart';
import '../tasks.dart';
import '../widgets/parts.dart';
import 'message_task_page.dart';
import 'summary_screen.dart';
import 'task_page_parts.dart';

class CallTaskPage extends StatefulWidget {
  const CallTaskPage({super.key, required this.taskId});

  final int taskId;

  @override
  State<CallTaskPage> createState() => _CallTaskPageState();
}

class _CallTaskPageState extends State<CallTaskPage> {
  TaskPageData? _data;
  List<CallReminder> _reminders = const [];
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    _load();
  }

  Future<void> _load() async {
    final services = Services.of(context);
    final data = await TaskPageData.load(services.book, widget.taskId);
    final reminders = data == null
        ? const <CallReminder>[]
        : await CallReminders.load(services.book, data.task,
            now: services.now());
    if (mounted && data != null) {
      setState(() {
        _data = data;
        _reminders = reminders;
      });
    }
  }

  String get _phone => (_data?.person?.phone ?? '').trim();

  String get _first => _data!.name.split(' ').first;

  Future<void> _call() async {
    final services = Services.of(context);
    final opened = await services.openUri(HandOff.dial(_phone));
    if (!mounted) return;
    if (!opened) {
      showToast(context, 'The phone app didn’t open.');
      return;
    }
    await services.book.handedOff(widget.taskId, services.now());
    await _load();
  }

  Future<void> _messageInstead() async {
    final book = Services.of(context).book;
    final person = _data!.person;
    final channel =
        person != null &&
            person.phone.trim().isEmpty &&
            person.email.trim().isNotEmpty
        ? Channel.email
        : Channel.text;
    await book.messageInstead(widget.taskId, channel);
    if (!mounted) return;
    await Navigator.of(context).pushReplacement(
      fieldrRoute<void>((_) => MessageTaskPage(taskId: widget.taskId)),
    );
  }

  Future<void> _called() async {
    await Services.of(context).book.finishTask(widget.taskId, DoneHow.called);
    if (mounted) Navigator.of(context).maybePop();
  }

  Future<void> _notYet() async {
    await Services.of(context).book.notSentYet(widget.taskId);
    await _load();
  }

  Future<void> _move() async {
    if (await moveTaskDay(context, _data!.task)) await _load();
  }

  Future<void> _toggleDone() async {
    final book = Services.of(context).book;
    final task = _data!.task;
    if (task.done) {
      await book.reopenTask(task.id!);
      await _load();
      return;
    }
    await book.tickTask(task.id!);
    if (mounted) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final data = _data;
    return Scaffold(
      body: SafeArea(
        child: data == null
            ? const LoadingState()
            : Column(
                children: [
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: t.gutter),
                    child: TopBar(
                      leading: RoundIconButton(
                        icon: Icons.chevron_left,
                        label: 'Back',
                        onTap: () => Navigator.of(context).maybePop(),
                      ),
                      title: 'Call',
                      trailing: DoneTick(
                        done: data.task.done,
                        onTap: _toggleDone,
                      ),
                    ),
                  ),
                  Expanded(child: _body(t, data)),
                  _bottom(t, data),
                ],
              ),
      ),
    );
  }

  Widget _body(Tokens t, TaskPageData data) {
    final now = Services.of(context).now();
    final task = data.task;
    final why = task.channelWhy.trim();
    return ListView(
      padding: EdgeInsets.fromLTRB(t.gutter, t.s16, t.gutter, t.s24),
      children: [
        TaskHeader(name: data.name, subtitle: data.subtitleFor(data.person)),
        SizedBox(height: t.s24),
        KindLine(
          kind: 'Call',
          icon: Icons.call_outlined,
          from: data.pickedFrom,
        ),
        if (task.checkThis) ...[
          SizedBox(height: t.s16),
          CheckDayCard(onMove: _move),
        ],
        SizedBox(height: t.s16),
        Sparkle(
          text: _phone.isEmpty
              ? 'No number for $_first.'
              : why.isEmpty
              ? 'A call.'
              : 'A call, because ${why.replaceFirst(RegExp(r'\.$'), '')}.',
          trailing: TextLink(
            key: const Key('message-instead'),
            label: 'Message instead',
            onTap: _messageInstead,
          ),
        ),
        SizedBox(height: t.s20),
        WhyCard(
          label: 'Why this call',
          when: whenText(task, now),
          late: isLate(task, now),
          body: task.why.trim().isEmpty ? task.what : task.why,
          onMove: _move,
        ),
        if (!task.yours && data.note != null) ...[
          SizedBox(height: t.s24),
          NoteSummaryCard(note: data.note!, now: now),
        ],
        if (_reminders.isNotEmpty) ...[
          SizedBox(height: t.s24),
          SectionHeader(
            title: 'Cover on this call',
            trailing:
                '${_reminders.length} reminder${_reminders.length == 1 ? '' : 's'}',
          ),
          for (final (i, r) in _reminders.indexed) _reminder(t, r, i),
        ],
        SizedBox(height: t.s24),
        const StartNoteButton(),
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

  Widget _bottom(Tokens t, TaskPageData data) {
    final task = data.task;
    return TaskBottomBar(
      children: [
        if (task.handedOffAt != null && !task.done) ...[
          ReturnPrompt(
            question: 'Called?',
            yes: 'Called',
            onYes: _called,
            onNotYet: _notYet,
          ),
          SizedBox(height: t.s12),
        ],
        BlackButton(
          label: 'Call $_first',
          icon: Icons.call_outlined,
          onTap: _phone.isEmpty ? null : _call,
        ),
      ],
    );
  }
}
