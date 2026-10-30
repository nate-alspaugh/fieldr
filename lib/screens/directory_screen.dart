import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../app_services.dart';
import '../app_theme.dart';
import '../design_parts.dart';
import '../design_tokens.dart';
import '../directory.dart';
import '../hand_off.dart';
import '../directory_book.dart';
import '../directory_rules.dart';
import '../people.dart';
import '../phone_contacts.dart';
import '../widgets/parts.dart';
import '../your_day.dart';
import 'client_screen.dart';
import 'contact_screen.dart';
import 'contact_sync.dart';
import 'day_parts.dart';
import 'person_form.dart';
import 'push_sheet.dart';
import 'spot_sheet.dart';

enum DirectoryFilter { all, businesses, contacts }

class DirectoryScreen extends StatefulWidget {
  const DirectoryScreen({super.key});

  @override
  State<DirectoryScreen> createState() => _DirectoryScreenState();
}

class _DirectoryScreenState extends State<DirectoryScreen> {
  Future<bool> _handOff(Uri uri) => Services.of(context).openUri(uri);

  bool get _apple =>
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.macOS;

  final TextEditingController _search = TextEditingController();
  DirectoryFilter _filter = DirectoryFilter.all;
  DirectoryView? _view;
  ContactsAccess? _access;
  bool _askedAccess = false;
  AppServices? _services;
  int _loads = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final services = Services.of(context);
    if (_services == services) return;
    _services?.book.removeListener(_load);
    _services = services;
    services.book.addListener(_load);
    _load();
    services.directory.locateRep();
  }

  @override
  void dispose() {
    _services?.book.removeListener(_load);
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final load = ++_loads;
    final directory = _services!.directory;
    final view = await directory.view();
    final access = await directory.access();
    if (!mounted || load != _loads) return;
    setState(() {
      _view = view;
      _access = access;
    });
  }

  Future<void> _sync() async {
    final directory = _services!.directory;
    var access = await directory.access();
    if (access != ContactsAccess.granted) access = await directory.askAccess();
    if (!mounted) return;
    setState(() {
      _access = access;
      _askedAccess = true;
    });
    if (access != ContactsAccess.granted) return;
    await Navigator.of(context).push(
      fieldrRoute<void>((_) => const ContactSync(), fullscreen: true),
    );
  }

  Future<void> _retry() async {
    if (_access == ContactsAccess.blocked) {
      await _services!.directory.contacts.openSettings();
      await _load();
      return;
    }
    await _sync();
  }

  Future<void> _csv() => importCsv(context);

  Future<void> _push() => showPushSheet(context);

  Future<void> _more() async {
    final t = Tokens.of(context);
    final pick = await showSheet<String>(
      context,
      (c) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Add to your Directory', style: t.sectionTitle),
          SizedBox(height: t.s12),
          for (final (key, icon, label) in const [
            ('person', Icons.person_add_alt, 'Add someone'),
            ('phone', Icons.sync, 'Add from phone contacts'),
            ('csv', Icons.upload_file_outlined, 'Import a CSV file'),
            ('push', Icons.ios_share, 'Push to phone contacts'),
          ]) ...[
            GreyButton(
              label: label,
              icon: icon,
              onTap: () => Navigator.of(c).pop(key),
            ),
            SizedBox(height: t.s8),
          ],
        ],
      ),
    );
    if (!mounted) return;
    switch (pick) {
      case 'person':
        await showPersonForm(context);
      case 'phone':
        await _sync();
      case 'csv':
        await _csv();
      case 'push':
        await _push();
    }
  }

  bool _matches(String text) {
    final q = _search.text.trim().toLowerCase();
    return q.isEmpty || text.toLowerCase().contains(q);
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final view = _view;
    if (view == null) return const SafeArea(child: LoadingState());
    return SafeArea(
      child: view.isEmpty ? _empty(t) : _full(t, view),
    );
  }

  bool get _denied =>
      _askedAccess && _access != null && _access != ContactsAccess.granted;

  Widget _empty(Tokens t) => ListView(
        padding: EdgeInsets.fromLTRB(t.gutter, t.s32, t.gutter, 120),
        children: [
          Text('Nothing here yet', style: t.secondary.copyWith(fontSize: 15)),
          SizedBox(height: t.s4),
          Text('Directory', style: t.display.copyWith(fontSize: 40)),
          SizedBox(height: t.s24),
          const _EmptyPicture(),
          SizedBox(height: t.s32),
          Text('Bring in the people you visit', style: t.heading),
          SizedBox(height: t.s8),
          Text(
            'Pick contacts from your phone. We’ll spot which ones work at a '
            'business from what’s in each contact, and group people under it.',
            style: t.body.copyWith(color: t.muted),
          ),
          SizedBox(height: t.s32),
          if (_denied) ...[
            _deniedCard(t),
            SizedBox(height: t.s16),
            BlackButton(
              label: 'Add someone manually',
              icon: Icons.add,
              onTap: () => showPersonForm(context),
            ),
          ] else ...[
            BlackButton(label: 'Sync contacts', icon: Icons.sync, onTap: _sync),
            SizedBox(height: t.s12),
            GreyButton(
              label: 'Add someone manually',
              icon: Icons.add,
              onTap: () => showPersonForm(context),
            ),
          ],
          SizedBox(height: t.s8),
          Center(
            child: TextLink(
              label: 'Import a CSV file',
              icon: Icons.upload_file_outlined,
              onTap: _csv,
            ),
          ),
        ],
      );

  Widget _deniedCard(Tokens t) => Card2(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.contacts_outlined, color: t.ink, size: 20),
                SizedBox(width: t.s8),
                Expanded(
                  child: Text('Contacts are off for fieldr', style: t.bodyStrong),
                ),
              ],
            ),
            SizedBox(height: t.s4),
            Text(
              _access == ContactsAccess.blocked
                  ? 'Turn on Contacts for fieldr in your phone’s settings, '
                      'then come back. You can add people by hand meanwhile.'
                  : 'You can add people by hand, or try contacts again.',
              style: t.caption,
            ),
            SizedBox(height: t.s12),
            GreyButton(
              label: _access == ContactsAccess.blocked
                  ? 'Open settings'
                  : 'Try contact sync again',
              icon: Icons.refresh,
              onTap: _retry,
            ),
          ],
        ),
      );

  Widget _full(Tokens t, DirectoryView view) {
    final team = view.team;
    final customers = [
      for (final p in view.people)
        if (!p.teammate) p,
    ];
    final showPeople = _filter != DirectoryFilter.businesses;
    final showBusinesses = _filter != DirectoryFilter.contacts;
    final rows = <(String, Widget)>[
      if (showBusinesses)
        for (final b in view.businesses)
          if (_matches('${b.name} ${b.kind} ${b.address}'))
            (b.name, _businessRow(t, view, b)),
      if (showPeople)
        for (final p in customers)
          if (_matches('${p.name} ${p.company} ${p.role}'))
            (p.name, _personRow(t, view, p)),
    ]..sort((a, b) => a.$1.toLowerCase().compareTo(b.$1.toLowerCase()));
    final shownTeam = [
      if (showPeople)
        for (final p in team)
          if (_matches('${p.name} ${p.role}')) p,
    ];
    final pins = _search.text.trim().isEmpty ? view.pins : const <PinCandidate>[];
    return ListView(
      padding: EdgeInsets.fromLTRB(t.gutter, t.s24, t.gutter, 120),
      children: [
        Text(
          [
            _count(view.businesses.length, 'business', 'businesses'),
            _count(customers.length, 'contact', 'contacts'),
            '${team.length} team',
          ].join(' · '),
          style: t.secondary.copyWith(fontSize: 15),
        ),
        SizedBox(height: t.s4),
        Row(
          children: [
            Expanded(
              child: Text('Directory', style: t.display.copyWith(fontSize: 40)),
            ),
            RoundIconButton(
              icon: Icons.add,
              label: 'Add to your Directory',
              size: 52,
              fill: t.ink,
              color: t.onInk,
              onTap: _more,
            ),
          ],
        ),
        SizedBox(height: t.s16),
        TextField(
          controller: _search,
          onChanged: (_) => setState(() {}),
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: 'Search names, companies, roles',
            prefixIcon: Icon(Icons.search, color: t.ink),
          ),
        ),
        SizedBox(height: t.s12),
        Segmented(
          labels: const ['All', 'Businesses', 'Contacts'],
          selected: _filter.index,
          onChanged: (i) =>
              setState(() => _filter = DirectoryFilter.values[i]),
        ),
        if (_denied) ...[SizedBox(height: t.s16), _deniedCard(t)],
        if (pins.isNotEmpty) ...[
          SizedBox(height: t.s24),
          Text('Pinned', style: t.sectionTitle),
          SizedBox(height: t.s12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final pin in pins)
                  Padding(
                    padding: EdgeInsets.only(right: t.s16),
                    child: _Pin(
                      pin: pin,
                      onTap: () => pin.isBusiness
                          ? _openBusiness(pin.businessId!)
                          : _openPerson(pin.personId!),
                    ),
                  ),
              ],
            ),
          ),
        ],
        if (shownTeam.isNotEmpty) ...[
          SizedBox(height: t.s24),
          SectionHeader(title: 'Your team', trailing: '${shownTeam.length}'),
          SizedBox(height: t.s4),
          for (final (i, p) in shownTeam.indexed)
            _personRow(t, view, p, last: i == shownTeam.length - 1),
        ],
        ..._lettered(t, rows),
        if (rows.isEmpty && shownTeam.isEmpty)
          Padding(
            padding: EdgeInsets.only(top: t.s32),
            child: Text(
              'Nobody matches “${_search.text.trim()}”',
              style: t.body.copyWith(color: t.muted),
              textAlign: TextAlign.center,
            ),
          ),
      ],
    );
  }

  static String _count(int n, String one, String many) => '$n ${n == 1 ? one : many}';

  List<Widget> _lettered(Tokens t, List<(String, Widget)> rows) {
    final out = <Widget>[];
    String? letter;
    for (final (name, row) in rows) {
      final first = name.isEmpty ? '#' : name[0].toUpperCase();
      if (first != letter) {
        letter = first;
        out
          ..add(SizedBox(height: t.s24))
          ..add(Text(first, style: t.bodyStrong.copyWith(color: t.muted)))
          ..add(Divider(height: t.s16, color: t.line));
      }
      out.add(row);
    }
    return out;
  }

  void _openBusiness(int id) => Navigator.of(context)
      .push(fieldrRoute<void>((_) => ClientScreen(businessId: id)));

  void _openPerson(int id) => Navigator.of(context)
      .push(fieldrRoute<void>((_) => ContactScreen(personId: id)));

  Widget _businessRow(Tokens t, DirectoryView view, Business b) {
    final count = view.peopleAt(b.id!).length;
    final miles = view.milesTo(b);
    final today = view.todayBusinesses.contains(b.id);
    return DirectoryRow(
      key: ValueKey('business-${b.id}'),
      leading: const IconTile(icon: Icons.apartment_outlined, dark: true, size: 52),
      title: b.name,
      badge: today ? 'TODAY' : null,
      detail: [
        if (b.kind.isNotEmpty) b.kind,
        _count(count, 'contact', 'contacts'),
        ?miles,
      ].join(' · '),
      onTap: () => _openBusiness(b.id!),
      actions: [
        RoundIconButton(
          icon: Icons.place_outlined,
          label: b.spot == null ? 'Set where ${b.name} is' : 'Directions to ${b.name}',
          onTap: () async {
            if (b.spot == null) {
              await showSpotSheet(context, b);
            } else if (!await _handOff(HandOff.directions(b, apple: _apple)) && mounted) {
              showToast(context, 'No maps app opened');
            }
          },
        ),
      ],
    );
  }

  Widget _personRow(Tokens t, DirectoryView view, Person p, {bool last = false}) {
    final company = view.businessOf(p)?.name.split(' ').first ?? p.company;
    return DirectoryRow(
      key: ValueKey('person-${p.id}'),
      leading: Initials(name: p.name, size: 52, dark: p.teammate),
      title: p.name,
      badge: p.teammate ? 'TEAM' : null,
      detail: p.teammate
          ? [
              if (p.role.isNotEmpty) p.role,
              if (p.takesOrders) 'takes your orders',
            ].join(' · ')
          : [
              if (p.role.isNotEmpty) p.role,
              if (company.isNotEmpty) company,
            ].join(' · '),
      onTap: () => _openPerson(p.id!),
      last: last,
      actions: [
        if (p.phone.isNotEmpty) ...[
          RoundIconButton(
            icon: Icons.call_outlined,
            label: 'Call ${p.name}',
            onTap: () => _handOff(HandOff.dial(p.phone)),
          ),
          SizedBox(width: t.s8),
          RoundIconButton(
            icon: Icons.chat_bubble_outline,
            label: 'Text ${p.name}',
            onTap: () => _handOff(HandOff.textTo(p.phone)),
          ),
        ] else if (p.email.isNotEmpty)
          RoundIconButton(
            icon: Icons.mail_outline,
            label: 'Email ${p.name}',
            onTap: () => _handOff(HandOff.emailTo(p.email)),
          ),
      ],
    );
  }
}

