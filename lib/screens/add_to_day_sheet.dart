import 'package:flutter/material.dart';

import '../app_services.dart';
import '../design_tokens.dart';
import '../note_models.dart';
import '../people.dart';
import '../say_a_task.dart';
import '../tasks.dart';
import '../widgets/parts.dart';
import '../your_day.dart';
import 'day_parts.dart';
import 'pick_day_sheet.dart';

Future<bool?> showAddToDay(
  BuildContext context, {
  required DateTime day,
  TaskKind? kind,
}) {
  final services = Services.of(context);
  return showSheet<bool>(
    context,
    (_) => AddToDaySheet(
      day: day,
      kind: kind,
      say: SayATask(
        speech: services.speech,
        engine: services.engine,
        store: services.book.tasks,
        now: services.now,
      ),
    ),
  );
}

class AddToDaySheet extends StatefulWidget {
  const AddToDaySheet({
    super.key,
    required this.day,
    this.kind,
    required this.say,
  });

  final DateTime day;
  final TaskKind? kind;
  final SayATask say;

  @override
  State<AddToDaySheet> createState() => _AddToDaySheetState();
}

class _AddToDaySheetState extends State<AddToDaySheet> {
  late TaskKind? _kind = widget.kind;
  late DateTime _day = dayOf(widget.day);
  TimeBucket _bucket = TimeBucket.none;
  ClockTime? _at;
  String? _person;
  int? _personId;
  String _what = '';
  String? _listId;
  String? _listName;
  PulledTask? _heard;

  SayATask get _say => widget.say;

  @override
  void initState() {
    super.initState();
    _say.addListener(_onSay);
  }

  @override
  void dispose() {
    _say
      ..removeListener(_onSay)
      ..cancel()
      ..dispose();
    super.dispose();
  }

  void _onSay() {
    final task = _say.task;
    if (_say.phase == SayPhase.found && task != null && task != _heard) {
      _heard = task;
      _kind = task.kind;
      _person = task.person;
      _personId = task.personId;
      _what = task.what.trim();
      _day = task.day;
      _bucket = task.bucket;
      _at = task.at;
    }
    if (mounted) setState(() {});
  }

  Future<void> _listen() async {
    final services = Services.of(context);
    if (!services.readiness.isReady) {
      showToast(
        context,
        'Getting ready… ${services.readiness.percent}%. '
        'Pick a type for now.',
      );
      return;
    }
    final access = await services.askMic();
    if (!mounted) return;
    if (access != MicAccess.granted) {
      showToast(context, 'fieldr needs the microphone to hear you.');
      return;
    }
    await _say.listen();
  }

  Future<void> _toggleListen() =>
      _say.phase == SayPhase.listening ? _say.stop() : _listen();

  Future<void> _pickWho() async {
    final people = await Services.of(context).book.tasks.people();
    if (!mounted) return;
    final picked = await showSheet<Object>(
      context,
      (c) => _WhoList(people: people),
    );
    if (!mounted || picked == null) return;
    if (picked is Person) {
      setState(() {
        _person = picked.name;
        _personId = picked.id;
      });
    } else if (picked == _WhoList.someoneElse) {
      final name = await askText(context, title: 'Who', initial: _person ?? '');
      if (name != null && name.trim().isNotEmpty) {
        setState(() {
          _person = name.trim();
          _personId = null;
        });
      }
    } else {
      setState(() {
        _person = null;
        _personId = null;
      });
    }
  }

  Future<void> _editWhat() async {
    final what = await askText(
      context,
      title: _kind == TaskKind.other ? 'What to do' : 'What it’s about',
      initial: _what,
      maxLines: 2,
    );
    if (what != null) setState(() => _what = what.trim());
  }

  Future<void> _pickWhen() async {
    final picked = await showPickDay(
      context,
      selected: _day,
      choose: true,
      bucket: _bucket,
      at: _at,
    );
    if (picked == null) return;
    setState(() {
      _day = picked.day;
      _bucket = picked.bucket;
      _at = picked.at;
    });
  }

