import 'package:flutter/material.dart';

import '../app_services.dart';
import '../app_theme.dart';
import '../design_tokens.dart';
import '../directory.dart';
import '../hand_off.dart';
import '../entry_archive.dart';
import '../note_models.dart';
import '../people.dart';
import '../remembered.dart';
import '../widgets/parts.dart';
import '../your_day.dart';
import 'client_screen.dart';
import 'person_form.dart';
import 'summary_screen.dart';
import 'worth_remembering.dart';

class ContactScreen extends StatefulWidget {
  const ContactScreen({super.key, required this.personId});

  final int personId;

  @override
  State<ContactScreen> createState() => _ContactScreenState();
}

class _ContactScreenState extends State<ContactScreen> {
  Future<bool> _handOff(Uri uri) => Services.of(context).openUri(uri);

  AppServices? _services;
  Person? _person;
  Business? _business;
  NoteSummary? _heardIn;
  List<NoteSummary> _notes = const [];
  Map<String, NoteSummary> _allNotes = const {};
  List<Fact> _facts = const [];
  bool _saving = false;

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
  }

  @override
  void dispose() {
    _services?.book.removeListener(_load);
    _services?.facts?.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final services = _services!;
    final store = services.directory.store;
    final person = await store.person(widget.personId);
    if (person == null) return;
    final business =
        person.businessId == null ? null : await store.business(person.businessId!);
    final ids = (await store.notesOf(personId: person.id)).toSet();
    final all = await services.book.summaries();
    final facts = await services.book.archive.remembered.about(personId: person.id);
    if (!mounted) return;
    setState(() {
      _person = person;
      _business = business;
      _notes = [
        for (final n in all)
          if (ids.contains(n.id)) n,
      ];
      _heardIn = all.where((n) => n.id == person.heard?.noteId).firstOrNull;
      _allNotes = {for (final n in all) n.id: n};
      _facts = facts;
    });
  }

  Future<void> _saveToPhone() async {
    setState(() => _saving = true);
    final ok = await _services!.directory.saveToPhone(_person!);
    if (!mounted) return;
    setState(() => _saving = false);
    showToast(
      context,
      ok
          ? 'Saved ${_person!.name} to your phone’s contacts'
          : 'Contacts are off for fieldr. Turn them on in your phone’s settings.',
    );
  }

  void _openNote(String noteId) => Navigator.of(context).push(
        fieldrRoute<void>((_) => SummaryScreen(noteId: noteId)),
      );

  void _play() {
    final heard = _person!.heard!;
    final path = _services!.book.archive
        .fileOf(heard.noteId, EntryArchive.audioFile)
        .path;
    _services!.playback.playFrom(path, Duration(milliseconds: heard.atMs ?? 0));
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final p = _person;
    if (p == null) return const Scaffold(body: SafeArea(child: LoadingState()));
    final company = _business?.name ?? p.company;
    final changedSincePush = p.onPhone && p.pushed != null && p.card != p.pushed;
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
                  icon: Icons.edit_outlined,
                  label: 'Edit ${p.name}',
                  onTap: () => showPersonForm(context, person: p),
                ),
              ],
            ),
            SizedBox(height: t.s16),
            Center(
              child: Container(
                width: 112,
                height: 112,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: p.teammate ? t.ink : t.surface,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  TaskText.initials(p.name),
                  style: t.display.copyWith(
                    fontSize: 36,
                    color: p.teammate ? t.onInk : t.ink,
                  ),
                ),
              ),
            ),
            SizedBox(height: t.s16),
            Text(p.name, style: t.display.copyWith(fontSize: 34), textAlign: TextAlign.center),
            SizedBox(height: t.s4),
            Wrap(
              alignment: WrapAlignment.center,
              children: [
                if (p.role.isNotEmpty || p.teammate)
                  Text(
                    '${p.teammate ? [if (p.role.isNotEmpty) p.role, 'Teammate', if (p.takesOrders) 'takes your orders'].join(' · ') : p.role}'
                    '${company.isNotEmpty && !p.teammate ? ' · ' : ''}',
                    style: t.secondary,
                  ),
                if (company.isNotEmpty && !p.teammate)
                  Tap(
                    onTap: _business == null
                        ? null
                        : () => Navigator.of(context).push(fieldrRoute<void>(
                              (_) => ClientScreen(businessId: _business!.id!),
                            )),
                    label: company,
                    child: Text(company, style: t.bodyStrong.copyWith(fontSize: 15)),
                  ),
              ],
            ),
            SizedBox(height: t.s20),
            Row(
              children: [
                Expanded(
                  child: ActionTile(
                    icon: Icons.call_outlined,
                    label: 'Call',
                    onTap: p.phone.isEmpty ? null : () => _handOff(HandOff.dial(p.phone)),
                  ),
                ),
                SizedBox(width: t.s8),
                Expanded(
                  child: ActionTile(
                    icon: Icons.chat_bubble_outline,
                    label: 'Text',
                    onTap: p.phone.isEmpty ? null : () => _handOff(HandOff.textTo(p.phone)),
                  ),
                ),
                SizedBox(width: t.s8),
                Expanded(
                  child: ActionTile(
                    icon: Icons.mail_outline,
                    label: 'Email',
                    onTap: p.email.isEmpty ? null : () => _handOff(HandOff.emailTo(p.email)),
                  ),
                ),
              ],
            ),
            if (p.heard != null) ...[
              SizedBox(height: t.s20),
              _heardCard(t, p),
            ],
            SizedBox(height: t.s20),
            Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(t.rXl),
                border: Border.all(color: t.line, width: 1.5),
              ),
              child: Column(
                children: [
                  _infoRow(t, Icons.call_outlined, 'Phone', p.phone, '+ Add phone'),
                  _infoRow(t, Icons.mail_outline, 'Email', p.email, '+ Add email',
                      last: true),
                ],
              ),
            ),
            SizedBox(height: t.s16),
            if (!p.onPhone)
              GreyButton(
                label: 'Save to phone contacts',
                icon: Icons.person_add_alt,
                onTap: _saving ? null : _saveToPhone,
              )
            else if (changedSincePush)
              GreyButton(
                label: 'Update phone contact',
                icon: Icons.sync,
                onTap: _saving ? null : _saveToPhone,
              )
            else
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.check_circle_outline, size: 18, color: t.muted),
                  SizedBox(width: t.s6),
                  Text('In your phone’s contacts', style: t.caption),
                ],
              ),
            if (_facts.isNotEmpty) ...[
              SizedBox(height: t.s24),
              WorthRemembering(
                facts: _facts,
                notes: _allNotes,
                onOpenNote: _openNote,
              ),
            ],
            if (_notes.isNotEmpty) ...[
              SizedBox(height: t.s24),
              SectionHeader(
                title: 'Notes',
                trailing: '${_notes.length} ${_notes.length == 1 ? 'note' : 'notes'}',
              ),
              for (final n in _notes)
                Tap(
                  onTap: () => _openNote(n.id),
                  label: n.title,
                  child: Container(
                    padding: EdgeInsets.symmetric(vertical: t.s12),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(color: t.line, width: t.hairline),
                      ),
                    ),
                    child: Row(
                      children: [
                        const IconTile(icon: Icons.graphic_eq, size: 44),
                        SizedBox(width: t.s12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(n.title, style: t.bodyStrong, overflow: TextOverflow.ellipsis),
                              Text(
                                '${dayText(n.createdAt, _services!.now())} · '
                                '${lengthText(n.durationMs)}',
                                style: t.secondary,
                              ),
                            ],
                          ),
                        ),
                        Icon(Icons.chevron_right, color: t.faint),
                      ],
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _heardCard(Tokens t, Person p) {
    final heard = p.heard!;
    final note = _heardIn;
    final where = _business == null ? 'your' : 'your ${_business!.name.split(' ').first}';
    return Card2(
      padding: EdgeInsets.all(t.s20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.graphic_eq, size: 18, color: t.muted),
              SizedBox(width: t.s8),
              Expanded(
                child: Text(
                  [
                    'Added from $where note',
                    if (note != null) dayText(note.createdAt, _services!.now()),
                  ].join(' · '),
                  style: t.caption.copyWith(fontWeight: FontWeight.w500),
                ),
              ),
            ],
          ),
          if (p.origin == PersonOrigin.phone) ...[
            SizedBox(height: t.s4),
            Text('Details found in your phone’s contacts', style: t.caption),
          ],
          SizedBox(height: t.s12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              RoundIconButton(
                icon: Icons.play_arrow,
                label: 'Play what you said',
                size: 52,
                fill: t.ink,
                color: t.onInk,
                onTap: _play,
              ),
              SizedBox(width: t.s16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '“${heard.quote[0].toUpperCase()}${heard.quote.substring(1)}.”',
                      style: t.body.copyWith(fontStyle: FontStyle.italic, fontSize: 17),
                    ),
                    if (heard.atMs != null)
                      Text('Heard at ${clockMs(heard.atMs)}', style: t.caption),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _infoRow(
    Tokens t,
    IconData icon,
    String label,
    String value,
    String add, {
    bool last = false,
  }) =>
      Tap(
        onTap: () => showPersonForm(context, person: _person),
        label: value.isEmpty ? add : '$label $value',
        child: Container(
          padding: EdgeInsets.all(t.s16),
          decoration: BoxDecoration(
            border: last
                ? null
                : Border(bottom: BorderSide(color: t.line, width: t.hairline)),
          ),
          child: Row(
            children: [
              Icon(icon, color: t.muted),
              SizedBox(width: t.s16),
              Text(label, style: t.body.copyWith(color: t.muted, fontSize: 17)),
              const Spacer(),
              Text(
                value.isEmpty ? add : value,
                style: value.isEmpty
                    ? t.bodyStrong.copyWith(color: t.muted, fontSize: 17)
                    : t.body.copyWith(fontSize: 17),
              ),
            ],
          ),
        ),
      );
}