class DirectoryRow extends StatelessWidget {
  const DirectoryRow({
    super.key,
    required this.leading,
    required this.title,
    required this.detail,
    required this.onTap,
    this.badge,
    this.actions = const [],
    this.last = false,
  });

  final Widget leading;
  final String title;
  final String detail;
  final String? badge;
  final VoidCallback onTap;
  final List<Widget> actions;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Container(
      padding: EdgeInsets.symmetric(vertical: t.s12),
      decoration: BoxDecoration(
        border: last
            ? null
            : Border(bottom: BorderSide(color: t.line, width: t.hairline)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Tap(
              onTap: onTap,
              label: [title, ?badge?.toLowerCase(), if (detail.isNotEmpty) detail]
                  .join(', '),
              child: Row(
                children: [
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
                                style: t.bodyStrong.copyWith(fontSize: 17),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (badge != null) ...[
                              SizedBox(width: t.s8),
                              Container(
                                padding: EdgeInsets.symmetric(
                                  horizontal: t.s8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: t.surface,
                                  borderRadius: BorderRadius.circular(t.rSm),
                                ),
                                child: MicroLabelText(badge!, color: t.muted),
                              ),
                            ],
                          ],
                        ),
                        if (detail.isNotEmpty)
                          Text(
                            detail,
                            style: t.secondary,
                            overflow: TextOverflow.ellipsis,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          ...actions,
        ],
      ),
    );
  }
}

class _Pin extends StatelessWidget {
  const _Pin({required this.pin, required this.onTap});

