import 'package:flutter/material.dart';

import '../design_tokens.dart';
import '../task_calendar.dart';
import '../task_store.dart';
import '../tasks.dart';
import '../widgets/parts.dart';
import '../your_day.dart';

IconData taskIcon(TaskKind kind, {Channel? channel}) => switch (kind) {
  TaskKind.visit => Icons.place_outlined,
  TaskKind.call => Icons.call_outlined,
  TaskKind.message =>
    channel == Channel.email ? Icons.mail_outline : Icons.chat_bubble_outline,
  TaskKind.order => Icons.inventory_2_outlined,
  TaskKind.other => Icons.push_pin_outlined,
};

class SmallPill extends StatelessWidget {
  const SmallPill({
    super.key,
    required this.label,
    this.icon,
    this.onTap,
    this.dark = false,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final ink = dark ? t.onInk : t.ink;
    return Tap(
      onTap: onTap,
      label: label,
      child: Container(
        height: 36,
        padding: EdgeInsets.symmetric(horizontal: t.s12),
        decoration: BoxDecoration(
          color: dark ? t.ink : t.surface,
          borderRadius: BorderRadius.circular(t.rFull),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 16, color: ink),
              SizedBox(width: t.s6),
            ],
            Text(
              label,
              style: t.secondary.copyWith(
                fontWeight: FontWeight.w500,
                color: ink,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class Initials extends StatelessWidget {
  const Initials({
    super.key,
    required this.name,
    this.size = 44,
    this.dark = false,
  });

  final String name;
  final double size;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: dark ? t.ink : t.surface,
        shape: BoxShape.circle,
      ),
      child: Text(
        TaskText.initials(name),
        style: t.bodyStrong.copyWith(color: dark ? t.onInk : t.ink),
      ),
    );
  }
}

class TickCircle extends StatelessWidget {
  const TickCircle({
    super.key,
    required this.done,
    required this.onTap,
    required this.what,
  });

  final bool done;
  final VoidCallback onTap;
  final String what;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Tap(
      onTap: onTap,
      label: done ? 'Mark $what not done' : 'Mark $what done',
      child: SizedBox(
        width: 40,
        height: 40,
        child: Center(
          child: AnimatedContainer(
            duration: motion(context, t.standard),
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: done ? t.accent : Colors.transparent,
              border: done ? null : Border.all(color: t.faint, width: 1.5),
            ),
            child: done ? Icon(Icons.check, size: 18, color: t.onInk) : null,
          ),
        ),
      ),
    );
  }
}

class ClockColumn extends StatelessWidget {
  const ClockColumn({super.key, required this.at, this.faded = false});

  final ClockTime? at;
  final bool faded;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final at = this.at;
    return SizedBox(
      width: 56,
      child: at == null
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  clockText(at).split(' ').first,
                  style: t.dataStrong.copyWith(
                    fontSize: 16,
                    color: faded ? t.muted : t.ink,
                  ),
                ),
                Text(
                  clockText(at).split(' ').last,
                  style: t.meta.copyWith(fontSize: 11),
                ),
              ],
            ),
    );
  }
}

class TaskRow extends StatelessWidget {
  const TaskRow({
    super.key,
    required this.task,
    this.company,
    this.detail,
    this.onTap,
    this.onTick,
    this.trailing,
    this.last = false,
    this.showTime = true,
  });