  Future<void> _pickTopics() async {
    final lists = await Services.of(context).book.lists();
    if (!mounted) return;
    final picked = await showSheet<Object>(
      context,
      (c) => _ListList(lists: lists),
    );
    if (!mounted || picked == null) return;
    setState(() {
      if (picked is TalkingPointList) {
        _listId = picked.id;
        _listName = picked.name;
      } else {
        _listId = null;
        _listName = null;
      }
    });
  }

  bool get _ready => _kind != null && (_what.isNotEmpty || _person != null);

  Future<void> _add() async {
    final services = Services.of(context);
    final kind = _kind!;
    final heard = _heard;
    final fromVoice = heard != null && heard.kind == kind;
    final channel = switch (kind) {
      TaskKind.call => Channel.call,
      TaskKind.message =>
        fromVoice ? heard.channel ?? Channel.text : Channel.text,
      _ => null,
    };
    await services.book.addTask(
      PulledTask(
        ref: 'T0',
        kind: kind,
        checkOnIt: fromVoice && heard.checkOnIt,
        person: _person,
        personId: _personId,
        day: _day,
        bucket: _bucket,
        at: _at,
        channel: channel,
        channelWhy: fromVoice ? heard.channelWhy : '',
        what: _what,
        why: fromVoice ? heard.why : '',
        checkThis: fromVoice && heard.checkThis && sameDay(heard.day, _day),
        listId: kind == TaskKind.visit || kind == TaskKind.call
            ? _listId
            : null,
        createdAt: services.now(),
        sources: const [],
      ),
    );
    if (!mounted) return;
    final where = addLabel(_day, services.now());
    Navigator.of(context).pop(true);
    showToast(context, 'Added to $where');
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final now = Services.of(context).now();
    final kind = _kind;
    final when = [
      fromToday(_day, now) == 'today' ? 'Today' : shortDay(_day),
      _at == null ? 'Anytime' : clockText(_at!),
    ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text('Add to your day', style: t.title)),
            RoundIconButton(
              icon: Icons.close,
              label: 'Close',
              onTap: () => Navigator.of(context).pop(),
            ),
          ],
        ),
        SizedBox(height: t.s20),
        _holdCard(t),
        SizedBox(height: t.s20),
        Row(
          children: [
            Expanded(child: Divider(color: t.line)),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: t.s12),
              child: Text('or pick a type', style: t.caption),
            ),
            Expanded(child: Divider(color: t.line)),
          ],
        ),
        SizedBox(height: t.s16),
        Row(
          children: [
            for (final (i, k) in TaskKind.values.indexed) ...[
              if (i > 0) SizedBox(width: t.s8),
              Expanded(child: _typeTile(t, k)),
            ],
          ],
        ),
        if (kind != null) ...[
          SizedBox(height: t.s16),
          Container(
            decoration: BoxDecoration(
              border: Border.all(color: t.line, width: t.hairline),
              borderRadius: BorderRadius.circular(t.rLg),
            ),
            child: Column(
              children: [
                FieldRow(
                  icon: Icons.person_outline,
                  label: 'Who',
                  value: _person ?? '',
                  onTap: _pickWho,
                ),
                FieldRow(
                  icon: Icons.notes,
                  label: 'What',
                  value: _what,
                  onTap: _editWhat,
                ),
                FieldRow(
                  icon: Icons.calendar_today_outlined,
                  label: 'When',
                  value: when,
                  onTap: _pickWhen,
                  last: kind != TaskKind.visit && kind != TaskKind.call,
                ),
                if (kind == TaskKind.visit || kind == TaskKind.call)
                  FieldRow(
                    icon: Icons.checklist,
                    label: kind == TaskKind.call ? 'Reminders' : 'Topics',
                    value: _listName ?? '+ Add talking points',
                    onTap: _pickTopics,
                    last: true,
                  ),
              ],
            ),
          ),
        ],
        SizedBox(height: t.s20),
        BlackButton(
          label: 'Add to ${addLabel(_day, now)}',
          icon: Icons.add,
          onTap: _ready ? _add : null,
        ),
      ],
    );
  }

  Widget _holdCard(Tokens t) {
    final phase = _say.phase;
    final heard = _say.heard;
    final listening = phase == SayPhase.listening;
    final line = switch (phase) {
      SayPhase.idle => '“Call Priya tomorrow at 9 about the loader return”',
      SayPhase.listening => heard.isEmpty ? 'Listening…' : '“$heard”',
      SayPhase.finding => 'Finding the task in “$heard”…',
      SayPhase.found => 'Heard “$heard”. Check it below, then tap Add.',
      SayPhase.noTask =>
        heard.isEmpty
            ? 'We didn’t catch that. Hold and try again.'
            : 'No task in “$heard”. Try again or pick a type.',
    };
    return Semantics(
      button: true,
      label: listening ? 'Done talking' : 'Hold and say it',
      child: GestureDetector(
        onTap: _toggleListen,
        onLongPressStart: (_) => _listen(),
        onLongPressEnd: (_) => _say.stop(),
        child: Card2(
          child: Row(
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: listening ? t.live : t.ink,
                  shape: BoxShape.circle,
                ),
                child: phase == SayPhase.finding
                    ? Padding(
                        padding: EdgeInsets.all(t.s16),
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: t.onInk,
                        ),
                      )
                    : Icon(
                        listening ? Icons.stop : Icons.mic_none,
                        color: t.onInk,
                      ),
              ),
              SizedBox(width: t.s16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      listening ? 'Listening' : 'Hold and say it',
                      style: t.rowTitle.copyWith(
                        fontWeight: FontWeight.w600,
                        fontSize: 17,
                      ),
                    ),
                    SizedBox(height: t.s2),
                    Text(line, style: t.secondary),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _typeTile(Tokens t, TaskKind k) {
    final on = _kind == k;
    return Tap(
      onTap: () => setState(() => _kind = k),
      label: k.label,
      child: Semantics(
        selected: on,
        child: AnimatedContainer(
          duration: motion(context, t.micro),
          height: 84,
          decoration: BoxDecoration(
            color: on ? t.ink : t.surface,
            borderRadius: BorderRadius.circular(t.rLg),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                k == TaskKind.other ? Icons.add : taskIcon(k),
                color: on ? t.onInk : t.ink,
              ),
              SizedBox(height: t.s6),
              FittedBox(
                child: Text(
                  k.label,
                  style: t.secondary.copyWith(
                    fontWeight: FontWeight.w500,
                    color: on ? t.onInk : t.ink,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WhoList extends StatelessWidget {
  const _WhoList({required this.people});

  static const String someoneElse = 'someone-else';
  static const String noOne = 'no-one';

  final List<Person> people;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Who', style: t.title),
        SizedBox(height: t.s12),
        for (final p in people)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Initials(name: p.name, size: 40),
            title: Text(p.name, style: t.rowTitle),
            subtitle: p.company.isEmpty
                ? (p.teammate ? Text('Teammate', style: t.caption) : null)
                : Text(p.company, style: t.caption),
            onTap: () => Navigator.of(context).pop(p),
          ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const IconTile(icon: Icons.edit_outlined),
          title: Text('Someone else', style: t.rowTitle),
          onTap: () => Navigator.of(context).pop(someoneElse),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const IconTile(icon: Icons.person_off_outlined),
          title: Text('No one', style: t.rowTitle),
          onTap: () => Navigator.of(context).pop(noOne),
        ),
      ],
    );
  }
}

class _ListList extends StatelessWidget {
  const _ListList({required this.lists});

  static const String none = 'none';

  final List<TalkingPointList> lists;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Talking points', style: t.title),
        SizedBox(height: t.s12),
        for (final l in lists)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const IconTile(icon: Icons.checklist),
            title: Text(l.name, style: t.rowTitle),
            subtitle: Text('${l.topics.length} topics', style: t.caption),
            onTap: () => Navigator.of(context).pop(l),
          ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const IconTile(icon: Icons.block),
          title: Text('None', style: t.rowTitle),
          onTap: () => Navigator.of(context).pop(none),
        ),
      ],
    );
  }
}
