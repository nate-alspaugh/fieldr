import 'package:flutter/material.dart';

import '../app_services.dart';
import '../app_theme.dart';
import '../design_tokens.dart';
import '../directory.dart';
import '../nearest_order.dart';
import '../note_models.dart';
import '../task_store.dart';
import '../tasks.dart';
import '../visit_places.dart';
import '../widgets/parts.dart';
import '../your_day.dart';
import 'add_to_day_sheet.dart';
import 'day_parts.dart';
import 'nearest_sheet.dart';
import 'pick_day_sheet.dart';
import 'recording_screen.dart';
import 'settings_screen.dart';
import 'summary_screen.dart';
import 'task_page.dart';
import 'visit_prep_screen.dart';

class YourDayScreen extends StatefulWidget {
  const YourDayScreen({super.key});

  @override
  State<YourDayScreen> createState() => _YourDayScreenState();
}

class _YourDayScreenState extends State<YourDayScreen> {
  DateTime? _day;
  DayPlan? _plan;
  Map<DateTime, DayMark> _marks = const {};
  Map<int, String> _companies = const {};
  Map<int, VisitPlace> _places = const {};
  MapSpot? _here;
  Map<String, NoteSummary> _notes = const {};
  List<NoteSummary> _dayNotes = const [];
  Set<StartStep> _started = const {};
  String _rep = '';
  AppServices? _services;
  int _loads = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final services = Services.of(context);
    if (_services == services) return;
    _services?.book.removeListener(_load);
    _services?.showDay.removeListener(_showAsked);
    _services = services;
    services.book.addListener(_load);
    services.showDay.addListener(_showAsked);
    _day ??= dayOf(services.now());
    _load();
  }

  @override
  void dispose() {
    _services?.book.removeListener(_load);
    _services?.showDay.removeListener(_showAsked);
    super.dispose();
  }

  void _showAsked() {
    final day = _services?.showDay.value;
    if (day == null) return;
    _services!.showDay.value = null;
    _show(day);
  }

  DateTime get _today => dayOf(_services!.now());

  Future<void> _load() async {
    final services = _services!;
    final book = services.book;
    final day = _day!;
    final load = ++_loads;
    final tasks = await book.tasks.onDay(day);
    final overdue = await book.tasks.overdue(_today);
    final start = weekStart(day);
    final marks = await book.tasks.marks(
      start,
      DateTime(start.year, start.month, start.day + 6),
    );
    final people = await book.tasks.people();
    final notes = await book.summaries();
    final started = await book.startSteps();
    final rep = await book.repName() ?? '';
    final places = await VisitPlace.of(book.archive.directory, [
      for (final t in tasks)
        if (t.kind == TaskKind.visit) t,
    ]);
    if (!mounted || load != _loads) return;
    setState(() {
      _plan = DayPlan.of(
        day: day,
        now: services.now(),
        tasks: tasks,
        overdue: overdue,
      );
      _marks = marks;
      _companies = {
        for (final p in people)
          if (p.id != null && p.company.isNotEmpty) p.id!: p.company,
      };
      _notes = {for (final n in notes) n.id: n};
      _dayNotes = [
        for (final n in notes)
          if (sameDay(n.createdAt, day)) n,
      ];
      _started = started;
      _rep = rep;
      _places = places;
    });
    if (sameDay(day, _today) && places.values.any((p) => p.spot != null)) {
      final here = await services.whereabouts.here();
      if (mounted && load == _loads && here != null) setState(() => _here = here);
    }
  }

  List<PulledTask> get _openVisits => [
    for (final t in [?_plan?.upNext, ...?_plan?.timed, ...?_plan?.anytime])
      if (t.kind == TaskKind.visit) t,
  ];

  Future<void> _nearestFirst() async {
    final services = _services!;
    final here = await services.whereabouts.here(ask: true);
    if (!mounted) return;
    if (here != null) setState(() => _here = here);
    final used = await showNearestFirst(
      context,
      here: here,
      stops: [
        for (final v in _openVisits)
          RouteStop(task: v, name: _title(v), spot: _places[v.id]?.spot),
      ],
    );
    if (!used || !mounted) return;
    final calendar = await services.calendar.chosen();
    if (!mounted) return;
    showToast(
      context,
      calendar == null ? 'Visit times moved' : 'Visit times moved · calendar updated',
    );
  }

  Future<void> _directions(PulledTask task) async {
    final place = _places[task.id];
    final opened = await _services!.whereabouts.directions(
      name: _title(task),
      spot: place?.spot,
      address: place?.address ?? '',
    );
    if (!opened && mounted) {
      showToast(context, 'No address for this visit yet.');
    }
  }

  String _title(PulledTask task) =>
      TaskText.title(task, company: _company(task));

  String? _milesTo(PulledTask task) {
    final here = _here, spot = _places[task.id]?.spot;
    if (here == null || spot == null) return null;
    return MapSpot.miles(here.milesTo(spot));
  }

  void _show(DateTime day) {
    setState(() => _day = dayOf(day));
    _load();
  }

  Future<void> _pickDay() async {
    final picked = await showPickDay(context, selected: _day!);
    if (!mounted || picked == null) return;
    _show(picked.day);
    if (picked.action == PickDayAction.add) await _add(day: picked.day);
  }

  Future<void> _add({DateTime? day, TaskKind? kind}) async {
    await showAddToDay(context, day: day ?? _day!, kind: kind);
  }

  Future<void> _open(PulledTask task) async {
    await Navigator.of(
      context,
    ).push(
      fieldrRoute<void>(
        (_) => task.kind == TaskKind.visit
            ? VisitPrepScreen(taskId: task.id!)
            : TaskPage(taskId: task.id!),
      ),
    );
  }

  Future<void> _tick(PulledTask task) async {
    final book = _services!.book;
    if (task.done) {
      await book.reopenTask(task.id!);
    } else {
      await book.tickTask(task.id!);
    }
  }

  Future<void> _addOverdueToDay(PulledTask task) async {
    final picked = await showPickDay(
      context,
      selected: _today,
      choose: true,
      bucket: task.bucket,
      at: task.at,
    );
    if (picked == null || !mounted) return;
    await _services!.book.moveTask(
      task.id!,
      picked.day,
      bucket: picked.bucket,
      at: picked.at,
    );
    if (!mounted) return;
    showToast(context, 'Moved to ${addLabel(picked.day, _services!.now())}');
  }

  Future<void> _recordVisit(PulledTask task) async {
    final services = _services!;
    final access = await services.askMic();
    if (!mounted) return;
    if (access != MicAccess.granted) {
      showToast(context, 'fieldr needs the microphone to record.');
      return;
    }
    final lists = await services.book.lists();
    final list =
        lists.where((l) => l.id == task.listId).firstOrNull ??
        lists.where((l) => l.isDefault).firstOrNull;
    if (!mounted) return;
    await Navigator.of(context).push(
      fieldrRoute<void>(
        (_) => RecordingScreen(list: list, completesTask: task.id),
        fullscreen: true,
      ),
    );
  }

  static bool _ahead(PulledTask task, DateTime now) =>
      task.at!.hour * 60 + task.at!.minute >= now.hour * 60 + now.minute;

  String? _company(PulledTask task) =>
      _places[task.id]?.company ??
      (task.personId == null ? null : _companies[task.personId]);

  String? _openDetail(PulledTask task) {
    final miles = task.kind == TaskKind.visit ? _milesTo(task) : null;
    if (miles == null) return null;
    return 'Visit · $miles';
  }

  String? _doneDetail(PulledTask task) {
    final note = _notes[task.doneNote];
    if (task.kind != TaskKind.visit || note == null) return null;
    return [
      'Visit',
      if (note.hasList) '${note.covered}/${note.total} covered',
      if (note.taskCount > 0)
        '${note.taskCount} new item${note.taskCount == 1 ? '' : 's'}',
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final plan = _plan;
    final day = _day!;
    final now = _services!.now();
    final isToday = sameDay(day, now);
    return SafeArea(
      child: ListView(
        padding: EdgeInsets.fromLTRB(t.gutter, t.s24, t.gutter, 120),
        children: [
          Text(
            isToday ? longDay(day) : '${longDay(day)} · ${fromToday(day, now)}',
            style: t.secondary.copyWith(fontSize: 15),
          ),
          SizedBox(height: t.s4),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Your day',
                  style: t.display.copyWith(fontSize: 40),
                ),
              ),
              RoundIconButton(
                icon: Icons.add,
                label: 'Add to your day',
                size: 52,
                onTap: _add,
              ),
              SizedBox(width: t.s12),
              Tap(
                onTap: () => Navigator.of(
                  context,
                ).push(fieldrRoute<void>((_) => const SettingsScreen())),
                label: 'Settings',
                child: Container(
                  width: 52,
                  height: 52,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: t.ink,
                    shape: BoxShape.circle,
                  ),
                  child: _rep.trim().isEmpty
                      ? Icon(Icons.person_outline, color: t.onInk)
                      : Text(
                          _rep.trim()[0].toUpperCase(),
                          style: t.heading.copyWith(color: t.onInk),
                        ),
                ),
              ),
            ],
          ),
          SizedBox(height: t.s20),
          Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: MonthPill(month: day, onTap: _pickDay),
                ),
              ),
              if (isToday) ...[
                RoundIconButton(
                  icon: Icons.chevron_left,
                  label: 'Previous week',
                  fill: Colors.transparent,
                  onTap: () =>
                      _show(DateTime(day.year, day.month, day.day - 7)),
                ),
                RoundIconButton(
                  icon: Icons.chevron_right,
                  label: 'Next week',
                  fill: Colors.transparent,
                  onTap: () =>
                      _show(DateTime(day.year, day.month, day.day + 7)),
                ),
              ] else
                SmallPill(
                  label: 'Back to today',
                  icon: Icons.undo,
                  dark: true,
                  onTap: () => _show(now),
                ),
            ],
          ),
          SizedBox(height: t.s16),
          WeekStrip(selected: day, marks: _marks, onPick: _show),
          SizedBox(height: t.s20),
          if (plan == null)
            const LoadingState()
          else if (plan.isEmpty && isToday)
            ..._emptyToday(t)
          else
            ..._planned(t, plan, now),
        ],
      ),
    );
  }

  List<Widget> _planned(Tokens t, DayPlan plan, DateTime now) {
    final past = plan.when == DayWhen.past;
    final isToday = plan.when == DayWhen.today;
    final upNext = plan.upNext;
    final sections = <Widget>[
      if (plan.total > 0)
        Row(
          children: [
            Text(
              isToday || past
                  ? '${plan.done.length} of ${plan.total} done'
                  : '${plan.total} planned',
              style: t.bodyStrong.copyWith(fontSize: 17),
            ),
            const Spacer(),
            Flexible(
              child: Text(
                plan.counts,
                style: t.secondary,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        )
      else
        Padding(
          padding: EdgeInsets.symmetric(vertical: t.s16),
          child: Text(
            past ? 'Nothing was planned' : 'Nothing planned yet',
            style: t.heading,
          ),
        ),
      if (upNext != null) ...[SizedBox(height: t.s20), _upNext(t, upNext, now)],
      ..._section(
        t,
        !isToday
            ? 'Planned'
            : plan.timed.every((x) => _ahead(x, now))
            ? 'Later today'
            : 'Today',
        plan.timed,
        nearest: isToday && _openVisits.length > 1,
      ),
      ..._section(
        t,
        'Anytime',
        plan.anytime,
        showTime: false,
        nearest: isToday && _openVisits.length > 1 && plan.timed.isEmpty,
      ),
      ..._section(t, 'Done', plan.done),
    ];
    return [
      Opacity(
        opacity: past ? 0.55 : 1,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: sections,
        ),
      ),
      if (plan.overdue.isNotEmpty) ..._overdue(t, plan.overdue),
      if (past && _dayNotes.isNotEmpty) ..._notesOfDay(t, now),
      if (!past) ...[
        SizedBox(height: t.s24),
        Tap(
          onTap: () => _add(day: plan.day),
          label: 'Add a visit, call or message to ${monthDay(plan.day)}',
          child: Container(
            height: 56,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(t.rLg),
              border: Border.all(color: t.lineStrong, width: 1.5),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.add, size: 20, color: t.muted),
                SizedBox(width: t.s8),
                Flexible(
                  child: Text(
                    'Add a visit, call or message to '
                    '${isToday ? 'today' : monthDay(plan.day)}',
                    style: t.body.copyWith(color: t.muted),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ];
  }

  List<Widget> _section(
    Tokens t,
    String title,
    List<PulledTask> tasks, {
    bool showTime = true,
    bool nearest = false,
  }) {
    if (tasks.isEmpty) return const [];
    return [
      SizedBox(height: t.s24),
      if (nearest)
        Row(
          children: [
            Expanded(child: SectionHeader(title: title)),
            SmallPill(
              key: const Key('nearest-first'),
              label: 'Nearest first',
              icon: Icons.near_me_outlined,
              onTap: _nearestFirst,
            ),
          ],
        )
      else
        SectionHeader(title: title),
      for (final (i, task) in tasks.indexed)
        TaskRow(
          key: ValueKey('task-${task.id}'),
          task: task,
          company: _company(task),
          detail: task.done ? _doneDetail(task) : _openDetail(task),
          showTime: showTime,
          last: i == tasks.length - 1,
          onTap: () => _open(task),
          onTick: () => _tick(task),
        ),
    ];
  }

  Widget _upNext(Tokens t, PulledTask task, DateTime now) {
    final at = task.at;
    final minutes = at == null
        ? null
        : at.hour * 60 + at.minute - (now.hour * 60 + now.minute);
    final company = _company(task);
    final title = TaskText.title(task, company: company);
    return Card2(
      key: const Key('up-next'),
      padding: EdgeInsets.all(t.s24),
      radius: t.r2Xl,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: MicroLabelText(
                  at == null
                      ? 'UP NEXT · ANYTIME'
                      : 'UP NEXT · ${clockText(at)}',
                ),
              ),
              if (minutes != null)
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: t.s12,
                    vertical: t.s4,
                  ),
                  decoration: BoxDecoration(
                    color: t.ink,
                    borderRadius: BorderRadius.circular(t.rFull),
                  ),
                  child: Text(
                    minutes < 60
                        ? 'in $minutes min'
                        : 'in ${minutes ~/ 60} h ${minutes % 60} min',
                    style: t.microChip.copyWith(color: t.onInk, fontSize: 13),
                  ),
                ),
            ],
          ),
          SizedBox(height: t.s16),
          Row(
            children: [
              Expanded(child: Text(title, style: t.title)),
              SizedBox(width: t.s8),
              TickCircle(done: false, onTap: () => _tick(task), what: title),
            ],
          ),
          SizedBox(height: t.s4),
          Text(
            [
              if (task.person != null && company != null)
                'Visit with ${task.person}'
              else
                'Visit',
              if (task.what.isNotEmpty && company == null) task.what.trim(),
              ?_milesTo(task),
              if (_places[task.id]?.address.isNotEmpty == true)
                _places[task.id]!.address,
            ].join(' · '),
            style: t.secondary.copyWith(fontSize: 15),
          ),
          if (task.checkThis) ...[
            SizedBox(height: t.s4),
            Text('Check the day', style: t.small.copyWith(color: t.live)),
          ],
          SizedBox(height: t.s20),
          Row(
            children: [
              Expanded(
                child: BlackButton(
                  label: 'Prep for visit',
                  icon: Icons.assignment_outlined,
                  onTap: () => _open(task),
                ),
              ),
              SizedBox(width: t.s12),
              Tap(
                onTap: () => _recordVisit(task),
                label: 'Record this visit',
                child: Container(
                  width: 56,
                  height: 52,
                  decoration: BoxDecoration(
                    color: t.bg,
                    borderRadius: BorderRadius.circular(t.rMd),
                  ),
                  child: Icon(Icons.mic_none, color: t.ink),
                ),
              ),
              SizedBox(width: t.s8),
              Tap(
                onTap: () => _directions(task),
                label: 'Directions to $title',
                child: Container(
                  key: const Key('up-next-directions'),
                  width: 56,
                  height: 52,
                  decoration: BoxDecoration(
                    color: t.bg,
                    borderRadius: BorderRadius.circular(t.rMd),
                  ),
                  child: Icon(Icons.near_me_outlined, color: t.ink),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  List<Widget> _overdue(Tokens t, List<PulledTask> tasks) => [
    SizedBox(height: t.s24),
    SectionHeader(title: 'Overdue', trailing: '${tasks.length}'),
    for (final task in tasks)
      Container(
        key: ValueKey('overdue-${task.id}'),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: t.line, width: t.hairline),
          ),
        ),
        padding: EdgeInsets.only(bottom: t.s12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TaskRow(
              task: task,
              company: _company(task),
              detail:
                  'Was due ${shortDay(task.day)}'
                  '${task.at == null ? '' : ' · ${clockText(task.at!)}'}',
              showTime: false,
              last: true,
              trailing: const SizedBox.shrink(),
              onTap: () => _open(task),
            ),
            Padding(
              padding: const EdgeInsets.only(left: 60),
              child: Wrap(
                spacing: t.s8,
                runSpacing: t.s8,
                children: [
                  SmallPill(
                    label: 'Dismiss',
                    icon: Icons.close,
                    onTap: () => _services!.book.dismissTask(task.id!),
                  ),
                  SmallPill(
                    label: 'Add to a day',
                    icon: Icons.calendar_today_outlined,
                    onTap: () => _addOverdueToDay(task),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
  ];

  List<Widget> _notesOfDay(Tokens t, DateTime now) => [
    SizedBox(height: t.s24),
    const SectionHeader(title: 'Notes from this day'),
    SizedBox(height: t.s8),
    for (final note in _dayNotes)
      Padding(
        padding: EdgeInsets.only(bottom: t.s8),
        child: Tap(
          onTap: () => Navigator.of(
            context,
          ).push(fieldrRoute<void>((_) => SummaryScreen(noteId: note.id))),
          label: note.title,
          child: Card2(
            child: Row(
              children: [
                IconTile(icon: Icons.article_outlined, fill: t.bg),
                SizedBox(width: t.s12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(note.title, style: t.rowTitle),
                      Text(
                        [
                          timeOfDay(note.createdAt),
                          lengthText(note.durationMs),
                          if (note.hasList)
                            '${note.covered}/${note.total} covered',
                        ].join(' · '),
                        style: t.caption,
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: t.faint),
              ],
            ),
          ),
        ),
      ),
  ];

  List<Widget> _emptyToday(Tokens t) {
    final allStarted = _started.length == StartStep.values.length;
    return [
      if (!allStarted) ...[
        Card2(
          key: const Key('getting-started'),
          padding: EdgeInsets.symmetric(horizontal: t.s20, vertical: t.s8),
          radius: t.r2Xl,
          child: Column(
            children: [
              for (final (i, step) in StartStep.values.indexed)
                Container(
                  padding: EdgeInsets.symmetric(vertical: t.s16),
                  decoration: BoxDecoration(
                    border: i == StartStep.values.length - 1
                        ? null
                        : Border(
                            bottom: BorderSide(
                              color: t.lineStrong,
                              width: t.hairline,
                            ),
                          ),
                  ),
                  child: Semantics(
                    checked: _started.contains(step),
                    child: Row(
                      children: [
                        CheckDot(
                          state: _started.contains(step)
                              ? TopicMark.covered
                              : TopicMark.pending,
                          size: 28,
                        ),
                        SizedBox(width: t.s16),
                        Expanded(
                          child: Text(
                            step.label,
                            style: t.heading.copyWith(
                              fontWeight: FontWeight.w400,
                              color: _started.contains(step) ? t.ink : t.faint,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        SizedBox(height: t.s32),
      ],
      Text('Nothing planned yet', style: t.title.copyWith(fontSize: 24)),
      SizedBox(height: t.s12),
      Text(
        'Add today’s visits and the people you need to reach. Give each a few '
        'talking points, and we’ll check them off as you say them.',
        style: t.body.copyWith(color: t.muted, fontSize: 17),
      ),
      SizedBox(height: t.s24),
      const MicroLabelText('QUICK ADD'),
      SizedBox(height: t.s12),
      Wrap(
        spacing: t.s8,
        runSpacing: t.s8,
        children: [
          ChipPill(
            label: 'Add a visit',
            onTap: () => _add(kind: TaskKind.visit),
          ),
          ChipPill(
            label: 'Call or message',
            onTap: () => _add(kind: TaskKind.call),
          ),
          ChipPill(
            label: 'Something else',
            onTap: () => _add(kind: TaskKind.other),
          ),
        ],
      ),
      SizedBox(height: t.s32),
      BlackButton(label: 'Plan your day', icon: Icons.add, onTap: _add),
    ];
  }
}