  final PulledTask task;
  final String? company;
  final String? detail;
  final VoidCallback? onTap;
  final VoidCallback? onTick;
  final Widget? trailing;
  final bool last;
  final bool showTime;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final done = task.done;
    final title = TaskText.title(task, company: company);
    final subtitle = detail ?? TaskText.subtitle(task, company: company);
    final action = TaskText.action(task);
    final person = task.person;
    final leading =
        person != null &&
            (task.kind == TaskKind.call || task.kind == TaskKind.message)
        ? Initials(name: person)
        : IconTile(icon: taskIcon(task.kind, channel: task.channel), size: 44);
    return Tap(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(vertical: t.s16),
        decoration: BoxDecoration(
          border: last
              ? null
              : Border(
                  bottom: BorderSide(color: t.line, width: t.hairline),
                ),
        ),
        child: Opacity(
          opacity: done ? 0.55 : 1,
          child: Row(
            children: [
              if (showTime) ClockColumn(at: task.at, faded: done),
              leading,
              SizedBox(width: t.s16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            style: t.rowTitle.copyWith(fontSize: 17),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (task.yours) ...[
                          SizedBox(width: t.s8),
                          const _Tag('YOURS'),
                        ] else if (task.kind == TaskKind.order) ...[
                          SizedBox(width: t.s8),
                          const _Tag('ORDER'),
                        ],
                      ],
                    ),
                    SizedBox(height: t.s2),
                    Text(
                      subtitle,
                      style: t.secondary,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (task.checkThis && !done)
                      Padding(
                        padding: EdgeInsets.only(top: t.s2),
                        child: Row(
                          children: [
                            Icon(Icons.error_outline, size: 14, color: t.live),
                            SizedBox(width: t.s4),
                            Flexible(
                              child: Text(
                                'Check the day',
                                style: t.small.copyWith(color: t.live),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              SizedBox(width: t.s8),
              ?trailing,
              if (trailing == null && action != null && !done && onTap != null)
                SmallPill(
                  label: action,
                  icon: switch (task.kind) {
                    TaskKind.visit => Icons.assignment_outlined,
                    TaskKind.call => Icons.call_outlined,
                    TaskKind.order => Icons.send_outlined,
                    _ => taskIcon(task.kind, channel: task.channel),
                  },
                  onTap: onTap,
                ),
              if (trailing == null && onTick != null)
                TickCircle(done: done, onTap: onTick!, what: title),
            ],
          ),
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: t.s6, vertical: t.s2),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(t.rXs),
      ),
      child: Text(text, style: t.tag),
    );
  }
}

class DayDot extends StatelessWidget {
  const DayDot({super.key, required this.mark, this.onInk = false});

  final DayMark? mark;
  final bool onInk;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final mark = this.mark;
    final color = mark == null
        ? Colors.transparent
        : onInk
        ? t.onInk
        : mark.open == 0
        ? t.accent
        : t.ink;
    return Container(
      width: 6,
      height: 6,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

class WeekStrip extends StatelessWidget {
  const WeekStrip({
    super.key,
    required this.selected,
    required this.marks,
    required this.onPick,
  });

  final DateTime selected;
  final Map<DateTime, DayMark> marks;
  final ValueChanged<DateTime> onPick;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final start = weekStart(selected);
    return Row(
      children: [
        for (var i = 0; i < 7; i++)
          Expanded(
            child: Builder(
              builder: (context) {
                final day = DateTime(start.year, start.month, start.day + i);
                final on = sameDay(day, selected);
                return Semantics(
                  selected: on,
                  child: Tap(
                    onTap: () => onPick(day),
                    label: longDay(day),
                    child: Container(
                      height: 68,
                      margin: EdgeInsets.symmetric(horizontal: t.s2),
                      decoration: BoxDecoration(
                        color: on ? t.ink : Colors.transparent,
                        borderRadius: BorderRadius.circular(t.rMd),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            TaskCalendar.weekdays[day.weekday - 1][0],
                            style: t.small.copyWith(
                              fontWeight: FontWeight.w500,
                              color: on ? t.onInkMuted : t.muted,
                            ),
                          ),
                          SizedBox(height: t.s2),
                          Text(
                            '${day.day}',
                            style: t.dataStrong.copyWith(
                              fontSize: 20,
                              color: on ? t.onInk : t.ink,
                            ),
                          ),
                          SizedBox(height: t.s4),
                          DayDot(mark: marks[day], onInk: on),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}

class MonthPill extends StatelessWidget {
  const MonthPill({super.key, required this.month, required this.onTap});

  final DateTime month;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Tap(
      onTap: onTap,
      label: 'Pick a day, ${monthNames[month.month - 1]} ${month.year}',
      child: Container(
        height: 40,
        padding: EdgeInsets.symmetric(horizontal: t.s16),
        decoration: BoxDecoration(
          color: t.surface,
          borderRadius: BorderRadius.circular(t.rFull),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                '${monthNames[month.month - 1]} ${month.year}',
                style: t.body.copyWith(fontWeight: FontWeight.w500),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            SizedBox(width: t.s4),
            Icon(Icons.keyboard_arrow_down, size: 20, color: t.ink),
          ],
        ),
      ),
    );
  }
}
