import 'package:flutter/material.dart';

import '../app_services.dart';
import '../design_tokens.dart';
import '../profile.dart';
import '../remembered.dart';
import '../tasks.dart';
import '../widgets/parts.dart';
import '../your_day.dart';

Future<StartPlace?> findStart(AppServices services, String label) async {
  if (!label.contains(RegExp(r'\d'))) return null;
  final spot = await services.directory.places.lookup(label.trim());
  return spot == null ? null : StartPlace(lat: spot.lat, lng: spot.lng);
}

String hoursText(WorkHours hours) =>
    '${clockText(hours.start)} – ${clockText(hours.end)}';

class FieldLabel extends StatelessWidget {
  const FieldLabel({super.key, required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: t.secondary.copyWith(fontWeight: FontWeight.w500)),
        SizedBox(height: t.s8),
        child,
      ],
    );
  }
}

class WorkHoursField extends StatelessWidget {
  const WorkHoursField({super.key, required this.hours, required this.onTap});

  final WorkHours hours;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Tap(
      onTap: onTap,
      label: 'Work hours: ${hoursText(hours)}',
      child: Container(
        constraints: BoxConstraints(minHeight: t.tapTarget),
        padding: EdgeInsets.symmetric(horizontal: t.s16, vertical: t.s12),
        decoration: BoxDecoration(
          color: t.surface,
          borderRadius: BorderRadius.circular(t.rLg),
        ),
        child: Row(
          children: [
            Icon(Icons.schedule, size: 20, color: t.muted),
            SizedBox(width: t.s12),
            Expanded(child: Text(hoursText(hours), style: t.body)),
            Icon(Icons.chevron_right, size: 18, color: t.faint),
          ],
        ),
      ),
    );
  }
}

Future<ClockTime?> pickClock(BuildContext context, ClockTime at) async {
  final picked = await showTimePicker(
    context: context,
    initialTime: TimeOfDay(hour: at.hour, minute: at.minute),
  );
  return picked == null ? null : ClockTime(picked.hour, picked.minute);
}

Future<WorkHours?> pickWorkHours(BuildContext context, WorkHours hours) =>
    showSheet<WorkHours>(context, (_) => _HoursSheet(hours: hours));

class _HoursSheet extends StatefulWidget {
  const _HoursSheet({required this.hours});

  final WorkHours hours;

  @override
  State<_HoursSheet> createState() => _HoursSheetState();
}

class _HoursSheetState extends State<_HoursSheet> {
  late WorkHours _hours = widget.hours;

  Future<void> _pick({required bool start}) async {
    final at = await pickClock(context, start ? _hours.start : _hours.end);
    if (at == null || !mounted) return;
    setState(() => _hours = start
        ? WorkHours(start: at, end: _hours.end)
        : WorkHours(start: _hours.start, end: at));
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Work hours', style: t.sectionTitle),
        SizedBox(height: t.s12),
        Card2(
          padding: EdgeInsets.zero,
          border: Border.all(color: t.line, width: t.hairline),
          fill: t.bg,
          child: Column(
            children: [
              FieldRow(
                key: const Key('hours-start'),
                icon: Icons.wb_sunny_outlined,
                label: 'Start',
                value: clockText(_hours.start),
                onTap: () => _pick(start: true),
              ),
              FieldRow(
                key: const Key('hours-end'),
                icon: Icons.nights_stay_outlined,
                label: 'End',
                value: clockText(_hours.end),
                onTap: () => _pick(start: false),
                last: true,
              ),
            ],
          ),
        ),
        if (!_hours.valid) ...[
          SizedBox(height: t.s12),
          const ErrorState(message: 'Your day has to end after it starts.'),
        ],
        SizedBox(height: t.s20),
        BlackButton(
          label: 'Save',
          onTap: _hours.valid ? () => Navigator.of(context).pop(_hours) : null,
        ),
      ],
    );
  }
}
