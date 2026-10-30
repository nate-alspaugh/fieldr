import 'dart:io';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_services.dart';
import '../app_theme.dart';
import '../design_tokens.dart';
import '../diag_log.dart';
import '../entry_archive.dart';
import '../note_models.dart';
import '../remembered.dart';
import '../tasks.dart';
import '../visit_prep.dart';
import '../widgets/parts.dart';
import '../your_day.dart';
import 'day_parts.dart';
import 'list_editor_screen.dart';
import 'recording_screen.dart';
import 'summary_screen.dart';
import 'task_page.dart';
import 'worth_remembering.dart';

class VisitPrepScreen extends StatefulWidget {
  const VisitPrepScreen({super.key, required this.taskId});

  final int taskId;

  @override
  State<VisitPrepScreen> createState() => _VisitPrepScreenState();
}

class _VisitPrepScreenState extends State<VisitPrepScreen> {
  VisitPrep? _prep;
  List<ClientTip>? _tips;
  bool _writingTips = false;
  bool _loaded = false;
  bool _missing = false;
  AppServices? _services;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _services = Services.of(context);
    if (_loaded) return;
    _loaded = true;
    _services!.facts?.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    _services?.facts?.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final services = _services!;
    final prep = await VisitPrep.load(
      services.book,
      widget.taskId,
      now: services.now(),
    );
    if (!mounted) return;
    setState(() {
      _prep = prep;
      _missing = prep == null;
      if (prep != null && prep.tips != null) _tips ??= prep.tips!.tips;
    });
    if (prep != null && !prep.tipsFresh && !_writingTips) _writeTips(prep);
  }

  Future<void> _writeTips(VisitPrep prep) async {
    final services = _services!;
    final ask = await prep.tipAsk(services.book);
    final businessId = prep.business?.id;
    if (ask == null || businessId == null) return;
    setState(() => _writingTips = true);
    List<ClientTip>? tips;
    try {
      tips = await services.tipWriter.write(ask);
    } catch (e) {
      DiagLog.line('FNTIPS failed: $e');
    }
    if (tips != null && tips.isNotEmpty) {
      await services.book.archive.remembered.saveTips(
        businessId,
        TipsFor(notesKey: prep.tipsKey, tips: tips),
        at: services.now(),
      );
    }
    if (!mounted) return;
    setState(() {
      _writingTips = false;
      if (tips != null && tips.isNotEmpty) _tips = tips;
    });
  }

  Future<void> _start() async {
    final services = _services!;
    final prep = _prep!;
    final access = await services.askMic();
    if (!mounted) return;
    if (access != MicAccess.granted) {
      showToast(context, 'fieldr needs the microphone to record.');
      return;
    }
    await Navigator.of(context).push(
      fieldrRoute<void>(
        (_) => RecordingScreen(
          list: prep.list,
          lockedClient: prep.clientName ?? prep.name,
          completesTask: prep.task.done ? null : prep.task.id,
        ),
        fullscreen: true,
      ),
    );
    final task = await services.book.tasks.task(prep.task.id!);
    final noteId = task?.doneNote;
    final businessId = prep.business?.id;
    if (noteId != null && businessId != null) {
      await services.book.archive.directory
          .linkNote(noteId, businessId: businessId);
    }
    await _load();
  }

  Future<void> _directions() async {
    final b = _prep!.business!;
    final spot = b.spot;
    final query = Uri.encodeComponent(
      b.address.isNotEmpty ? '${b.name}, ${b.address}' : b.name,
    );
    final uri = Platform.isIOS || Platform.isMacOS
        ? Uri.parse(spot == null
            ? 'maps:?q=$query'
            : 'maps:?q=$query&ll=${spot.lat},${spot.lng}')
        : Uri.parse(spot == null
            ? 'geo:0,0?q=$query'
            : 'geo:${spot.lat},${spot.lng}?q=$query');
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && mounted) showToast(context, 'No maps app could open this.');
  }

  Future<void> _openTask(PulledTask t) async {
    await Navigator.of(context)
        .push(fieldrRoute<void>((_) => TaskPage(taskId: t.id!)));
    await _load();
  }

  Future<void> _editTopics() async {
    final list = _prep!.list;
    if (list == null) return;
    await Navigator.of(context)
        .push(fieldrRoute<void>((_) => ListEditorScreen(list: list)));
    await _load();
  }

  void _openNote(String noteId) => Navigator.of(context)
      .push(fieldrRoute<void>((_) => SummaryScreen(noteId: noteId)));

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final prep = _prep;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            TopBar(
              leading: RoundIconButton(
                icon: Icons.arrow_back,
                label: 'Back',
                onTap: () => Navigator.of(context).maybePop(),
              ),
              title: 'Visit prep',
            ),
            Expanded(
              child: prep == null
                  ? (_missing
                      ? const ErrorState(
                          message: 'This visit is gone. It may have been dismissed.',
                        )
                      : const LoadingState())
                  : _body(t, prep),
            ),
            if (prep != null)
              Container(
                padding: EdgeInsets.fromLTRB(t.gutter, t.s12, t.gutter, t.s16),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: t.line, width: t.hairline)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: BlackButton(
                        label: 'Start visit notes',
                        icon: Icons.mic_none,
                        height: 60,
                        onTap: _start,
                      ),
                    ),
                    if (prep.business != null) ...[
                      SizedBox(width: t.s12),
                      Tap(
                        onTap: _directions,
                        label: 'Directions',
                        child: Container(
                          width: 60,
                          height: 60,
                          decoration: BoxDecoration(
                            color: t.surface,
                            borderRadius: BorderRadius.circular(t.rMd),
                          ),
                          child: Icon(Icons.near_me_outlined, color: t.ink),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _body(Tokens t, VisitPrep prep) {
    final now = _services!.now();
    final countdown = VisitPrep.countdown(prep.task, now);
    final days = prep.daysSince(now);
    final past = prep.notes.where((n) => n.id != prep.task.doneNote).length;
    return ListView(
      padding: EdgeInsets.fromLTRB(t.gutter, t.s16, t.gutter, t.s32),
      children: [
        Row(
          children: [
            if (countdown != null) ...[
              Container(
                padding: EdgeInsets.symmetric(horizontal: t.s12, vertical: t.s4),
                decoration: BoxDecoration(
                  color: t.ink,
                  borderRadius: BorderRadius.circular(t.rFull),
                ),
                child: Text(
                  countdown,
                  style: t.microChip.copyWith(color: t.onInk, fontSize: 13),
                ),
              ),
              SizedBox(width: t.s8),
            ],
            if (prep.task.done) ...[
              Icon(Icons.check_circle, size: 16, color: t.accent),
              SizedBox(width: t.s4),
            ],
            Flexible(
              child: Text(
                VisitPrep.whenLabel(prep.task, now)!,
                style: t.secondary.copyWith(fontSize: 15),
              ),
            ),
          ],
        ),
        SizedBox(height: t.s8),
        Text(prep.name, style: t.title.copyWith(fontSize: 32)),
        if (prep.about.isNotEmpty) ...[
          SizedBox(height: t.s4),
          Text(prep.about, style: t.secondary.copyWith(fontSize: 15)),
        ],
        SizedBox(height: t.s24),
        Card2(
          key: const Key('prep-stats'),
          radius: t.r2Xl,
          padding: EdgeInsets.symmetric(vertical: t.s16),
          child: IntrinsicHeight(
            child: Row(
              children: [
                _PrepStat(
                  value: days == null ? '–' : '$days',
                  unit: days == 1 ? 'day' : 'days',
                  label: 'Since visit',
                ),
                const _Divider(),
                _PrepStat(
                  value: '$past',
                  unit: past == 1 ? 'visit' : 'visits',
                  label: 'Logged',
                ),
                const _Divider(),
                _PrepStat(
                  value: '${prep.openCount}',
                  unit: 'open',
                  label: 'Tasks',
                ),
              ],
            ),
          ),
        ),
        ..._lastTime(t, prep, now),
        ..._tasks(t, prep, now),
        ..._tipsSection(t, prep),
        if (prep.facts.isNotEmpty) ...[
          SizedBox(height: t.s32),
          WorthRemembering(
            facts: prep.facts,
            notes: prep.allNotes,
            onOpenNote: _openNote,
          ),
        ],
        ..._people(t, prep),
        ..._talkingPoints(t, prep),
      ],
    );
  }

  List<Widget> _lastTime(Tokens t, VisitPrep prep, DateTime now) {
    final last = prep.last;
    if (last == null) return const [];
    final bullets = prep.lastBullets;
    final audio = _services!.book.archive
        .fileOf(last.note.id, EntryArchive.audioFile)
        .path;
    final playback = _services!.playback;
    return [
      SizedBox(height: t.s32),
      SectionHeader(
        title: 'Last time',
        trailing: [
          monthDay(last.note.createdAt),
          if (prep.lastWith != null) 'with ${prep.lastWith}',
        ].join(' · '),
      ),
      SizedBox(height: t.s12),
      Tap(
        onTap: () => _openNote(last.note.id),
        label: 'Open the last note',
        child: Card2(
          key: const Key('last-time'),
          radius: t.r2Xl,
          padding: EdgeInsets.all(t.s20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.phone_android, size: 16, color: t.muted),
                  SizedBox(width: t.s8),
                  Flexible(
                    child: Text('Summarized from your notes', style: t.caption),
                  ),
                ],
              ),
              SizedBox(height: t.s12),
              if (bullets.isEmpty)
                Text(
                  last.summaryState == SummaryState.writing
                      ? 'Writing the summary…'
                      : snippet(last.transcript, words: 30),
                  style: t.body.copyWith(fontSize: 17),
                )
              else
                for (final b in bullets)
                  Padding(
                    padding: EdgeInsets.only(bottom: t.s12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('•  ', style: t.body.copyWith(fontSize: 17)),
                        Expanded(
                          child: Text(b, style: t.body.copyWith(fontSize: 17)),
                        ),
                      ],
                    ),
                  ),
              SizedBox(height: t.s4),
              ListenableBuilder(
                listenable: playback,
                builder: (context, _) {
                  final playing = playback.playing && playback.path == audio;
                  return Tap(
                    onTap: () => playback.toggle(audio),
                    label: playing ? 'Pause notes' : 'Play notes',
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          playing
                              ? Icons.pause_circle_outline
                              : Icons.play_circle_outline,
                          size: 22,
                          color: t.ink,
                        ),
                        SizedBox(width: t.s8),
                        Text(
                          '${playing ? 'Pause' : 'Play'} notes · '
                          '${lengthText(last.durationMs)}',
                          style: t.bodyStrong,
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    ];
  }

  List<Widget> _tasks(Tokens t, VisitPrep prep, DateTime now) {
    if (prep.tasks.isEmpty) return const [];
    return [
      SizedBox(height: t.s32),
      SectionHeader(
        title: 'Open tasks',
        trailing: [
          if (prep.clientName != null) 'For ${prep.clientName!.split(' ').first}',
          '${prep.openCount} open',
        ].join(' · '),
      ),
      for (final (i, task) in prep.tasks.indexed)
        _PrepTaskRow(
          key: ValueKey('prep-task-${task.id}'),
          task: task,
          line: VisitPrep.taskLine(task, now),
          last: i == prep.tasks.length - 1,
          onTap: () => _openTask(task),
        ),
    ];
  }

  List<Widget> _tipsSection(Tokens t, VisitPrep prep) {
    final tips = _tips;
    final past = prep.notes.where((n) => n.id != prep.task.doneNote).length;
    if ((tips == null || tips.isEmpty) && !_writingTips) return const [];
    return [
      SizedBox(height: t.s32),
      SectionHeader(
        title: 'Tips for this client',
        trailing: 'From your $past visit note${past == 1 ? '' : 's'}',
      ),
      SizedBox(height: t.s12),
      Container(
        key: const Key('tips'),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(t.r2Xl),
          border: Border.all(color: t.lineStrong, width: t.hairline),
        ),
        child: tips == null || tips.isEmpty
            ? Padding(
                padding: EdgeInsets.all(t.s20),
                child: Row(
                  children: [
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: t.muted,
                      ),
                    ),
                    SizedBox(width: t.s12),
                    Text('Reading your notes…', style: t.secondary),
                  ],
                ),
              )
            : Column(
                children: [
                  for (final (i, tip) in tips.indexed)
                    Container(
                      padding: EdgeInsets.all(t.s20),
                      decoration: BoxDecoration(
                        border: i == tips.length - 1
                            ? null
                            : Border(
                                bottom: BorderSide(
                                  color: t.line,
                                  width: t.hairline,
                                ),
                              ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          IconTile(
                            icon: switch (tip.kind) {
                              TipKind.timing => Icons.timer_outlined,
                              TipKind.person => Icons.person_outline,
                              TipKind.avoid => Icons.block,
                              TipKind.idea => Icons.lightbulb_outline,
                            },
                            dark: tip.kind == TipKind.avoid,
                            size: 40,
                          ),
                          SizedBox(width: t.s16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  tip.title,
                                  style: t.rowTitle.copyWith(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                SizedBox(height: t.s4),
                                Text(tip.detail, style: t.secondary),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
      ),
    ];
  }

  List<Widget> _people(Tokens t, VisitPrep prep) {
    if (prep.people.isEmpty || prep.business == null) return const [];
    return [
      SizedBox(height: t.s32),
      const SectionHeader(title: 'Who you’ll see'),
      SizedBox(height: t.s12),
      LayoutBuilder(
        builder: (context, box) {
          final width = (box.maxWidth - t.s12) / 2;
          return Wrap(
            spacing: t.s12,
            runSpacing: t.s12,
            children: [
              for (final p in prep.people)
                SizedBox(
                  width: width,
                  child: Card2(
                    radius: t.rXl,
                    padding: EdgeInsets.all(t.s12),
                    child: Row(
                      children: [
                        Initials(name: p.name, size: 40),
                        SizedBox(width: t.s12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                p.name,
                                style: t.rowTitle.copyWith(fontWeight: FontWeight.w600),
                                overflow: TextOverflow.ellipsis,
                              ),
                              if (p.role.isNotEmpty)
                                Text(
                                  p.role,
                                  style: t.caption,
                                  overflow: TextOverflow.ellipsis,
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    ];
  }

  List<Widget> _talkingPoints(Tokens t, VisitPrep prep) {
    if (prep.list == null) return const [];
    return [
      SizedBox(height: t.s32),
      Row(
        children: [
          Expanded(child: Text('Talking points', style: t.sectionTitle.copyWith(fontSize: 19))),
          TextLink(label: 'Edit', onTap: _editTopics),
        ],
      ),
      SizedBox(height: t.s8),
      Text(
        prep.topics.isEmpty
            ? 'No talking points on ${prep.list!.name} yet.'
            : 'These tick off automatically while you record your visit notes.',
        style: t.secondary,
      ),
      SizedBox(height: t.s12),
      Wrap(
        spacing: t.s8,
        runSpacing: t.s8,
        children: [
          for (final topic in prep.topics)
            ChipPill(
              label: topic.name,
              icon: Icons.radio_button_unchecked,
              iconColor: t.faint,
            ),
        ],
      ),
    ];
  }
}

class _PrepStat extends StatelessWidget {
  const _PrepStat({required this.value, required this.unit, required this.label});

  final String value;
  final String unit;
  final String label;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Expanded(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: t.s20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text.rich(
              TextSpan(children: [
                TextSpan(text: value),
                TextSpan(
                  text: ' $unit',
                  style: t.secondary.copyWith(fontSize: 15, color: t.muted),
                ),
              ]),
              style: t.title.copyWith(fontSize: 28),
            ),
            Text(label, style: t.caption),
          ],
        ),
      ),
    );
  }
}

class _Divider extends StatelessWidget {
  const _Divider();

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Container(width: t.hairline, color: t.lineStrong);
  }
}

class _PrepTaskRow extends StatelessWidget {
  const _PrepTaskRow({
    super.key,
    required this.task,
    required this.line,
    required this.last,
    required this.onTap,
  });

  final PulledTask task;
  final ({String text, bool late}) line;
  final bool last;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Tap(
      onTap: onTap,
      label: TaskText.title(task),
      child: Container(
        padding: EdgeInsets.symmetric(vertical: t.s16),
        decoration: BoxDecoration(
          border: last
              ? null
              : Border(bottom: BorderSide(color: t.line, width: t.hairline)),
        ),
        child: Opacity(
          opacity: task.done ? 0.55 : 1,
          child: Row(
            children: [
              IconTile(
                icon: task.done
                    ? Icons.task_outlined
                    : task.kind == TaskKind.other
                        ? Icons.description_outlined
                        : taskIcon(task.kind, channel: task.channel),
                size: 44,
              ),
              SizedBox(width: t.s16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      TaskText.title(task),
                      style: t.rowTitle.copyWith(fontSize: 17),
                    ),
                    SizedBox(height: t.s2),
                    Text(
                      line.text,
                      style: t.secondary.copyWith(
                        color: line.late ? t.live : null,
                      ),
                    ),
                  ],
                ),
              ),
              if (task.done)
                Text('Done', style: t.bodyStrong.copyWith(color: t.accent))
              else
                Icon(Icons.chevron_right, color: t.faint),
            ],
          ),
        ),
      ),
    );
  }
}
