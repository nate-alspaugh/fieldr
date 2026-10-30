import 'package:flutter/material.dart';

import '../app_services.dart';
import '../app_theme.dart';
import '../coverage_engine.dart';
import '../design_tokens.dart';
import '../entry_archive.dart';
import '../live_tasks.dart';
import '../note_models.dart';
import '../people.dart';
import '../widgets/parts.dart';
import 'follow_up_sheet.dart';
import 'item_sheets.dart';
import 'note_actions.dart';
import 'person_form.dart';
import 'transcript_screen.dart';

class SummaryScreen extends StatefulWidget {
  const SummaryScreen({super.key, required this.noteId});

  final String noteId;

  @override
  State<SummaryScreen> createState() => _SummaryScreenState();
}

class _SummaryScreenState extends State<SummaryScreen> {
  AppServices? _services;
  NoteDetail? _detail;
  List<TranscriptLine> _lines = const [];
  bool _missing = false;
  bool _editingBullets = false;
  List<TextEditingController> _bulletEdits = [];
  final Map<String, String> _nameChoice = {};
  final List<String> _resolved = [];
  Set<String> _known = const {};
  final Set<String> _notNow = {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final services = Services.of(context);
    if (_services == services) return;
    _services?.book.removeListener(_load);
    _services = services..book.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    _services?.book.removeListener(_load);
    _services?.playback.stop();
    for (final c in _bulletEdits) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final book = _services!.book;
    final detail = await book.detail(widget.noteId);
    final lines = await book.lines(widget.noteId);
    final known = {
      for (final p in await _services!.directory.store.people()) p.name.trim(),
    };
    if (!mounted) return;
    setState(() {
      _known = known;
      _detail = detail;
      _lines = lines;
      _missing = detail == null;
    });
  }

  String get _audioPath =>
      _services!.book.archive.fileOf(widget.noteId, EntryArchive.audioFile).path;

  void _playAt(int ms) =>
      _services!.playback.playFrom(_audioPath, Duration(milliseconds: ms));

  String? _sentenceFor(String? quote) {
    if (quote == null) return null;
    for (final line in _lines) {
      if (Quotes.verbatimFrom(quote, line.text) != null) return line.text;
    }
    return quote;
  }

  void _startBulletEdit(NoteDetail detail) {
    for (final c in _bulletEdits) {
      c.dispose();
    }
    _bulletEdits = [
      for (final b in detail.bullets) TextEditingController(text: b),
      if (detail.bullets.isEmpty) TextEditingController(),
    ];
    setState(() => _editingBullets = true);
  }

  Future<void> _saveBullets() async {
    await _services!.book.editBullets(
      widget.noteId,
      [for (final c in _bulletEdits) c.text],
    );
    if (mounted) setState(() => _editingBullets = false);
  }

  Future<void> _undo(PulledItem item) async {
    final book = _services!.book;
    await book.undoItem(widget.noteId, item);
    if (!mounted) return;
    showToast(
      context,
      'Removed ${item.title}',
      action: 'Bring back',
      onAction: () => book.restoreItem(item),
    );
  }

  Future<void> _edit(PulledItem item) async {
    final result = await editItemSheet(context, item: item, onPlay: _playAt);
    if (!mounted || result == null) return;
    switch (result) {
      case ItemChanged(:final item):
        await _services!.book.updateItem(item);
      case ItemRemoved():
        await _undo(item);
    }
  }

  Future<void> _resolve(NoteDetail detail, PulledItem item) async {
    final choice = _nameChoice[item.id] ?? item.title;
    final heard = heardName(item);
    final same = [
      for (final p in detail.flagged)
        if (heardName(p) == heard) p,
    ];
    final name = choice == someoneNew ? heard : choice;
    if (choice == someoneNew) {
      if (await _addPerson(heard, same) == null) return;
    }
    for (final p in same) {
      await _services!.book.updateItem(
        p.copyWith(title: name, checkThis: false),
      );
    }
    if (mounted) {
      setState(() => _resolved.add(
            choice == someoneNew
                ? 'Added $heard to your Directory'
                : 'Using $name for ${same.length} '
                    '${same.length == 1 ? 'item' : 'items'}',
          ));
    }
  }

  List<PulledItem> _newPeople(NoteDetail detail) {
    final seen = <String>{};
    return [
      for (final item in detail.livePulled)
        if (item.kind.isTask &&
            !item.checkThis &&
            (item.fields['who'] ?? '').trim().isNotEmpty &&
            !_known.contains(item.fields['who']!.trim()) &&
            !_notNow.contains(item.fields['who']!.trim()) &&
            seen.add(item.fields['who']!.trim()))
          item,
    ];
  }

