import 'package:flutter/material.dart';

import '../app_services.dart';
import '../app_theme.dart';
import '../brief_desk.dart';
import '../briefs.dart';
import '../design_tokens.dart';
import '../remembered.dart';
import '../tasks.dart';
import '../widgets/parts.dart';
import '../your_day.dart';
import 'day_parts.dart';
import 'task_page.dart';
import 'visit_prep_screen.dart';

IconData lineIcon(LineKind kind) => switch (kind) {
      LineKind.order => Icons.inventory_2_outlined,
      LineKind.place || LineKind.visit => Icons.place_outlined,
      LineKind.overdue => Icons.history,
      LineKind.open => Icons.push_pin_outlined,
      LineKind.idea => Icons.lightbulb_outline,
      LineKind.timing => Icons.timer_outlined,
      LineKind.call => Icons.call_outlined,
      LineKind.message => Icons.mail_outline,
    };

Future<void> openTask(BuildContext context, PulledTask task) =>
    Navigator.of(context).push(fieldrRoute<void>((_) =>
        task.kind == TaskKind.visit
            ? VisitPrepScreen(taskId: task.id!)
            : TaskPage(taskId: task.id!)));

Future<void> openBrief(BuildContext context, BriefOpen open) async {
  final services = Services.of(context);
  final navigator = Navigator.of(context);
  await services.briefs.markSeen(open);
  await navigator.push(fieldrRoute<void>(
    (_) => open.kind == BriefKind.morning
        ? MorningBriefScreen(at: _atFor(open, services.now()))
        : EndOfDayScreen(at: _atFor(open, services.now())),
    fullscreen: true,
  ));
}

DateTime _atFor(BriefOpen open, DateTime now) => sameDay(open.day, now)
    ? now
    : DateTime(open.day.year, open.day.month, open.day.day, now.hour, now.minute);

class _BriefFrame extends StatelessWidget {
  const _BriefFrame({
    required this.icon,
    required this.at,
    required this.headline,
    required this.children,
    required this.footer,
  });

  final IconData icon;
  final DateTime at;
  final String headline;
  final List<Widget> children;
  final List<Widget> footer;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.fromLTRB(t.s20, t.s40, t.s20, t.s24),
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: t.muted),
                SizedBox(width: t.s8),
                Flexible(
                  child: Text(
                    dateTimeLine(at),
                    style: t.secondary.copyWith(fontSize: 15),
                  ),
                ),
              ],
            ),
            SizedBox(height: t.s16),
            Text(
              headline,
              style: t.display.copyWith(
                fontSize: 42,
                height: 1.08,
                letterSpacing: -1.2,
              ),
            ),
            ...children,
            SizedBox(height: t.s32),
            ...footer,
          ],
        ),
      ),
    );
  }
}

class _LineRow extends StatelessWidget {
  const _LineRow({required this.line, this.leading, this.last = false, this.onTap});

