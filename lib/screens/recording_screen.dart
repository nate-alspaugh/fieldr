import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_services.dart';
import '../app_theme.dart';
import '../design_tokens.dart';
import '../diag_log.dart';
import '../note_models.dart';
import '../recording_control.dart';
import '../recording_session.dart';
import '../widgets/parts.dart';
import 'item_sheets.dart';
import 'summary_screen.dart';

class RecordingScreen extends StatefulWidget {
  const RecordingScreen({
    super.key,
    required this.list,
    this.lock,
    this.finishAfter,
    this.completesTask,
  });

  final TalkingPointList? list;
  final NoteLock? lock;
  final int? completesTask;
  final Future<void> Function()? finishAfter;

  @override
  State<RecordingScreen> createState() => _RecordingScreenState();
}

class _RecordingScreenState extends State<RecordingScreen> {
  RecordingSession? _session;
  AppServices? _services;
  late final RecordingControl _control =
      RecordingControl(onStopTapped: _onLockScreenStop);
  int _lastCovered = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_session != null) return;
    final services = _services = Services.of(context);
    services.facts?.hold();
    services.recording.value = true;
    final session = RecordingSession(
      speech: services.speech,
      engine: services.engine,
      book: services.book,
      list: widget.list,
      writer: services.noteWriter,
      readPulled: services.readPulled,
      lock: widget.lock,
      directory: services.directory,
      completesTask: widget.completesTask,
      control: _control,
      now: services.now,
    )..addListener(_onChange);
    _session = session;
    WidgetsBinding.instance.addPostFrameCallback((_) => _start(session));
  }

  @override
  void dispose() {
    final session = _session;
    if (session != null) {
      session.removeListener(_onChange);
      if (session.isOpen) session.discard();
      session.dispose();
    }
    _control.dispose();
    _services?.recording.value = false;
    _services?.facts?.release();
    super.dispose();
  }

  Future<void> _start(RecordingSession session) async {
    await session.start();
    final finishAfter = widget.finishAfter;
    if (finishAfter == null) return;
    await finishAfter();
    if (mounted && session.isOpen) await _finish();
  }

  void _onLockScreenStop() {
    if (mounted) _finish();
  }

  void _onChange() {
    final covered = _session!.coveredCount;
    if (covered > _lastCovered) HapticFeedback.lightImpact();
    _lastCovered = covered;
  }

  Future<void> _confirmDiscard() async {
    final session = _session!;
    if (!session.isOpen) return;
    final discard = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Discard this note?'),
        content: const Text(
          'The recording and anything pulled from it won’t be saved.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(c).pop(false),
            child: const Text('Keep recording'),
          ),
          TextButton(
            key: const Key('discard-confirm'),
            onPressed: () => Navigator.of(c).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: Tokens.of(c).live,
            ),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (discard != true || !mounted || !session.isOpen) return;
    await session.discard();
    if (mounted) _clearAbove().pop();
  }

  NavigatorState _clearAbove() {
    final route = ModalRoute.of(context);
    return Navigator.of(context)..popUntil((r) => r == route);
  }

  Future<void> _finish() async {
    final session = _session!;
    if (!session.isOpen) return;
    String? problem;
    try {
      if (await session.finish() == null) problem = 'Nothing was recorded.';
    } catch (e) {
      DiagLog.line('FNNOTE finish failed: $e');
      problem = session.savedNoteId == null
          ? 'This note couldn’t be saved.'
          : 'Saved the recording, but couldn’t finish the note.';
    }
    if (!mounted) return;
    if (problem != null) showToast(context, problem);
    final noteId = session.savedNoteId;
    if (noteId == null) {
      _clearAbove().pop();
      return;
    }
    await _clearAbove().pushReplacement(
      fieldrRoute<void>((_) => SummaryScreen(noteId: noteId)),
    );
  }

  Future<void> _pickName(PulledItem item) async {
    final choice = await pickNameSheet(context, item);
    if (choice != null) _session!.pickName(item, choice);
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final session = _session!;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmDiscard();
      },
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: ListenableBuilder(
            listenable: session,
            builder: (context, _) => Column(
              children: [
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: t.gutter),
                  child: TopBar(
                    leading: RoundIconButton(
                      icon: Icons.close,
                      label: 'Discard',
                      onTap: _confirmDiscard,
                    ),
                    title: session.companyName ??
                        widget.list?.name ??
                        'New note',
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: EdgeInsets.fromLTRB(
                      t.gutter,
                      t.s16,
                      t.gutter,
                      t.s32,
                    ),
                    children: [
                      if (session.hasList)
                        _CoverageHeader(session: session)
                      else
                        _NoListHeader(session: session),
                      if (session.isPaused) ...[
                        SizedBox(height: t.s16),
                        _PausedBanner(
                          forCall:
                              session.phase == RecordingPhase.callPaused,
                          onResume: session.resume,
                        ),
                      ],
                      SizedBox(height: t.s20),
                      _ListeningCard(session: session),
                      if (session.hasList) ...[
                        SizedBox(height: t.s16),
                        for (final topic in session.visibleTopics)
                          _liveTopicRow(t, session, topic),
                      ],
                      SizedBox(height: t.s24),
                      SectionHeader(
                        icon: Icons.auto_awesome_outlined,
                        title: 'Pulled from this note',
                        trailing: session.taskCount == 1
                            ? '1 task so far'
                            : '${session.taskCount} tasks so far',
                      ),
                      SizedBox(height: t.s12),
                      if (session.pulled.isEmpty)
                        Text(
                          'Tasks, people and companies show up here as you '
                          'mention them.',
                          style: t.caption,
                        ),
                      for (final item in session.pulled) ...[
                        PulledItemRow(
                          item: item,
                          showKind: false,
                          onTap: item.checkThis && item.choices.isNotEmpty
                              ? () => _pickName(item)
                              : null,
                        ),
                        SizedBox(height: t.s8),
                      ],
                    ],
                  ),
                ),
                _BottomBar(
                  session: session,
                  onFinish: _finish,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _liveTopicRow(Tokens t, RecordingSession session, LiveTopic topic) {
    final justNow = session.justNow == topic;
    final quote = topic.quote;
    return Container(
      decoration: BoxDecoration(
        border: justNow
            ? null
            : Border(bottom: BorderSide(color: t.line, width: t.hairline)),
      ),
      child: TopicRow(
        name: topic.topic.name,
        mark: topic.covered ? TopicMark.covered : TopicMark.pending,
        highlight: justNow,
        atMs: topic.covered ? topic.atMs : null,
        line: !topic.covered || quote == null
            ? 'Not mentioned yet'
            : (justNow
                ? 'Just now · “${snippet(quote)}”'
                : '“${snippet(quote)}”'),
      ),
    );
  }
}

class _CoverageHeader extends StatelessWidget {
  const _CoverageHeader({required this.session});

  final RecordingSession session;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final total = session.visibleTopics.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Text(
                '${session.coveredCount} of $total covered',
                style: t.display,
              ),
            ),
            Text('${session.list!.name} list', style: t.caption),
          ],
        ),
        SizedBox(height: t.s12),
        ProgressSegments(done: session.coveredCount, total: total),
      ],
    );
  }
}

