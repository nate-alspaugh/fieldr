import 'package:flutter/material.dart';

import '../app_services.dart';
import '../design_tokens.dart';
import '../task_calendar.dart';
import '../task_store.dart';
import '../tasks.dart';
import '../widgets/parts.dart';
import '../your_day.dart';
import 'day_parts.dart';

enum PickDayAction { open, add, use }

class PickedDay {
  const PickedDay(
    this.day,
    this.action, {
    this.bucket = TimeBucket.none,
    this.at,
  });

  final DateTime day;
  final PickDayAction action;
  final TimeBucket bucket;
  final ClockTime? at;
}

Future<PickedDay?> showPickDay(
  BuildContext context, {
  required DateTime selected,
  bool choose = false,
  TimeBucket bucket = TimeBucket.none,
  ClockTime? at,
}) => showSheet<PickedDay>(
  context,
  (_) =>
      PickDaySheet(selected: selected, choose: choose, bucket: bucket, at: at),
);

class PickDaySheet extends StatefulWidget {
  const PickDaySheet({
    super.key,
    required this.selected,
    this.choose = false,
    this.bucket = TimeBucket.none,
    this.at,
  });

  final DateTime selected;
  final bool choose;
  final TimeBucket bucket;
  final ClockTime? at;

  @override
  State<PickDaySheet> createState() => _PickDaySheetState();
}

