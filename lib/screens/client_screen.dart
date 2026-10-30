import 'package:flutter/material.dart';

import '../app_services.dart';
import '../app_theme.dart';
import '../design_tokens.dart';
import '../directory.dart';
import '../hand_off.dart';
import '../directory_book.dart';
import '../note_models.dart';
import '../people.dart';
import '../recording_session.dart';
import '../remembered.dart';
import '../task_calendar.dart';
import '../tasks.dart';
import '../widgets/parts.dart';
import '../your_day.dart';
import 'contact_screen.dart';
import 'day_parts.dart';
import 'person_form.dart';
import 'recording_screen.dart';
import 'spot_sheet.dart';
import 'summary_screen.dart';
import 'task_page.dart';
import 'worth_remembering.dart';

class ClientScreen extends StatefulWidget {
  const ClientScreen({super.key, required this.businessId});

  final int businessId;

  @override
  State<ClientScreen> createState() => _ClientScreenState();
}

class _ClientScreenState extends State<ClientScreen> {
  Future<bool> _handOff(Uri uri) => Services.of(context).openUri(uri);

  static const Map<Channel, String> _channels = {
    Channel.call: 'Call',
    Channel.text: 'Text',
    Channel.email: 'Email',
  };

  AppServices? _services;
  Business? _business;
  DirectoryView? _view;
  List<PulledTask> _open = const [];
  List<NoteSummary> _notes = const [];
  Map<String, NoteSummary> _allNotes = const {};
  List<Fact> _facts = const [];
  bool _gone = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final services = Services.of(context);
    if (_services == services) return;
    _services?.book.removeListener(_load);
    _services?.facts?.removeListener(_load);
    _services = services;
    services.book.addListener(_load);
    services.facts?.addListener(_load);
    _load();
    services.directory.locateRep();
  }

  @override
  void dispose() {
    _services?.book.removeListener(_load);
    _services?.facts?.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final services = _services!;
    final directory = services.directory;
    final business = await directory.store.business(widget.businessId);
    if (business == null) {
      if (mounted) setState(() => _gone = true);
      return;
    }
    final view = await directory.view();
    final people = {for (final p in view.peopleAt(business.id!)) p.id};
    final open = [
      for (final t in await services.book.tasks.openTasks(
        today: services.now(),
        now: services.now(),
        limit: 200,
      ))
        if (t.businessId == business.id || people.contains(t.personId)) t,
    ];
    final upcoming = [
      for (final t in await _upcoming(business.id!, people))
        if (!open.any((o) => o.id == t.id)) t,
    ];
    final noteIds = (await directory.store.notesOf(
      businessId: business.id,
    )).toSet();
    final all = await services.book.summaries();
    final notes = [
      for (final n in all)
        if (noteIds.contains(n.id)) n,
    ];
    final facts = await services.book.archive.remembered.aboutAny(
      people: [for (final id in people) ?id],
      businesses: [business.id!],
    );
    if (!mounted) return;
    setState(() {
      _business = business;
      _view = view;
      _open = [...open, ...upcoming]..sort((a, b) => a.day.compareTo(b.day));
      _notes = notes;
      _allNotes = {for (final n in all) n.id: n};
      _facts = facts;
    });
  }

  Future<List<PulledTask>> _upcoming(int businessId, Set<int?> people) async {
    final db = _services!.book.archive.database;
    final rows = await db.rawQuery(
      "SELECT id FROM tasks WHERE status = 'open' AND day > ? "
      'AND (business_id = ? OR person_id IN '
      '(SELECT id FROM people WHERE business_id = ?)) ORDER BY day',
      [TaskCalendar.iso(_services!.now()), businessId, businessId],
    );
    return [
      for (final r in rows) ?await _services!.book.tasks.task(r['id']! as int),
    ];
  }

  Future<void> _record() async {
    final business = _business!;
    final list = await _services!.book.defaultList();
    if (!mounted) return;
    await Navigator.of(context).push(
      fieldrRoute<void>(
        (_) => RecordingScreen(
          list: list,
          lock: NoteLock(name: business.name, businessId: business.id),
        ),
        fullscreen: true,
      ),
    );
  }

  Future<void> _directions() async {
    final b = _business!;
    final uri = HandOff.directions(name: b.name, spot: b.spot, address: b.address);
    if (uri == null) {
      await showSpotSheet(context, b);
      return;
    }
    if (!await _handOff(uri) && mounted) {
      showToast(context, 'No maps app opened');
    }
  }

  Person? get _callable => _view
      ?.peopleAt(_business!.id!)
      .where((p) => p.phone.isNotEmpty)
      .firstOrNull;

  Future<void> _menu() async {
    final t = Tokens.of(context);
    final b = _business!;
    final pick = await showSheet<String>(
      context,
      (c) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(b.name, style: t.sectionTitle),
          SizedBox(height: t.s12),
          GreyButton(
            label: 'Edit name, kind and address',
            icon: Icons.edit_outlined,
            onTap: () => Navigator.of(c).pop('edit'),
          ),
          SizedBox(height: t.s8),
          GreyButton(
            label: b.spot == null ? 'Set where it is' : 'Move where it is',
            icon: Icons.place_outlined,
            onTap: () => Navigator.of(c).pop('spot'),
          ),
          SizedBox(height: t.s8),
          GreyButton(
            label: 'Add someone here',
            icon: Icons.person_add_alt,
            onTap: () => Navigator.of(c).pop('person'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    switch (pick) {
      case 'edit':
        await _edit();
      case 'spot':
        await showSpotSheet(context, b);
      case 'person':
        await showPersonForm(context, company: b.name);
    }
  }

  Future<void> _edit() async {
    final b = _business!;
    final name = await askText(
      context,
      title: 'Business name',
      initial: b.name,
    );
    if (name == null || !mounted) return;
    final kind = await askText(
      context,
      title: 'What kind of business',
      initial: b.kind,
    );
    if (kind == null || !mounted) return;
    final address = await askText(
      context,
      title: 'Address',
      initial: b.address,
    );
    if (address == null) return;
    final directory = _services!.directory;
    final moved = address.trim() != b.address;
    final next = b.copyWith(
      name: name.trim().isEmpty ? b.name : name.trim(),
      kind: kind.trim(),
      address: address.trim(),
      spot: moved && b.spot?.source == SpotSource.lookup ? () => null : null,
    );
    await directory.store.saveBusiness(next);
    if (moved && next.address.isNotEmpty) await directory.lookUp(next);
    _services!.book.changed();
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final b = _business;
    final view = _view;
    if (_gone) {
      return Scaffold(
        body: SafeArea(
          child: ErrorState(
            message: 'This business is no longer in your Directory.',
            retryLabel: 'Back',
            onRetry: () => Navigator.of(context).pop(),
          ),
        ),
      );
    }
    if (b == null || view == null) {
      return const Scaffold(body: SafeArea(child: LoadingState()));
    }
    final miles = view.milesTo(b);
    final people = view.peopleAt(b.id!);
    final nextVisit = _open.where((t) => t.kind == TaskKind.visit).firstOrNull;
    final items = [
      for (final t in _open)
        if (t != nextVisit) t,
    ];
    final callable = _callable;
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.fromLTRB(t.gutter, t.s8, t.gutter, t.s32),
          children: [
            Row(
              children: [
                RoundIconButton(
                  icon: Icons.chevron_left,
                  label: 'Back',
                  onTap: () => Navigator.of(context).pop(),
                ),
                const Spacer(),
                RoundIconButton(
                  icon: Icons.more_horiz,
                  label: 'More',
                  onTap: _menu,
                ),
              ],
            ),
            SizedBox(height: t.s24),
            const Align(
              alignment: Alignment.centerLeft,
              child: IconTile(
                icon: Icons.apartment_outlined,
                dark: true,
                size: 72,
              ),
            ),
            SizedBox(height: t.s16),
            Text(b.name, style: t.display.copyWith(fontSize: 34)),
            SizedBox(height: t.s4),
            Text(
              [
                if (b.kind.isNotEmpty) b.kind,
                if (b.address.isNotEmpty) b.address.split(',').first,
                if (miles != null) '$miles away',
              ].join(' · '),
              style: t.secondary,
            ),
            SizedBox(height: t.s20),
            Row(
              children: [
                Expanded(
                  child: ActionTile(
                    icon: Icons.assignment_outlined,
                    label: 'Prep',
                    dark: true,
                    onTap: nextVisit == null ? null : () => _openTask(nextVisit),
                  ),
                ),
                SizedBox(width: t.s8),
                Expanded(
                  child: ActionTile(
                    icon: Icons.mic_none,
                    label: 'Record',
                    onTap: _record,
                  ),
                ),
                SizedBox(width: t.s8),
                Expanded(
                  child: ActionTile(
                    icon: Icons.near_me_outlined,
                    label: 'Directions',
                    onTap: _directions,
                  ),
                ),
                SizedBox(width: t.s8),
                Expanded(
                  child: ActionTile(
                    icon: Icons.call_outlined,
                    label: 'Call',
                    onTap: callable == null
                        ? null
                        : () => _handOff(HandOff.dial(callable.phone)),
                  ),
                ),
              ],
            ),
            if (nextVisit != null) ...[
              SizedBox(height: t.s20),
              _nextVisit(t, nextVisit),
            ],
            SizedBox(height: t.s24),
            SectionHeader(title: 'Open items', trailing: '${items.length}'),
            if (items.isEmpty)
              Padding(
                padding: EdgeInsets.symmetric(vertical: t.s12),
                child: Text('Nothing open here', style: t.secondary),
              ),
            for (final (i, task) in items.indexed)
              _taskRow(t, task, last: i == items.length - 1),
            SizedBox(height: t.s24),
            SectionHeader(
              title: 'Visit notes',
              trailing:
                  '${_notes.length} ${_notes.length == 1 ? 'note' : 'notes'}',
            ),
            if (_notes.isEmpty)
              Padding(
                padding: EdgeInsets.symmetric(vertical: t.s12),
                child: Text(
                  'Notes you record here show up here',
                  style: t.secondary,
                ),
              ),
            for (final (i, note) in _notes.indexed)
              _noteRow(t, note, last: i == _notes.length - 1),
            if (_facts.isNotEmpty) ...[
              SizedBox(height: t.s24),
              WorthRemembering(
                facts: _facts,
                notes: _allNotes,
                onOpenNote: _openNote,
              ),
            ],
            SizedBox(height: t.s24),
            SectionHeader(title: 'People', trailing: '${people.length}'),
            for (final p in people) _personRow(t, p),
            Tap(
              onTap: () => showPersonForm(context, company: b.name),
              label: 'Add someone at ${b.name}',
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: t.s12),
                child: Row(
                  children: [
                    Icon(Icons.add, color: t.muted),
                    SizedBox(width: t.s12),
                    Text('Add someone', style: t.body.copyWith(color: t.muted)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _nextVisit(Tokens t, PulledTask visit) {
    final day = visit.day;
    const months = [
      'JAN',
      'FEB',
      'MAR',
      'APR',
      'MAY',
      'JUN',
      'JUL',
      'AUG',
      'SEP',
      'OCT',
      'NOV',
      'DEC',
    ];
    final made = sameDay(visit.createdAt, _services!.now())
        ? 'Added from today’s note'
        : visit.yours
        ? 'Added by you'
        : 'Added from your ${monthDay(visit.createdAt)} note';
    return Tap(
      onTap: () => _openTask(visit),
      label: 'Next visit',
      child: Container(
        padding: EdgeInsets.all(t.s20),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(t.rXl),
          border: Border.all(color: t.line, width: 1.5),
        ),
        child: Row(
          children: [
            Container(
              width: 68,
              padding: EdgeInsets.symmetric(vertical: t.s8),
              decoration: BoxDecoration(
                color: t.surface,
                borderRadius: BorderRadius.circular(t.rMd),
              ),
              child: Column(
                children: [
                  Text(
                    months[day.month - 1],
                    style: t.microLabel.copyWith(color: t.muted),
                  ),
                  Text('${day.day}', style: t.display.copyWith(fontSize: 28)),
                ],
              ),
            ),
            SizedBox(width: t.s16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Next visit · ${visit.at == null ? 'Anytime' : clockText(visit.at!)}',
                    style: t.bodyStrong.copyWith(fontSize: 17),
                  ),
                  Text(made, style: t.secondary),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openTask(PulledTask task) => Navigator.of(
    context,
  ).push(fieldrRoute<void>((_) => taskPageFor(task)));

  void _openNote(String noteId) => Navigator.of(
    context,
  ).push(fieldrRoute<void>((_) => SummaryScreen(noteId: noteId)));

  Widget _taskRow(Tokens t, PulledTask task, {required bool last}) {
    final overdue = task.day.isBefore(dayOf(_services!.now()));
    final due = TaskCalendar.label(task.day);
    return Tap(
      onTap: () => _openTask(task),
      label: TaskText.title(task, company: _business?.name),
      child: Container(
        padding: EdgeInsets.symmetric(vertical: t.s12),
        decoration: BoxDecoration(
          border: last
              ? null
              : Border(
                  bottom: BorderSide(color: t.line, width: t.hairline),
                ),
        ),
        child: Row(
          children: [
            IconTile(
              icon: taskIcon(task.kind, channel: task.channel),
              size: 52,
            ),
            SizedBox(width: t.s16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    TaskText.title(task, company: _business?.name),
                    style: t.bodyStrong.copyWith(fontSize: 17),
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    [
                      if (task.channel != null) _channels[task.channel]!,
                      overdue ? 'due $due' : due,
                      if (task.at != null) clockText(task.at!),
                    ].join(' · '),
                    style: t.secondary.copyWith(color: overdue ? t.live : null),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: t.faint),
          ],
        ),
      ),
    );
  }

  Widget _noteRow(Tokens t, NoteSummary note, {required bool last}) => Tap(
    onTap: () => _openNote(note.id),
    label: note.title,
    child: Container(
      padding: EdgeInsets.symmetric(vertical: t.s12),
      decoration: BoxDecoration(
        border: last
            ? null
            : Border(
                bottom: BorderSide(color: t.line, width: t.hairline),
              ),
      ),
      child: Row(
        children: [
          const IconTile(icon: Icons.graphic_eq, size: 52),
          SizedBox(width: t.s16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  dayText(note.createdAt, _services!.now()),
                  style: t.bodyStrong.copyWith(fontSize: 17),
                ),
                Text(
                  [
                    note.hasList
                        ? '${note.covered} of ${note.total} covered'
                        : note.title,
                    lengthText(note.durationMs),
                  ].join(' · '),
                  style: t.secondary,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          if (note.hasList)
            Text('${note.covered}/${note.total}', style: t.bodyStrong),
        ],
      ),
    ),
  );

  Widget _personRow(Tokens t, Person p) => Tap(
    onTap: () => Navigator.of(
      context,
    ).push(fieldrRoute<void>((_) => ContactScreen(personId: p.id!))),
    label: p.name,
    child: Container(
      padding: EdgeInsets.symmetric(vertical: t.s12),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: t.line, width: t.hairline),
        ),
      ),
      child: Row(
        children: [
          Initials(name: p.name, size: 52),
          SizedBox(width: t.s16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.name, style: t.bodyStrong.copyWith(fontSize: 17)),
                Text(
                  [
                    if (p.role.isNotEmpty) p.role,
                    if (p.heard != null &&
                        sameDay(_heardDay(p) ?? DateTime(0), _services!.now()))
                      'added today',
                  ].join(' · '),
                  style: t.secondary,
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right, color: t.faint),
        ],
      ),
    ),
  );

  DateTime? _heardDay(Person p) =>
      _notes.where((n) => n.id == p.heard?.noteId).firstOrNull?.createdAt;
}

class ActionTile extends StatelessWidget {
  const ActionTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.dark = false,
  });

  final IconData icon;
  final String label;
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
        height: 88,
        decoration: BoxDecoration(
          color: dark ? t.ink : t.surface,
          borderRadius: BorderRadius.circular(t.rLg),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: ink, size: 26),
            SizedBox(height: t.s8),
            Text(label, style: t.bodyStrong.copyWith(color: ink)),
          ],
        ),
      ),
    );
  }
}