class _NoListHeader extends StatelessWidget {
  const _NoListHeader({required this.session});

  final RecordingSession session;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    Widget stat(String value, String label) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(value, style: t.timer),
              Text(label, style: t.caption),
            ],
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('No list', style: t.display),
        SizedBox(height: t.s16),
        Row(
          children: [
            stat(timerText(session.elapsed), 'time'),
            stat('${session.wordCount}', 'words'),
            stat('${session.taskCount}', 'tasks'),
          ],
        ),
        SizedBox(height: t.s12),
        Card2(
          padding: EdgeInsets.symmetric(horizontal: t.s16, vertical: t.s4),
          child: Column(
            children: [
              FieldRow(
                icon: Icons.apartment_outlined,
                label: 'Company',
                value: session.companyName ?? '',
              ),
              FieldRow(
                icon: Icons.person_outline,
                label: 'Contact',
                value: session.contactName ?? '',
                last: true,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PausedBanner extends StatelessWidget {
  const _PausedBanner({required this.forCall, required this.onResume});

  final bool forCall;
  final VoidCallback onResume;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Card2(
      fill: t.ink,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.pause, color: t.onInk, size: 20),
              SizedBox(width: t.s8),
              Text(
                forCall ? 'Paused for a call' : 'Paused',
                style: t.sectionTitle.copyWith(color: t.onInk),
              ),
            ],
          ),
          SizedBox(height: t.s4),
          Text(
            forCall
                ? 'Picks up the same note when the call ends. Topics still '
                    'check off from what you already said.'
                : 'The timer and microphone are stopped. Topics still check '
                    'off from what you already said.',
            style: t.caption.copyWith(color: t.onInkMuted),
          ),
          SizedBox(height: t.s16),
          Tap(
            onTap: onResume,
            label: 'Resume',
            child: Container(
              height: 56,
              decoration: BoxDecoration(
                color: t.bg,
                borderRadius: BorderRadius.circular(t.rMd),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.mic_none, color: t.ink),
                  SizedBox(width: t.s8),
                  Text('Resume', style: t.sectionTitle),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ListeningCard extends StatelessWidget {
  const _ListeningCard({required this.session});

  final RecordingSession session;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final paused = session.isPaused;
    final current = session.currentLine;
    final previous = session.previousLine;
    final matched = session.justNow;
    return Card2(
      radius: t.r2Xl,
      padding: EdgeInsets.all(t.s20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                paused ? Icons.pause : Icons.graphic_eq,
                size: 16,
                color: t.muted,
              ),
              SizedBox(width: t.s8),
              MicroLabelText(
                session.phase == RecordingPhase.idle
                    ? 'Starting mic'
                    : (paused ? 'Paused' : 'Listening'),
              ),
            ],
          ),
          SizedBox(height: t.s12),
          if (previous.isNotEmpty) ...[
            Text(
              '…${snippet(previous, words: 12).replaceFirst('…', '')}',
              style: t.listening.copyWith(color: t.faint),
            ),
            SizedBox(height: t.s8),
          ],
          Text(
            current.isEmpty
                ? (session.phase == RecordingPhase.idle
                    ? 'Opening the mic…'
                    : 'Start talking. We’re listening.')
                : current,
            style: t.listening.copyWith(
              color: current.isEmpty ? t.muted : t.ink,
            ),
          ),
          if (matched != null) ...[
            SizedBox(height: t.s12),
            Container(
              padding: EdgeInsets.symmetric(horizontal: t.s12, vertical: t.s6),
              decoration: BoxDecoration(
                color: t.accentSoft,
                borderRadius: BorderRadius.circular(t.rFull),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.auto_awesome_outlined, size: 14, color: t.accent),
                  SizedBox(width: t.s6),
                  Flexible(
                    child: Text(
                      'Matched “${matched.topic.name}”',
                      style: t.small.copyWith(color: t.accent),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.session, required this.onFinish});

  final RecordingSession session;
  final VoidCallback onFinish;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final paused = session.isPaused;
    final finishing = session.phase == RecordingPhase.finishing;
    final live = session.phase == RecordingPhase.listening;
    return Container(
      color: t.surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(t.s24, t.s16, t.s24, t.s16),
          child: Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      RoundIconButton(
                        icon: paused ? Icons.mic_none : Icons.pause,
                        label: paused ? 'Resume' : 'Pause',
                        size: 52,
                        fill: t.bg,
                        onTap: finishing
                            ? null
                            : (paused ? session.resume : session.pause),
                      ),
                      SizedBox(height: t.s4),
                      Text(paused ? 'Resume' : 'Pause', style: t.small.copyWith(fontWeight: FontWeight.w400)),
                    ],
                  ),
                ),
              ),
              Tap(
                onTap: finishing ? null : onFinish,
                label: 'Finish note',
                child: Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: t.ink,
                    shape: BoxShape.circle,
                  ),
                  child: finishing
                      ? Padding(
                          padding: EdgeInsets.all(t.s20),
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: t.onInk,
                          ),
                        )
                      : Icon(Icons.check, size: 30, color: t.onInk),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      timerText(session.elapsed),
                      key: const Key('record-timer'),
                      style: t.timer,
                    ),
                    SizedBox(height: t.s2),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (live) ...[
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: t.live,
                              shape: BoxShape.circle,
                            ),
                          ),
                          SizedBox(width: t.s6),
                        ],
                        Text(
                          finishing
                              ? 'Saving'
                              : (session.phase == RecordingPhase.idle
                                  ? 'Starting'
                                  : (paused ? 'Paused' : 'Recording')),
                          style: t.small.copyWith(
                            fontWeight: FontWeight.w500,
                            color: live ? t.live : t.muted,
                          ),
                        ),
                      ],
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
}
