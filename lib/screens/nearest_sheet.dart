import 'package:flutter/material.dart';

import '../app_services.dart';
import '../design_tokens.dart';
import '../directory.dart';
import '../nearest_order.dart';
import '../widgets/parts.dart';
import '../your_day.dart';

Future<bool> showNearestFirst(
  BuildContext context, {
  required List<RouteStop> stops,
  required MapSpot? here,
}) async =>
    await showSheet<bool>(
      context,
      (_) => NearestSheet(stops: stops, here: here),
    ) ??
    false;

class NearestSheet extends StatefulWidget {
  const NearestSheet({super.key, required this.stops, required this.here});

  final List<RouteStop> stops;
  final MapSpot? here;

  @override
  State<NearestSheet> createState() => _NearestSheetState();
}

class _NearestSheetState extends State<NearestSheet> {
  List<RouteStop>? _manual;
  bool _saving = false;

  NearestPlan _plan(DateTime now) => NearestOrder.plan(
        stops: widget.stops,
        now: now,
        here: widget.here,
        manual: _manual,
      );

  void _drag(NearestPlan plan, int from, int to) {
    final loose = [
      for (final s in plan.stops)
        if (!s.fixed) s.stop,
    ];
    final fixedCount = plan.stops.length - loose.length;
    final a = from - fixedCount;
    final b = to - fixedCount;
    if (a < 0 || b < 0) return;
    loose.insert(b.clamp(0, loose.length - 1), loose.removeAt(a));
    setState(() => _manual = loose);
  }

  Future<void> _use(NearestPlan plan) async {
    setState(() => _saving = true);
    final book = Services.of(context).book;
    for (final s in plan.stops) {
      if (!s.moved) continue;
      final task = s.stop.task;
      await book.moveTask(task.id!, task.day, bucket: task.bucket, at: s.to);
    }
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final now = Services.of(context).now();
    final plan = _plan(now);
    final fixedCount = plan.stops.where((s) => s.fixed).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Nearest first', style: t.display.copyWith(fontSize: 36)),
                  SizedBox(height: t.s4),
                  Text(
                    '${widget.here == null ? 'From your first visit' : 'From where you are now'}'
                    ' · ${timeOfDay(now)}',
                    style: t.secondary.copyWith(fontSize: 17),
                  ),
                ],
              ),
            ),
            RoundIconButton(
              icon: Icons.close,
              label: 'Close',
              onTap: () => Navigator.of(context).pop(false),
            ),
          ],
        ),
        SizedBox(height: t.s20),
        _Savings(plan: plan),
        SizedBox(height: t.s12),
        ReorderableListView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          onReorderItem: (from, to) => _drag(plan, from, to),
          children: [
            for (final (i, s) in plan.stops.indexed)
              _StopRow(
                key: ValueKey('stop-${s.stop.task.id}'),
                index: i,
                stop: s,
                draggable: i >= fixedCount,
              ),
          ],
        ),
        SizedBox(height: t.s12),
        Row(
          children: [
            Icon(Icons.phone_outlined, size: 20, color: t.muted),
            SizedBox(width: t.s8),
            Expanded(
              child: Text(
                'Calls, texts and emails keep their times.',
                style: t.secondary.copyWith(fontSize: 16),
              ),
            ),
          ],
        ),
        SizedBox(height: t.s24),
        BlackButton(
          label: 'Use this order',
          icon: Icons.check,
          busy: _saving,
          onTap: plan.changes && !_saving ? () => _use(plan) : null,
        ),
        SizedBox(height: t.s8),
        Center(
          child: TextLink(
            label: 'Keep my order',
            color: t.muted,
            onTap: () => Navigator.of(context).pop(false),
          ),
        ),
      ],
    );
  }
}

class _Savings extends StatelessWidget {
  const _Savings({required this.plan});

  final NearestPlan plan;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final saves = plan.saves;
    final ink = saves ? t.affirmative.dark : t.muted;
    return Container(
      key: const Key('nearest-savings'),
      padding: EdgeInsets.symmetric(horizontal: t.s20, vertical: t.s20),
      decoration: BoxDecoration(
        color: saves ? t.accentSoft : t.surface,
        borderRadius: BorderRadius.circular(t.rLg),
      ),
      child: Row(
        children: [
          Icon(Icons.route_outlined, color: ink),
          SizedBox(width: t.s12),
          Expanded(
            child: Text(
              saves
                  ? 'Saves about ${MapSpot.miles(plan.savedMiles)} of driving'
                  : plan.changes
                      ? 'About the same driving'
                      : 'Already nearest first',
              style: t.heading.copyWith(color: ink, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }
}

class _StopRow extends StatelessWidget {
  const _StopRow({
    super.key,
    required this.index,
    required this.stop,
    required this.draggable,
  });

  final int index;
  final PlannedStop stop;
  final bool draggable;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final from = stop.from;
    final green = t.affirmative.dark;
    final Widget detail;
    if (stop.fixed) {
      detail = Row(
        children: [
          Icon(Icons.lock_outline, size: 16, color: t.muted),
          SizedBox(width: t.s4),
          Flexible(
            child: Text(
              '${clockText(stop.to)} · fixed time',
              style: t.secondary,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      );
    } else if (stop.moved) {
      detail = Semantics(
        label: '${from == null ? 'Anytime' : clockText(from)} to ${clockText(stop.to)}',
        excludeSemantics: true,
        child: Wrap(
          key: ValueKey('moved-${stop.stop.task.id}'),
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(from == null ? 'Anytime' : clockText(from),
                style: t.secondary.copyWith(color: green)),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: t.s4),
              child: Icon(Icons.arrow_forward, size: 16, color: green),
            ),
            Text(clockText(stop.to), style: t.secondary.copyWith(color: green)),
          ],
        ),
      );
    } else {
      detail = Text(clockText(stop.to), style: t.secondary);
    }
    final miles = stop.legMiles;
    return Material(
      color: t.bg,
      child: Container(
        padding: EdgeInsets.symmetric(vertical: t.s16),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: t.line, width: t.hairline)),
        ),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: t.ink, shape: BoxShape.circle),
              child: Text(
                '${index + 1}',
                style: t.bodyStrong.copyWith(color: t.onInk),
              ),
            ),
            SizedBox(width: t.s16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    stop.stop.name,
                    style: t.rowTitle.copyWith(fontSize: 18),
                    overflow: TextOverflow.ellipsis,
                  ),
                  SizedBox(height: t.s2),
                  detail,
                  if (stop.stop.spot == null)
                    Text('Not on the map yet', style: t.caption),
                ],
              ),
            ),
            SizedBox(width: t.s8),
            Text(
              miles == null ? '' : MapSpot.miles(miles),
              style: t.dataStrong,
            ),
            SizedBox(width: t.s8),
            if (draggable)
              ReorderableDragStartListener(
                index: index,
                child: Semantics(
                  label: 'Drag to move ${stop.stop.name}',
                  child: Padding(
                    padding: EdgeInsets.all(t.s4),
                    child: Icon(Icons.drag_indicator, color: t.faint),
                  ),
                ),
              )
            else
              const SizedBox(width: 32),
          ],
        ),
      ),
    );
  }
}
