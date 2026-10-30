import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../app_services.dart';
import '../design_tokens.dart';
import '../visit_calendar.dart';
import '../widgets/parts.dart';

class CalendarChoiceRow extends StatefulWidget {
  const CalendarChoiceRow({super.key, this.last = false});

  final bool last;

  @override
  State<CalendarChoiceRow> createState() => _CalendarChoiceRowState();
}

class _CalendarChoiceRowState extends State<CalendarChoiceRow> {
  ChosenCalendar? _chosen;
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    _load();
  }

  Future<void> _load() async {
    final chosen = await Services.of(context).calendar.chosen();
    if (mounted) setState(() => _chosen = chosen);
  }

  Future<void> _pick() async {
    await showSheet<void>(context, (_) => const CalendarChoiceSheet());
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final chosen = _chosen;
    return Tap(
      key: const Key('calendar-choice'),
      onTap: _pick,
      label: 'Calendar for visits',
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: t.s20, vertical: t.s20),
        decoration: BoxDecoration(
          border: widget.last
              ? null
              : Border(bottom: BorderSide(color: t.line, width: t.hairline)),
        ),
        child: Row(
          children: [
            Icon(Icons.event_available_outlined, color: t.muted),
            SizedBox(width: t.s16),
            Expanded(
              child: Text('Calendar', style: t.body.copyWith(color: t.muted)),
            ),
            if (chosen != null) ...[
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: t.affirmative.dark,
                  shape: BoxShape.circle,
                ),
              ),
              SizedBox(width: t.s8),
            ],
            Flexible(
              child: Text(
                chosen == null ? 'Not synced' : '${chosen.name} · synced',
                style: t.body,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            SizedBox(width: t.s8),
            Icon(Icons.chevron_right, color: t.faint),
          ],
        ),
      ),
    );
  }
}

class CalendarChoiceSheet extends StatelessWidget {
  const CalendarChoiceSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text('Calendar for visits', style: t.title)),
            RoundIconButton(
              icon: Icons.close,
              label: 'Close',
              onTap: () => Navigator.of(context).pop(),
            ),
          ],
        ),
        SizedBox(height: t.s8),
        Text(
          calendarChoiceWhy,
          style: t.secondary.copyWith(fontSize: 16),
        ),
        SizedBox(height: t.s20),
        CalendarChoices(
          onChoose: (calendar) async {
            await Services.of(context).calendar.choose(calendar);
            if (context.mounted) Navigator.of(context).pop();
          },
        ),
      ],
    );
  }
}

const String calendarChoiceWhy =
    'Visits you plan go into this calendar. Move or delete one there '
    'and Your Day follows. Nothing else in your calendar is changed.';

class CalendarChoices extends StatefulWidget {
  const CalendarChoices({super.key, required this.onChoose});

  final ValueChanged<ChosenCalendar?> onChoose;

  @override
  State<CalendarChoices> createState() => _CalendarChoicesState();
}

class _CalendarChoicesState extends State<CalendarChoices> {
  List<PhoneCalendarInfo>? _calendars;
  ChosenCalendar? _chosen;
  bool _denied = false;
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    _load();
  }

  Future<void> _load() async {
    final sync = Services.of(context).calendar;
    final allowed = await sync.phone.ask();
    final calendars = allowed ? await sync.phone.calendars() : const <PhoneCalendarInfo>[];
    final chosen = await sync.chosen();
    if (!mounted) return;
    setState(() {
      _denied = !allowed;
      _calendars = calendars;
      _chosen = chosen;
    });
  }

  void _pick(ChosenCalendar? calendar) {
    setState(() => _chosen = calendar);
    widget.onChoose(calendar);
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final calendars = _calendars;
    final chosen = _chosen;
    if (calendars == null) return const LoadingState();
    if (_denied) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'fieldr can’t see your calendars yet.',
            style: t.heading,
          ),
          SizedBox(height: t.s16),
          BlackButton(
            label: 'Open settings',
            icon: Icons.settings_outlined,
            onTap: () => openAppSettings(),
          ),
          SizedBox(height: t.s8),
          Center(child: TextLink(label: 'Try again', onTap: _load)),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (calendars.isEmpty)
          Text(
            'This phone has no calendar fieldr can write to.',
            style: t.body.copyWith(color: t.muted),
          ),
        for (final c in calendars)
          _Choice(
            key: ValueKey('calendar-${c.id}'),
            title: c.name,
            detail: c.account,
            selected: chosen?.id == c.id,
            onTap: () => _pick(ChosenCalendar(id: c.id, name: c.name)),
          ),
        _Choice(
          key: const ValueKey('calendar-none'),
          title: 'Don’t sync visits',
          detail: 'Visits stay in fieldr only',
          selected: chosen == null,
          onTap: () => _pick(null),
        ),
      ],
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({
    super.key,
    required this.title,
    required this.detail,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String detail;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Tap(
      onTap: onTap,
      label: title,
      child: Container(
        padding: EdgeInsets.symmetric(vertical: t.s16),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: t.line, width: t.hairline)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: t.rowTitle),
                  if (detail.isNotEmpty) Text(detail, style: t.caption),
                ],
              ),
            ),
            Icon(
              selected ? Icons.radio_button_checked : Icons.radio_button_off,
              color: selected ? t.ink : t.faint,
            ),
          ],
        ),
      ),
    );
  }
}