  Future<int?> _addPerson(String name, List<PulledItem> items) async {
    final services = _services!;
    final company = _detail?.livePulled
            .where((p) => p.kind == PulledKind.company)
            .map((p) => p.title)
            .firstOrNull ??
        '';
    final first = items.firstOrNull;
    final edited = await showSheet<Person>(
      context,
      (_) => PersonForm(
        person: Person(
          name: name,
          company: company,
          origin: PersonOrigin.note,
          heard: first?.quote == null
              ? null
              : Heard(noteId: widget.noteId, quote: first!.quote!, atMs: first.atMs),
        ),
        adding: true,
      ),
    );
    if (edited == null || !mounted) return null;
    final tasks = [
      for (final item in items)
        if (LiveTasks.taskIdOf(item) case final id?)
          ?await services.book.tasks.task(id),
    ];
    final id = await services.directory.addHeard(edited, tasks: tasks);
    if (!mounted) return id;
    final person = await services.directory.store.person(id);
    if (!mounted || person == null) return id;
    showToast(
      context,
      'Added ${person.name} to your Directory',
      action: 'Save to phone',
      onAction: () => services.directory.saveToPhone(person),
    );
    return id;
  }

  Widget _newPersonCard(Tokens t, NoteDetail detail, PulledItem item) {
    final name = item.fields['who']!.trim();
    final same = [
      for (final p in detail.livePulled)
        if ((p.fields['who'] ?? '').trim() == name) p,
    ];
    return Container(
      padding: EdgeInsets.all(t.s16),
      decoration: BoxDecoration(
        color: t.bg,
        borderRadius: BorderRadius.circular(t.rXl),
        border: Border.all(color: t.ink, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.person_add_alt, color: t.ink),
              SizedBox(width: t.s12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('$name is new', style: t.bodyStrong),
                    Text(
                      'Not in your Directory or your phone’s contacts. Add them '
                      'so ${same.length == 1 ? 'this task links' : 'these ${same.length} tasks link'} '
                      'to them.',
                      style: t.caption,
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: t.s12),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: BlackButton(
                  label: 'Add to Directory',
                  icon: Icons.add,
                  onTap: () => _addPerson(name, same),
                ),
              ),
              SizedBox(width: t.s8),
              Expanded(
                flex: 2,
                child: GreyButton(
                  label: 'Not now',
                  onTap: () => setState(() => _notNow.add(name)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _followUp(NoteDetail detail) async {
    await showFollowUpSheet(context, detail: detail);
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final detail = _detail;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: t.gutter),
              child: TopBar(
                leading: RoundIconButton(
                  icon: Icons.chevron_left,
                  label: 'Back',
                  onTap: () => Navigator.of(context).maybePop(),
                ),
                title: 'Saved to Entries',
                trailing: detail == null
                    ? null
                    : RoundIconButton(
                        icon: Icons.more_horiz,
                        label: 'More',
                        onTap: () => showNoteMenu(context, detail),
                      ),
              ),
            ),
            Expanded(
              child: _missing
                  ? Padding(
                      padding: EdgeInsets.all(t.gutter),
                      child: const ErrorState(
                        message: 'This note couldn’t be found.',
                      ),
                    )
                  : detail == null
                      ? const LoadingState()
                      : _body(t, detail),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(Tokens t, NoteDetail detail) {
    final now = _services!.now();
    final playback = _services!.playback;
    return ListView(
      padding: EdgeInsets.fromLTRB(t.gutter, t.s8, t.gutter, t.s48),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (detail.titlePending)
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: t.s8),
                      child: const Placeholder2(width: 200, height: 26),
                    )
                  else
                    Text(detail.title, style: t.title),
                  SizedBox(height: t.s4),
                  Text(
                    '${dayText(detail.note.createdAt, now)}, '
                    '${timeOfDay(detail.note.createdAt)} · '
                    '${lengthText(detail.durationMs)}',
                    style: t.caption,
                  ),
                ],
              ),
            ),
            if (detail.topics.isNotEmpty)
              ScoreRing(
                covered: detail.coveredCount,
                total: detail.topics.length,
              ),
          ],
        ),
        SizedBox(height: t.s24),
        Row(
          children: [
            Expanded(child: Text('Summary', style: t.sectionTitle)),
            if (!_editingBullets && detail.summaryState != SummaryState.writing)
              TextLink(
                label: 'Edit',
                icon: Icons.edit_outlined,
                onTap: () => _startBulletEdit(detail),
              ),
          ],
        ),
        SizedBox(height: t.s8),
        _summaryCard(t, detail),
        SizedBox(height: t.s16),
        ListenableBuilder(
          listenable: playback,
          builder: (context, _) => _Player(
            playing: playback.playing && playback.path == _audioPath,
            position: playback.path == _audioPath
                ? playback.position
                : Duration.zero,
            length: Duration(milliseconds: detail.durationMs),
            error: playback.path == _audioPath ? playback.error : null,
            onToggle: () => playback.toggle(_audioPath),
          ),
        ),
        SizedBox(height: t.s24),
        Text('Pulled from this note', style: t.sectionTitle),
        Text(
          detail.livePulled.isEmpty
              ? 'Nothing pulled from this note.'
              : '${detail.taskCount} '
                  '${detail.taskCount == 1 ? 'task' : 'tasks'} · added '
                  'automatically, undo anything that’s off',
          style: t.caption,
        ),
        SizedBox(height: t.s12),
        for (final line in _resolved) ...[
          Card2(
            fill: t.accentSoft,
            child: Row(
              children: [
                Icon(Icons.check_circle_outline, color: t.accent, size: 18),
                SizedBox(width: t.s8),
                Expanded(
                  child: Text(line, style: t.small.copyWith(color: t.accent)),
                ),
              ],
            ),
          ),
          SizedBox(height: t.s12),
        ],
        for (final item in _firstOfEachName(detail.flagged)) ...[
          _whichCard(t, detail, item),
          SizedBox(height: t.s12),
        ],
        for (final item in _newPeople(detail)) ...[
          _newPersonCard(t, detail, item),
          SizedBox(height: t.s12),
        ],
        for (final item in detail.livePulled) ...[
          PulledItemRow(
            item: item,
            onTap: () => _edit(item),
            onUndo: () => _undo(item),
          ),
          SizedBox(height: t.s8),
        ],
        if (detail.missed.isNotEmpty) ...[
          SizedBox(height: t.s16),
          _missedCard(t, detail),
        ],
        if (detail.topics.isNotEmpty) ...[
          SizedBox(height: t.s24),
          Text('What you said', style: t.sectionTitle),
          SizedBox(height: t.s4),
          for (final (i, topic) in detail.topics.indexed)
            Container(
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: t.line, width: t.hairline),
                ),
              ),
              child: TopicRow(
                name: topic.name,
                mark: topic.isCovered ? TopicMark.covered : TopicMark.missed,
                atMs: topic.isCovered ? topic.atMs : null,
                line: topic.isCovered
                    ? (topic.quote == null
                        ? 'Marked covered by you'
                        : '“${_sentenceFor(topic.quote)}”')
                    : 'Not mentioned',
                lineColor: topic.isCovered ? t.muted : t.live,
                onTap: topic.atMs == null ? null : () => _playAt(topic.atMs!),
                onMarkTap: () => _services!.book.setTopicCovered(
                  widget.noteId,
                  i,
                  topic.isCovered == topic.covered ? !topic.isCovered : null,
                ),
              ),
            ),
        ],
      ],
    );
  }

  List<PulledItem> _firstOfEachName(List<PulledItem> flagged) {
    final seen = <String>{};
    return [
      for (final p in flagged)
        if (seen.add(heardName(p))) p,
    ];
  }

  Widget _summaryCard(Tokens t, NoteDetail detail) {
    final bullets = detail.bullets;
    Widget body;
    if (_editingBullets) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, c) in _bulletEdits.indexed) ...[
            TextField(
              key: Key('bullet-$i'),
              controller: c,
              maxLines: null,
              style: t.body,
              decoration: InputDecoration(
                fillColor: t.bg,
                hintText: 'Add a line',
              ),
            ),
            SizedBox(height: t.s8),
          ],
          Row(
            children: [
              TextLink(
                label: 'Add a line',
                icon: Icons.add,
                onTap: () => setState(
                  () => _bulletEdits.add(TextEditingController()),
                ),
              ),
              const Spacer(),
              TextLink(
                label: 'Cancel',
                color: t.muted,
                onTap: () => setState(() => _editingBullets = false),
              ),
              SizedBox(width: t.s16),
              TextLink(label: 'Save', color: t.accent, onTap: _saveBullets),
            ],
          ),
        ],
      );
    } else if (detail.summaryState == SummaryState.writing) {
      body = Column(
        key: const Key('summary-writing'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final w in [280.0, 230.0, 260.0]) ...[
            Placeholder2(width: w),
            SizedBox(height: t.s12),
          ],
          Text('Writing the summary…', style: t.caption),
        ],
      );
    } else if (bullets.isEmpty) {
      body = Text(
        'No summary for this note yet. Tap Edit to write one.',
        style: t.caption,
      );
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final b in bullets)
            Padding(
              padding: EdgeInsets.only(bottom: t.s8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('•  ', style: t.body),
                  Expanded(child: Text(b, style: t.body)),
                ],
              ),
            ),
        ],
      );
    }
    return Card2(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.graphic_eq, size: 14, color: t.muted),
              SizedBox(width: t.s6),
              Flexible(
                child: Text(
                  '${detail.title} · ${lengthText(detail.durationMs)}',
                  style: t.small,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          SizedBox(height: t.s12),
          body,
          SizedBox(height: t.s4),
          TextLink(
            label: 'Read full transcript',
            icon: Icons.play_circle_outline,
            onTap: () => Navigator.of(context).push(
              fieldrRoute<void>((_) => TranscriptScreen(noteId: widget.noteId)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _whichCard(Tokens t, NoteDetail detail, PulledItem item) {
    final heard = heardName(item);
    final count = detail.flagged.where((p) => heardName(p) == heard).length;
    final choice = _nameChoice[item.id] ?? item.title;
    return Container(
      padding: EdgeInsets.all(t.s16),
      decoration: BoxDecoration(
        color: t.bg,
        borderRadius: BorderRadius.circular(t.rXl),
        border: Border.all(color: t.ink, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.help_outline, color: t.live),
              SizedBox(width: t.s12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Which $heard did you mean?',
                      style: t.bodyStrong,
                    ),
                    Text(
                      'You said “$heard”'
                      '${item.atMs == null ? '' : ' at ${clockMs(item.atMs)}'}. '
                      '${item.choices.length} people match. We used the '
                      'best match.',
                      style: t.caption,
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: t.s12),
          NameChoices(
            choices: item.choices,
            best: item.choices.firstOrNull,
            selected: choice,
            onSelect: (c) => setState(() => _nameChoice[item.id] = c),
            newLabel: 'Add them to your Directory',
          ),
          SizedBox(height: t.s8),
          BlackButton(
            label: choice == someoneNew
                ? 'Add someone new'
                : 'Use $choice for $count ${count == 1 ? 'item' : 'items'}',
            icon: Icons.check,
            onTap: () => _resolve(detail, item),
          ),
        ],
      ),
    );
  }

  Widget _missedCard(Tokens t, NoteDetail detail) {
    final missed = detail.missed;
    return Card2(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.error_outline, size: 20, color: t.ink),
              SizedBox(width: t.s8),
              Expanded(
                child: Text(
                  missed.length == 1
                      ? 'You skipped “${missed.single.name}”'
                      : 'You skipped ${missed.length} topics',
                  style: t.bodyStrong,
                ),
              ),
            ],
          ),
          Padding(
            padding: EdgeInsets.only(left: t.s32, top: t.s4),
            child: Text(
              'Add a 20-second follow-up and we’ll attach it to this entry.',
              style: t.caption,
            ),
          ),
          SizedBox(height: t.s12),
          BlackButton(
            label: 'Record follow-up',
            icon: Icons.mic_none,
            onTap: () => _followUp(detail),
          ),
        ],
      ),
    );
  }
}