  final PinCandidate pin;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final label = pin.label;
    final business = pin.isBusiness;
    final short = label.split(' ').first;
    return Tap(
      onTap: onTap,
      label: label,
      child: SizedBox(
        width: 76,
        child: Column(
          children: [
            Container(
              width: 64,
              height: 64,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: business ? t.ink : t.surface,
                borderRadius: BorderRadius.circular(business ? t.rLg : 32),
              ),
              child: Text(
                TaskText.initials(label),
                style: t.heading.copyWith(
                  fontSize: 20,
                  color: business ? t.onInk : t.ink,
                ),
              ),
            ),
            SizedBox(height: t.s8),
            Text(short, style: t.secondary, overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
    );
  }
}

class _EmptyPicture extends StatelessWidget {
  const _EmptyPicture();

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    Widget bar(double width, double height, Color color) => Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(t.rFull),
          ),
        );
    Widget person(String initials, double width) => Padding(
          padding: EdgeInsets.only(left: t.s32, top: t.s12),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: t.bg, shape: BoxShape.circle),
                child: Text(initials, style: t.bodyStrong),
              ),
              SizedBox(width: t.s20),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  bar(width, 12, t.lineStrong),
                  SizedBox(height: t.s8),
                  bar(width * 0.55, 8, t.line),
                ],
              ),
            ],
          ),
        );
    return ExcludeSemantics(
      child: Card2(
        padding: EdgeInsets.all(t.s32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: EdgeInsets.all(t.s20),
              decoration: BoxDecoration(
                color: t.bg,
                borderRadius: BorderRadius.circular(t.rXl),
              ),
              child: Row(
                children: [
                  const IconTile(icon: Icons.apartment_outlined, dark: true, size: 64),
                  SizedBox(width: t.s20),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        bar(double.infinity, 16, t.ink),
                        SizedBox(height: t.s12),
                        bar(160, 12, t.surface),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            person('AA', 180),
            person('KL', 140),
          ],
        ),
      ),
    );
  }
}