class _PickDaySheetState extends State<PickDaySheet> {
  late DateTime _day = dayOf(widget.selected);
  late DateTime _month = DateTime(_day.year, _day.month);
  late TimeBucket _bucket = widget.bucket;
  late ClockTime? _at = widget.at;
  Map<DateTime, DayMark> _marks = const {};
  List<PulledTask> _preview = const [];
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    _load();
  }

  DateTime get _gridStart => weekStart(_month);

  Future<void> _load() async {
    final store = Services.of(context).book.tasks;
    final start = _gridStart;
    final marks = await store.marks(
      start,
      DateTime(start.year, start.month, start.day + 41),
    );
    final preview = await store.onDay(_day);
    if (!mounted) return;
    setState(() {
      _marks = marks;
      _preview = preview;
    });
  }

  void _showMonth(DateTime month) {
    setState(() => _month = DateTime(month.year, month.month));
    _load();
  }

  void _pick(DateTime day) {
    setState(() {
      _day = day;
      if (day.month != _month.month || day.year != _month.year) {
        _month = DateTime(day.year, day.month);
      }
    });
    _load();
  }

  Future<void> _setTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _at?.hour ?? 9, minute: _at?.minute ?? 0),
    );
    if (picked == null) return;
    setState(() {
      _bucket = TimeBucket.saidTime;
      _at = ClockTime(picked.hour, picked.minute);
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final now = Services.of(context).now();
    final today = dayOf(now);
    final past = _day.isBefore(today);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text('Pick a day', style: t.title)),
            SmallPill(label: 'Today', onTap: () => _pick(today)),
          ],
        ),
        SizedBox(height: t.s16),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (var i = 0; i < 6; i++)
                Builder(
                  builder: (context) {
                    final m = DateTime(today.year, today.month + i);
                    return Padding(
                      padding: EdgeInsets.only(right: t.s8),
                      child: ChipPill(
                        label: TaskCalendar.months[m.month - 1],
                        selected:
                            m.year == _month.year && m.month == _month.month,
                        onTap: () => _showMonth(m),
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
        SizedBox(height: t.s16),
        Row(
          children: [
            RoundIconButton(
              icon: Icons.chevron_left,
              label: 'Previous month',
              onTap: () => _showMonth(DateTime(_month.year, _month.month - 1)),
            ),
            Expanded(
              child: Text(
                '${monthNames[_month.month - 1]} ${_month.year}',
                textAlign: TextAlign.center,
                style: t.heading,
              ),
            ),
            RoundIconButton(
              icon: Icons.chevron_right,
              label: 'Next month',
              onTap: () => _showMonth(DateTime(_month.year, _month.month + 1)),
            ),
          ],
        ),
        SizedBox(height: t.s12),
        _grid(t, today),
        SizedBox(height: t.s12),
        _legend(t),
        SizedBox(height: t.s16),
        if (widget.choose) _times(t) else _previewCard(t, now, past),
        SizedBox(height: t.s16),
        if (widget.choose)
          BlackButton(
            label: 'Use ${shortDay(_day)}',
            onTap: past
                ? null
                : () => Navigator.of(context).pop(
                    PickedDay(
                      _day,
                      PickDayAction.use,
                      bucket: _bucket,
                      at: _at,
                    ),
                  ),
          )
        else
          Row(
            children: [
              if (!past) ...[
                Expanded(
                  child: GreyButton(
                    label: 'Add to ${monthDay(_day)}',
                    icon: Icons.add,
                    onTap: () => Navigator.of(
                      context,
                    ).pop(PickedDay(_day, PickDayAction.add)),
                  ),
                ),
                SizedBox(width: t.s12),
              ],
              Expanded(
                child: BlackButton(
                  label: 'Open ${monthDay(_day)}',
                  icon: Icons.arrow_forward,
                  onTap: () => Navigator.of(
                    context,
                  ).pop(PickedDay(_day, PickDayAction.open)),
                ),
              ),
            ],
          ),
      ],
    );
  }

  Widget _grid(Tokens t, DateTime today) {
    final start = _gridStart;
    return Column(
      children: [
        Row(
          children: [
            for (final w in TaskCalendar.weekdays)
              Expanded(
                child: Text(
                  w[0],
                  textAlign: TextAlign.center,
                  style: t.small.copyWith(fontWeight: FontWeight.w500),
                ),
              ),
          ],
        ),
        SizedBox(height: t.s8),
        for (var row = 0; row < 6; row++)
          Row(
            children: [
              for (var col = 0; col < 7; col++)
                Expanded(
                  child: Builder(
                    builder: (context) {
                      final day = DateTime(
                        start.year,
                        start.month,
                        start.day + row * 7 + col,
                      );
                      final inMonth = day.month == _month.month;
                      final on = sameDay(day, _day);
                      final isToday = sameDay(day, today);
                      return Tap(
                        onTap: () => _pick(day),
                        label: longDay(day),
                        child: Container(
                          height: 48,
                          margin: EdgeInsets.all(t.s2),
                          decoration: BoxDecoration(
                            color: on ? t.ink : Colors.transparent,
                            borderRadius: BorderRadius.circular(t.rMd),
                            border: isToday && !on
                                ? Border.all(color: t.ink, width: 1.5)
                                : null,
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                '${day.day}',
                                style: t.dataStrong.copyWith(
                                  fontSize: 17,
                                  color: on
                                      ? t.onInk
                                      : inMonth
                                      ? t.ink
                                      : t.faint,
                                ),
                              ),
                              SizedBox(height: t.s2),
                              DayDot(mark: _marks[day], onInk: on),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
      ],
    );
  }

  Widget _legend(Tokens t) {
    Widget dot(Color c) => Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(color: c, shape: BoxShape.circle),
    );
    return Row(
      children: [
        dot(t.ink),
        SizedBox(width: t.s6),
        Text('Planned', style: t.caption),
        SizedBox(width: t.s16),
        dot(t.accent),
        SizedBox(width: t.s6),
        Text('Done', style: t.caption),
        SizedBox(width: t.s16),
        Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(
            border: Border.all(color: t.ink, width: 1.5),
            borderRadius: BorderRadius.circular(t.rXs),
          ),
        ),
        SizedBox(width: t.s6),
        Text('Today', style: t.caption),
      ],
    );
  }

  Widget _previewCard(Tokens t, DateTime now, bool past) {
    final plan = DayPlan.of(day: _day, now: now, tasks: _preview);
    final rows = plan.all;
    return Opacity(
      opacity: past ? 0.55 : 1,
      child: Card2(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text(shortDay(_day), style: t.sectionTitle)),
                Text(
                  rows.isEmpty
                      ? 'Nothing planned'
                      : past
                      ? '${plan.done.length} of ${rows.length} done'
                      : '${rows.length} planned',
                  style: t.caption,
                ),
              ],
            ),
            for (final (i, task) in rows.take(3).indexed)
              TaskRow(task: task, last: i == rows.take(3).length - 1),
            if (rows.length > 3)
              Padding(
                padding: EdgeInsets.only(top: t.s8),
                child: Text('and ${rows.length - 3} more', style: t.caption),
              ),
          ],
        ),
      ),
    );
  }

  Widget _times(Tokens t) {
    final options = <(String, TimeBucket)>[
      ('Anytime', TimeBucket.none),
      ('Before lunch · 10 AM', TimeBucket.beforeLunch),
      ('Afternoon · 2 PM', TimeBucket.afternoon),
      ('End of day · 4 PM', TimeBucket.endOfDay),
    ];
    return Wrap(
      spacing: t.s8,
      runSpacing: t.s8,
      children: [
        for (final (label, bucket) in options)
          ChipPill(
            label: label,
            selected: _bucket == bucket,
            onTap: () => setState(() {
              _bucket = bucket;
              _at = TimeBucket.fixed[bucket];
            }),
          ),
        ChipPill(
          label: _bucket == TimeBucket.saidTime && _at != null
              ? clockText(_at!)
              : 'Set a time',
          icon: Icons.schedule,
          selected: _bucket == TimeBucket.saidTime,
          onTap: _setTime,
        ),
      ],
    );
  }
}