class _Player extends StatelessWidget {
  const _Player({
    required this.playing,
    required this.position,
    required this.length,
    required this.error,
    required this.onToggle,
  });

  final bool playing;
  final Duration position;
  final Duration length;
  final String? error;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final progress = length.inMilliseconds == 0
        ? 0.0
        : (position.inMilliseconds / length.inMilliseconds).clamp(0.0, 1.0);
    return Column(
      children: [
        Container(
          padding: EdgeInsets.all(t.s8),
          decoration: BoxDecoration(
            color: t.surface,
            borderRadius: BorderRadius.circular(t.rFull),
          ),
          child: Row(
            children: [
              RoundIconButton(
                icon: playing ? Icons.pause : Icons.play_arrow,
                label: playing ? 'Pause' : 'Play',
                fill: t.ink,
                color: t.onInk,
                onTap: onToggle,
              ),
              SizedBox(width: t.s12),
              Expanded(child: Waveform(progress: progress, bars: 30)),
              SizedBox(width: t.s12),
              Text(
                clockMs(
                  (position > Duration.zero ? position : length).inMilliseconds,
                ),
                style: t.meta,
              ),
              SizedBox(width: t.s8),
            ],
          ),
        ),
        if (error != null) ...[
          SizedBox(height: t.s8),
          ErrorState(message: error!),
        ],
      ],
    );
  }
}