  final BriefLine line;
  final Widget? leading;
  final bool last;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Tap(
      onTap: onTap,
      label: onTap == null ? null : line.title,
      child: Container(
        padding: EdgeInsets.symmetric(vertical: t.s16),
        decoration: BoxDecoration(
          border: last
              ? null
              : Border(bottom: BorderSide(color: t.line, width: t.hairline)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            leading ?? IconTile(icon: lineIcon(line.kind), size: 40),
            SizedBox(width: t.s16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(line.title, style: t.rowTitle.copyWith(fontSize: 17)),
                  SizedBox(height: t.s4),
                  Text(line.detail, style: t.secondary.copyWith(fontSize: 15)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class MorningBriefScreen extends StatefulWidget {
  const MorningBriefScreen({super.key, required this.at});

  final DateTime at;

  @override
  State<MorningBriefScreen> createState() => _MorningBriefScreenState();
}

class _MorningBriefScreenState extends State<MorningBriefScreen> {
  MorningBrief? _brief;
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    _load();
  }

  Future<void> _load() async {
    final brief =
        await Services.of(context).briefs.morning(widget.at, live: true);
    if (mounted) setState(() => _brief = brief);
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final brief = _brief;
    if (brief == null) return const Scaffold(body: LoadingState());
    final stop = brief.firstStop;
    return _BriefFrame(
      icon: Icons.wb_twilight,
      at: brief.at,
      headline: brief.greeting,
      footer: [
        BlackButton(
          label: 'Get going',
          icon: Icons.arrow_forward,
          iconAfter: true,
          height: 64,
          onTap: () => Navigator.of(context).pop(),
        ),
      ],
      children: [
        SizedBox(height: t.s16),
        Text(
          brief.lead,
          style: t.body.copyWith(fontSize: 19, height: 1.45, color: t.muted),
        ),
        SizedBox(height: t.s32),
        Card2(
          key: const Key('brief-stats'),
          radius: t.r2Xl,
          padding: EdgeInsets.symmetric(horizontal: t.s8, vertical: t.s20),
          child: IntrinsicHeight(
            child: Row(
              children: [
                _Stat(value: '${brief.visits}', label: 'Visits'),
                _StatDivider(),
                _Stat(value: '${brief.reachOuts}', label: 'Reach-outs'),
                if (brief.miles != null) ...[
                  _StatDivider(),
                  _Stat(
                    value: '~${brief.miles!.round()}',
                    unit: 'mi',
                    label: 'Driving',
                  ),
                ],
              ],
            ),
          ),
        ),
        if (stop != null) ...[
          SizedBox(height: t.s32),
          const MicroLabelText('FIRST STOP'),
          SizedBox(height: t.s16),
          Tap(
            onTap: () => openTask(context, stop.task),
            label: 'First stop ${stop.name}',
            child: Card2(
              radius: t.r2Xl,
              padding: EdgeInsets.all(t.s16),
              child: Row(
                children: [
                  _ClockTile(at: stop.task.at),
                  SizedBox(width: t.s16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          stop.name,
                          style: t.rowTitle.copyWith(
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (stop.line.isNotEmpty) ...[
                          SizedBox(height: t.s4),
                          Text(
                            stop.line,
                            style: t.secondary.copyWith(fontSize: 15),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
        if (brief.dontForget.isNotEmpty) ...[
          SizedBox(height: t.s32),
          const MicroLabelText('DON’T FORGET'),
          SizedBox(height: t.s4),
          for (final (i, line) in brief.dontForget.indexed)
            _LineRow(
              line: line,
              last: i == brief.dontForget.length - 1,
              onTap: line.taskId == null ? null : () => _openTask(line.taskId!),
            ),
        ],
        if (brief.yesterdayLine != null) ...[
          SizedBox(height: t.s24),
          Container(
            key: const Key('yesterday'),
            padding: EdgeInsets.all(t.s20),
            decoration: BoxDecoration(
              color: t.accentSoft,
              borderRadius: BorderRadius.circular(t.rXl),
            ),
            child: Row(
              children: [
                Icon(Icons.trending_up, color: t.accent),
                SizedBox(width: t.s16),
                Expanded(
                  child: Text(
                    brief.yesterdayLine!,
                    style: t.body.copyWith(color: t.accent, fontSize: 17),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _openTask(int id) async {
    final task = await Services.of(context).book.tasks.task(id);
    if (task != null && mounted) await openTask(context, task);
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label, this.unit});

  final String value;
  final String label;
  final String? unit;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Expanded(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: t.s12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text.rich(
              TextSpan(children: [
                TextSpan(text: value),
                if (unit != null)
                  TextSpan(
                    text: ' $unit',
                    style: t.secondary.copyWith(fontSize: 15),
                  ),
              ]),
              style: t.title.copyWith(fontSize: 30),
            ),
            SizedBox(height: t.s2),
            Text(label, style: t.secondary.copyWith(fontSize: 15)),
          ],
        ),
      ),
    );
  }
}

class _StatDivider extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Container(width: t.hairline, color: t.lineStrong);
  }
}

class _ClockTile extends StatelessWidget {
  const _ClockTile({required this.at});

  final ClockTime? at;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final text = at == null ? null : clockText(at!).split(' ');
    return Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(
        color: t.ink,
        borderRadius: BorderRadius.circular(t.rMd),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: text == null
            ? [Icon(Icons.place_outlined, color: t.onInk)]
            : [
                Text(
                  text.first,
                  style: t.timer.copyWith(color: t.onInk, fontSize: 17),
                ),
                Text(
                  text.last,
                  style: t.meta.copyWith(color: t.onInkMuted, fontSize: 10),
                ),
              ],
      ),
    );
  }
}

class EndOfDayScreen extends StatefulWidget {
  const EndOfDayScreen({super.key, required this.at});

  final DateTime at;

  @override
  State<EndOfDayScreen> createState() => _EndOfDayScreenState();
}

class _EndOfDayScreenState extends State<EndOfDayScreen> {
  EndOfDayBrief? _brief;
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    _load();
  }

  Future<void> _load() async {
    final brief = await Services.of(context).briefs.endOfDay(widget.at);
    if (mounted) setState(() => _brief = brief);
  }

  Future<void> _act(PulledTask task) async {
    await openTask(context, task);
    await _load();
  }

  Future<void> _openWin(int? id) async {
    if (id == null) return;
    final task = await Services.of(context).book.tasks.task(id);
    if (task != null && mounted) await openTask(context, task);
  }

  void _seeTomorrow() {
    final services = Services.of(context);
    final day = dayOf(widget.at);
    services.showDay.value = DateTime(day.year, day.month, day.day + 1);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final brief = _brief;
    if (brief == null) return const Scaffold(body: LoadingState());
    return _BriefFrame(
      icon: Icons.wb_twilight,
      at: brief.at,
      headline: brief.headline,
      footer: [
        BlackButton(
          label: 'See tomorrow',
          icon: Icons.arrow_forward,
          iconAfter: true,
          height: 64,
          onTap: _seeTomorrow,
        ),
        SizedBox(height: t.s8),
        Center(
          child: TextLink(
            label: 'Done for today',
            color: t.muted,
            onTap: () => Navigator.of(context).pop(),
          ),
        ),
      ],
      children: [
        SizedBox(height: t.s24),
        Container(
          key: const Key('done-card'),
          padding: EdgeInsets.all(t.s20),
          decoration: BoxDecoration(
            color: t.ink,
            borderRadius: BorderRadius.circular(t.r2Xl + 8),
          ),
          child: Row(
            children: [
              if (brief.total > 0) ...[
                ScoreRing(
                  covered: brief.done,
                  total: brief.total,
                  size: 88,
                  stroke: 8,
                  textSize: 26,
                  track: t.inkTile,
                  ink: t.onInk,
                ),
                SizedBox(width: t.s20),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      brief.doneLine,
                      style: t.heading.copyWith(color: t.onInk, fontSize: 20),
                    ),
                    for (final line in [?brief.topicsLine, ?brief.bestLine]) ...[
                      SizedBox(height: t.s4),
                      Text(
                        line,
                        style: t.body.copyWith(
                          color: t.onInkMuted,
                          fontSize: 15,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        if (brief.wins.isNotEmpty) ...[
          SizedBox(height: t.s32),
          const MicroLabelText('WINS'),
          SizedBox(height: t.s4),
          for (final (i, line) in brief.wins.indexed)
            _LineRow(
              line: line,
              last: i == brief.wins.length - 1,
              leading: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: t.accent,
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.check, color: t.onInk, size: 20),
              ),
              onTap: () => _openWin(line.taskId),
            ),
        ],
        if (brief.tryTomorrow.isNotEmpty) ...[
          SizedBox(height: t.s32),
          const MicroLabelText('TRY TOMORROW'),
          SizedBox(height: t.s4),
          for (final (i, line) in brief.tryTomorrow.indexed)
            _LineRow(line: line, last: i == brief.tryTomorrow.length - 1),
        ],
        for (final task in brief.stillOpen) ...[
          SizedBox(height: t.s16),
          Container(
            key: ValueKey('still-open-${task.id}'),
            padding: EdgeInsets.all(t.s16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(t.rXl),
              border: Border.all(color: t.lineStrong, width: t.hairline),
            ),
            child: Row(
              children: [
                Icon(taskIcon(task.kind, channel: task.channel), color: t.ink),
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
                        EndOfDayBrief.stillOpenLine,
                        style: t.secondary,
                      ),
                    ],
                  ),
                ),
                SizedBox(width: t.s8),
                SmallPill(
                  label: EndOfDayBrief.actionFor(task),
                  onTap: () => _act(task),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class BriefTimesSection extends StatefulWidget {
  const BriefTimesSection({super.key});

  @override
  State<BriefTimesSection> createState() => _BriefTimesSectionState();
}

class _BriefTimesSectionState extends State<BriefTimesSection> {
  BriefTimes? _times;
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    Services.of(context).briefs.times().then((v) {
      if (mounted) setState(() => _times = v);
    });
  }

  Future<void> _save(BriefTimes times) async {
    setState(() => _times = times);
    await Services.of(context).briefs.setTimes(times);
  }

  Future<void> _pick(BriefKind kind) async {
    final times = _times!;
    final c = times.of(kind);
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: c.hour, minute: c.minute),
    );
    if (picked == null || !mounted) return;
    final at = ClockTime(picked.hour, picked.minute);
    await _save(kind == BriefKind.morning
        ? times.copyWith(morning: at)
        : times.copyWith(endOfDay: at));
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final times = _times;
    if (times == null) return const SizedBox(height: 120);
    Widget timeRow(BriefKind kind) => Tap(
          key: Key('brief-time-${kind.name}'),
          onTap: times.on ? () => _pick(kind) : null,
          label: kind == BriefKind.morning ? 'Morning brief time' : 'End of day time',
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: t.s16),
            child: Opacity(
              opacity: times.on ? 1 : 0.45,
              child: Row(
                children: [
                  Icon(
                    kind == BriefKind.morning
                        ? Icons.wb_sunny_outlined
                        : Icons.wb_twilight,
                    color: t.ink,
                    size: 22,
                  ),
                  SizedBox(width: t.s12),
                  Expanded(
                    child: Text(
                      kind == BriefKind.morning ? 'Morning brief' : 'End of day',
                      style: t.rowTitle,
                    ),
                  ),
                  Text(clockText(times.of(kind)), style: t.bodyStrong),
                ],
              ),
            ),
          ),
        );
    return Column(
      key: const Key('settings-briefs'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader(title: 'Briefs'),
        SizedBox(height: t.s12),
        Card2(
          padding: EdgeInsets.symmetric(horizontal: t.s16, vertical: t.s4),
          child: Column(
            children: [
              Padding(
                padding: EdgeInsets.symmetric(vertical: t.s12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Morning brief and end of day', style: t.rowTitle),
                          SizedBox(height: t.s2),
                          Text(
                            'A notification at these times, and on your first '
                            'open in the morning or after 5 PM.',
                            style: t.caption,
                          ),
                        ],
                      ),
                    ),
                    SizedBox(width: t.s12),
                    Switch(
                      key: const Key('briefs-on'),
                      value: times.on,
                      activeThumbColor: t.bg,
                      activeTrackColor: t.ink,
                      onChanged: (on) => _save(times.copyWith(on: on)),
                    ),
                  ],
                ),
              ),
              Divider(height: t.hairline, thickness: t.hairline, color: t.line),
              timeRow(BriefKind.morning),
              Divider(height: t.hairline, thickness: t.hairline, color: t.line),
              timeRow(BriefKind.endOfDay),
            ],
          ),
        ),
      ],
    );
  }
}
