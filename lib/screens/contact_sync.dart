import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../app_services.dart';
import '../app_theme.dart';
import '../design_tokens.dart';
import '../diag_log.dart';
import '../directory_book.dart';
import '../directory_rules.dart';
import '../people.dart';
import '../widgets/parts.dart';
import 'day_parts.dart';
import 'push_sheet.dart';

Future<void> importCsv(
  BuildContext context, {
  Future<String?> Function()? pick,
}) async {
  final text = await (pick ?? _pickCsv)();
  if (text == null || !context.mounted) return;
  final table = CsvTable.parse(text);
  if (table.headers.isEmpty || table.rows.isEmpty) {
    showToast(context, 'That file has no rows to import');
    return;
  }
  await Navigator.of(context).push(
    fieldrRoute<void>((_) => CsvMatchScreen(table: table), fullscreen: true),
  );
}

Future<String?> _pickCsv() async {
  try {
    final file = await openFile(confirmButtonText: 'Import');
    if (file == null) return null;
    return utf8.decode(await file.readAsBytes(), allowMalformed: true);
  } catch (e) {
    DiagLog.line('FNCSV pick failed: $e');
    return null;
  }
}

class _StepTop extends StatelessWidget {
  const _StepTop({
    required this.step,
    required this.first,
    required this.onBack,
  });

  final int step;
  final bool first;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Column(
      children: [
        TopBar(
          leading: RoundIconButton(
            icon: first ? Icons.close : Icons.chevron_left,
            label: first ? 'Close' : 'Back',
            onTap: onBack,
          ),
          title: 'Step $step of 3',
        ),
        SizedBox(height: t.s12),
        Row(
          children: [
            for (var i = 1; i <= 3; i++) ...[
              if (i > 1) SizedBox(width: t.s8),
              Expanded(
                child: Container(
                  height: 5,
                  decoration: BoxDecoration(
                    color: i <= step ? t.ink : t.surface,
                    borderRadius: BorderRadius.circular(t.rFull),
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer({required this.left, required this.label, required this.onTap});

  final String left;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Container(
      padding: EdgeInsets.fromLTRB(t.gutter, t.s16, t.gutter, t.s16),
      decoration: BoxDecoration(
        color: t.bg,
        border: Border(
          top: BorderSide(color: t.line, width: t.hairline),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            Expanded(
              child: Text(left, style: t.bodyStrong.copyWith(fontSize: 17)),
            ),
            SizedBox(
              width: 160,
              child: _ArrowButton(label: label, onTap: onTap),
            ),
          ],
        ),
      ),
    );
  }
}

class _ArrowButton extends StatelessWidget {
  const _ArrowButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Tap(
      onTap: onTap,
      label: label,
      child: Container(
        height: 56,
        decoration: BoxDecoration(
          color: t.ink,
          borderRadius: BorderRadius.circular(t.rLg),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              label,
              style: t.bodyStrong.copyWith(color: t.onInk, fontSize: 17),
            ),
            SizedBox(width: t.s8),
            Icon(Icons.arrow_forward, color: t.onInk, size: 20),
          ],
        ),
      ),
    );
  }
}

class CsvMatchScreen extends StatefulWidget {
  const CsvMatchScreen({super.key, required this.table});

  final CsvTable table;

  @override
  State<CsvMatchScreen> createState() => _CsvMatchScreenState();
}

class _CsvMatchScreenState extends State<CsvMatchScreen> {
  late List<CsvField> _match = widget.table.suggest();
  bool _loaded = false;

  static const Map<CsvField, String> labels = {
    CsvField.skip: 'Skip',
    CsvField.name: 'Full name',
    CsvField.firstName: 'First name',
    CsvField.lastName: 'Last name',
    CsvField.company: 'Company',
    CsvField.role: 'Role',
    CsvField.phone: 'Phone',
    CsvField.email: 'Email',
    CsvField.address: 'Work address',
  };

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    Services.of(context).directory.csvMatch(widget.table).then((saved) {
      if (saved != null && mounted) setState(() => _match = saved);
    });
  }

  bool get _hasName =>
      _match.contains(CsvField.name) ||
      _match.contains(CsvField.firstName) ||
      _match.contains(CsvField.lastName);

  Future<void> _next() async {
    final directory = Services.of(context).directory;
    await directory.rememberCsvMatch(widget.table, _match);
    final known = await directory.store.people();
    String digits(String s) => s.replaceAll(RegExp('[^0-9]'), '');
    bool already(ContactCard c) => known.any(
      (p) =>
          (c.email.isNotEmpty &&
              p.email.toLowerCase() == c.email.toLowerCase()) ||
          (digits(c.phone).length >= 7 && digits(p.phone) == digits(c.phone)) ||
          (p.name == c.name && p.company == c.company),
    );
    final cards = widget.table.cards(_match);
    final incoming = [
      for (final c in cards)
        if (!already(c))
          IncomingContact(
            card: c,
            addressKind: c.address.isEmpty
                ? AddressKind.other
                : AddressKind.work,
          ),
    ];
    if (!mounted) return;
    if (incoming.isEmpty) {
      showToast(context, 'Everyone in that file is already in your Directory');
      return;
    }
    await Navigator.of(context).pushReplacement(
      fieldrRoute<void>(
        (_) => ContactSync(incoming: incoming, origin: PersonOrigin.csv),
        fullscreen: true,
      ),
    );
  }

  Future<void> _choose(int column) async {
    final t = Tokens.of(context);
    final pick = await showSheet<CsvField>(
      context,
      (c) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('“${widget.table.headers[column]}” is…', style: t.sectionTitle),
          SizedBox(height: t.s12),
          Wrap(
            spacing: t.s8,
            runSpacing: t.s8,
            children: [
              for (final f in CsvField.values)
                ChipPill(
                  label: labels[f]!,
                  selected: _match[column] == f,
                  onTap: () => Navigator.of(c).pop(f),
                ),
            ],
          ),
        ],
      ),
    );
    if (pick == null) return;
    setState(() {
      _match = [
        for (final (i, f) in _match.indexed)
          i == column
              ? pick
              : (f == pick && pick != CsvField.skip ? CsvField.skip : f),
      ];
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final table = widget.table;
    final sample = table.rows.first;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: EdgeInsets.symmetric(horizontal: t.gutter),
                children: [
                  _StepTop(
                    step: 1,
                    first: true,
                    onBack: () => Navigator.of(context).pop(),
                  ),
                  SizedBox(height: t.s24),
                  Text(
                    'Match your columns',
                    style: t.display.copyWith(fontSize: 34),
                  ),
                  SizedBox(height: t.s8),
                  Text(
                    '${table.rows.length} rows. Tell us once what each column '
                    'holds; we remember it for files like this one.',
                    style: t.body.copyWith(color: t.muted),
                  ),
                  SizedBox(height: t.s16),
                  for (final (i, header) in table.headers.indexed)
                    Tap(
                      onTap: () => _choose(i),
                      label: '$header: ${labels[_match[i]]}',
                      child: Container(
                        padding: EdgeInsets.symmetric(vertical: t.s12),
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              color: t.line,
                              width: t.hairline,
                            ),
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    header.isEmpty ? 'Column ${i + 1}' : header,
                                    style: t.bodyStrong,
                                  ),
                                  Text(
                                    sample[i].isEmpty
                                        ? 'empty in row 1'
                                        : sample[i],
                                    style: t.caption,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                            SmallPill(
                              label: labels[_match[i]]!,
                              dark: _match[i] != CsvField.skip,
                              onTap: () => _choose(i),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (!_hasName) ...[
                    SizedBox(height: t.s12),
                    Text(
                      'Pick the column with each person’s name.',
                      style: t.small.copyWith(color: t.live),
                    ),
                  ],
                  SizedBox(height: t.s24),
                ],
              ),
            ),
            _Footer(
              left: '${table.cards(_match).length} people',
              label: 'Next',
              onTap: _hasName ? _next : null,
            ),
          ],
        ),
      ),
    );
  }
}

class ContactSync extends StatefulWidget {
  const ContactSync({
    super.key,
    this.incoming,
    this.origin = PersonOrigin.phone,
    this.doneLabel = 'Open Directory',
  });

  final List<IncomingContact>? incoming;
  final PersonOrigin origin;
  final String doneLabel;

  @override
  State<ContactSync> createState() => _ContactSyncState();
}

enum _Verdict { yes, no }

enum _PickFilter { suggested, all, selected }

class _ContactSyncState extends State<ContactSync> {
  late int _step = widget.incoming == null ? 1 : 2;
  List<IncomingContact> _all = const [];
  final Set<IncomingContact> _picked = {};
  _PickFilter _filter = _PickFilter.suggested;
  final TextEditingController _search = TextEditingController();
  Spotted? _spotted;
  final Map<Object, _Verdict> _verdicts = {};
  SyncDone? _done;
  bool _askNew = true;
  bool _loading = true;
  bool _started = false;
  bool _saving = false;

  static const Object _teamKey = 'team';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _start();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  DirectoryBook get _directory => Services.of(context).directory;

  Future<void> _start() async {
    final directory = _directory;
    final incoming = widget.incoming;
    final askNew = await directory.book.askAboutNewBusinesses();
    if (incoming != null) {
      _picked.addAll(incoming);
      _all = incoming;
      final spotted = await directory.spot(incoming);
      if (!mounted) return;
      setState(() {
        _spotted = spotted;
        _askNew = askNew;
        _loading = false;
      });
      return;
    }
    final all = await directory.newFromPhone();
    final firstTime = (await directory.store.people()).isEmpty;
    if (!mounted) return;
    setState(() {
      _all = all;
      _picked.addAll(all.where(DirectoryBook.suggested));
      _askNew = askNew;
      _loading = false;
      if (!firstTime && !askNew) _picked.addAll(all);
    });
  }

  Future<void> _toConfirm() async {
    final spotted = await _directory.spot([
      for (final c in _all)
        if (_picked.contains(c)) c,
    ]);
    if (!mounted) return;
    setState(() {
      _spotted = spotted;
      _verdicts.clear();
      _step = 2;
    });
    if (!_askNew && (await _directory.store.people()).isNotEmpty) {
      _yesToAll();
      await _finish();
    }
  }

  List<Object> get _keys => [
    if (_spotted!.team.isNotEmpty) _teamKey,
    ..._spotted!.businesses,
    ..._spotted!.homes,
  ];

  void _yesToAll() => setState(() {
    for (final k in _keys) {
      _verdicts.putIfAbsent(k, () => _Verdict.yes);
    }
  });

  Future<void> _finish() async {
    if (_saving) return;
    setState(() => _saving = true);
    final spotted = _spotted!;
    final done = await _directory.bringIn(
      SyncChoices(
        picked: [
          for (final c in _all)
            if (_picked.contains(c)) c,
        ],
        team: _verdicts[_teamKey] == _Verdict.no ? const [] : spotted.team,
        businesses: [
          for (final b in spotted.businesses)
            if (_verdicts[b] != _Verdict.no) b,
        ],
        origin: widget.origin,
      ),
    );
    if (!mounted) return;
    setState(() {
      _done = done;
      _step = 3;
      _saving = false;
    });
  }

  void _back() {
    if (_step == 3 || _step == 1 || widget.incoming != null && _step == 2) {
      Navigator.of(context).pop();
      return;
    }
    setState(() => _step--);
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    if (_loading) return const Scaffold(body: SafeArea(child: LoadingState()));
    return PopScope(
      canPop: _step != 2 || widget.incoming != null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        body: SafeArea(
          child: switch (_step) {
            1 => _pick(t),
            2 => _confirm(t),
            _ => _ready(t),
          },
        ),
      ),
    );
  }

  bool _searchHit(IncomingContact c) {
    final q = _search.text.trim().toLowerCase();
    return q.isEmpty ||
        '${c.card.name} ${c.card.company} ${c.card.address}'
            .toLowerCase()
            .contains(q);
  }

  Widget _pick(Tokens t) {
    final suggested = _all.where(DirectoryBook.suggested).toList();
    final shown = switch (_filter) {
      _PickFilter.suggested => suggested,
      _PickFilter.all => _all,
      _PickFilter.selected => _all.where(_picked.contains).toList(),
    }.where(_searchHit).toList();
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: EdgeInsets.symmetric(horizontal: t.gutter),
            children: [
              _StepTop(step: 1, first: true, onBack: _back),
              SizedBox(height: t.s24),
              Text(
                'Who do you work with?',
                style: t.display.copyWith(fontSize: 34),
              ),
              SizedBox(height: t.s8),
              Text(
                'We picked contacts with a work address or company. '
                'Add or remove anyone.',
                style: t.body.copyWith(color: t.muted),
              ),
              SizedBox(height: t.s16),
              TextField(
                controller: _search,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: 'Search ${_all.length} contacts',
                  prefixIcon: Icon(Icons.search, color: t.ink),
                ),
              ),
              SizedBox(height: t.s12),
              Wrap(
                spacing: t.s8,
                children: [
                  for (final (f, label) in [
                    (_PickFilter.suggested, 'Suggested · ${suggested.length}'),
                    (_PickFilter.all, 'All · ${_all.length}'),
                    (_PickFilter.selected, 'Selected · ${_picked.length}'),
                  ])
                    ChipPill(
                      label: label,
                      selected: _filter == f,
                      onTap: () => setState(() => _filter = f),
                    ),
                ],
              ),
              SizedBox(height: t.s12),
              if (_all.isEmpty)
                Padding(
                  padding: EdgeInsets.only(top: t.s24),
                  child: Text(
                    'Everyone in your phone’s contacts is already in your Directory.',
                    style: t.body.copyWith(color: t.muted),
                  ),
                ),
              for (final c in shown)
                Tap(
                  onTap: () => setState(
                    () => _picked.contains(c)
                        ? _picked.remove(c)
                        : _picked.add(c),
                  ),
                  label:
                      '${c.card.name}, ${_picked.contains(c) ? 'selected' : 'not selected'}',
                  child: Container(
                    padding: EdgeInsets.symmetric(vertical: t.s12),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(color: t.line, width: t.hairline),
                      ),
                    ),
                    child: Row(
                      children: [
                        Initials(name: c.card.name, size: 52),
                        SizedBox(width: t.s16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                c.card.name,
                                style: t.bodyStrong.copyWith(fontSize: 17),
                              ),
                              Text(
                                [
                                  if (c.card.company.isNotEmpty) c.card.company,
                                  if (c.card.address.isNotEmpty)
                                    c.card.address.split(',').first,
                                  if (c.card.company.isEmpty &&
                                      c.card.address.isEmpty &&
                                      c.card.email.isNotEmpty)
                                    c.card.email,
                                ].join(' · '),
                                style: t.secondary,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        Checkbox(
                          value: _picked.contains(c),
                          onChanged: (v) => setState(
                            () =>
                                v == true ? _picked.add(c) : _picked.remove(c),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              SizedBox(height: t.s24),
            ],
          ),
        ),
        _Footer(
          left: '${_picked.length} selected',
          label: 'Next',
          onTap: _picked.isEmpty ? null : _toConfirm,
        ),
      ],
    );
  }

  Widget _confirm(Tokens t) {
    final spotted = _spotted!;
    final keys = _keys;
    final confirmed = keys.where((k) => _verdicts[k] == _Verdict.yes).length;
    final left = keys.where((k) => !_verdicts.containsKey(k)).length;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: EdgeInsets.symmetric(horizontal: t.gutter),
            children: [
              _StepTop(step: 2, first: widget.incoming != null, onBack: _back),
              SizedBox(height: t.s24),
              Text(
                'Who’s a business, who’s your team?',
                style: t.display.copyWith(fontSize: 34),
              ),
              SizedBox(height: t.s8),
              Text(
                'We grouped people by the company, work address and email in '
                'each contact. Confirm the ones you visit.',
                style: t.body.copyWith(color: t.muted),
              ),
              SizedBox(height: t.s16),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '$confirmed of ${keys.length} confirmed',
                      style: t.bodyStrong,
                    ),
                  ),
                  if (left > 0) TextLink(label: 'Yes to all', onTap: _yesToAll),
                ],
              ),
              SizedBox(height: t.s12),
              if (spotted.team.isNotEmpty)
                _guessCard(
                  t,
                  key: _teamKey,
                  icon: Icons.groups_outlined,
                  title: 'Your team',
                  detail: 'Same work email as you · @${spotted.workDomain}',
                  members: [for (final c in spotted.team) c.card.name],
                  yes: 'Yes, they’re my team',
                ),
              for (final b in spotted.businesses)
                _guessCard(
                  t,
                  key: b,
                  icon: Icons.apartment_outlined,
                  title: b.name,
                  detail: [
                    if (b.address.isNotEmpty) b.address.split(',').first,
                    if (b.address.isEmpty && b.emailDomain.isNotEmpty)
                      '@${b.emailDomain}',
                  ].join(' · '),
                  members: [for (final c in b.members) c.card.name],
                  yes: 'Yes, it’s a business',
                ),
              for (final h in spotted.homes) _homeCard(t, h),
              if (keys.isEmpty)
                Text(
                  'Nobody here looks like a business, so they’ll be kept as people.',
                  style: t.body.copyWith(color: t.muted),
                ),
              SizedBox(height: t.s24),
            ],
          ),
        ),
        _Footer(
          left: left == 0 ? 'All reviewed' : '$left more to review',
          label: 'Next',
          onTap: _saving ? null : _finish,
        ),
      ],
    );
  }

  String _names(List<String> names) => names.length <= 3
      ? names.join(', ')
      : '${names.take(2).join(', ')}, +${names.length - 2}';

  Widget _guessCard(
    Tokens t, {
    required Object key,
    required IconData icon,
    required String title,
    required String detail,
    required List<String> members,
    required String yes,
  }) {
    final verdict = _verdicts[key];
    final ok = verdict == _Verdict.yes;
    return Padding(
      padding: EdgeInsets.only(bottom: t.s16),
      child: Card2(
        fill: ok ? t.accentSoft : t.surface,
        padding: EdgeInsets.all(t.s20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                IconTile(icon: icon, dark: true, size: 52),
                SizedBox(width: t.s16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: t.bodyStrong.copyWith(fontSize: 17)),
                      if (detail.isNotEmpty)
                        Text(
                          detail,
                          style: t.secondary,
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  ),
                ),
                if (ok)
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: t.accent,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.check, color: t.accentInk, size: 20),
                  ),
              ],
            ),
            SizedBox(height: t.s12),
            Row(
              children: [
                Icon(Icons.people_outline, size: 18, color: t.muted),
                SizedBox(width: t.s8),
                Expanded(child: Text(_names(members), style: t.secondary)),
              ],
            ),
            if (verdict == _Verdict.no) ...[
              SizedBox(height: t.s8),
              Row(
                children: [
                  Expanded(
                    child: Text('Kept as people only', style: t.caption),
                  ),
                  TextLink(
                    label: 'Undo',
                    onTap: () => setState(() => _verdicts.remove(key)),
                  ),
                ],
              ),
            ] else if (!ok) ...[
              SizedBox(height: t.s12),
              Row(
                children: [
                  Expanded(
                    child: BlackButton(
                      label: yes,
                      icon: Icons.check,
                      onTap: () =>
                          setState(() => _verdicts[key] = _Verdict.yes),
                    ),
                  ),
                  SizedBox(width: t.s12),
                  SizedBox(
                    width: 112,
                    child: _WhiteButton(
                      label: 'Not really',
                      onTap: () => setState(() => _verdicts[key] = _Verdict.no),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _homeCard(Tokens t, HomeGuess h) {
    final kept = _verdicts[h] == _Verdict.yes;
    final unit = RegExp(
      r'\b(apt|unit|suite|#)\s*\S+',
      caseSensitive: false,
    ).firstMatch(h.address)?.group(0);
    return Padding(
      padding: EdgeInsets.only(bottom: t.s16),
      child: Card2(
        fill: t.bg,
        border: Border.all(color: t.line, width: 1.5),
        padding: EdgeInsets.all(t.s20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const IconTile(icon: Icons.home_outlined, size: 52),
                SizedBox(width: t.s16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        h.address.split(',').first,
                        style: t.bodyStrong.copyWith(fontSize: 17),
                      ),
                      Text(
                        ['Looks like a home', ?unit].join(' · '),
                        style: t.secondary,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            SizedBox(height: t.s12),
            Row(
              children: [
                Icon(Icons.people_outline, size: 18, color: t.muted),
                SizedBox(width: t.s8),
                Text(h.member.card.name, style: t.secondary),
              ],
            ),
            SizedBox(height: t.s12),
            kept
                ? Text('Kept as a person only', style: t.caption)
                : GreyButton(
                    label: 'Keep as a person only',
                    onTap: () => setState(() => _verdicts[h] = _Verdict.yes),
                  ),
          ],
        ),
      ),
    );
  }

  Widget _ready(Tokens t) {
    final done = _done!;
    Widget tile(int n, String label) => Expanded(
      child: Padding(
        padding: EdgeInsets.all(t.s16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('$n', style: t.display.copyWith(fontSize: 34)),
            Text(label, style: t.secondary),
          ],
        ),
      ),
    );
    Widget row(
      IconData icon,
      String title,
      String body,
      VoidCallback onTap, {
      bool last = false,
    }) => Tap(
      onTap: onTap,
      label: title,
      child: Container(
        padding: EdgeInsets.all(t.s16),
        decoration: BoxDecoration(
          border: last
              ? null
              : Border(
                  bottom: BorderSide(color: t.line, width: t.hairline),
                ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: t.bodyStrong.copyWith(fontSize: 17)),
                  Text(body, style: t.secondary),
                ],
              ),
            ),
            Icon(icon, color: t.ink),
          ],
        ),
      ),
    );
    return ListView(
      padding: EdgeInsets.symmetric(horizontal: t.gutter),
      children: [
        _StepTop(step: 3, first: false, onBack: _back),
        SizedBox(height: t.s24),
        Text(
          'Your directory is ready',
          style: t.display.copyWith(fontSize: 34),
        ),
        SizedBox(height: t.s8),
        Text(
          'You can change any of it later.',
          style: t.body.copyWith(color: t.muted),
        ),
        SizedBox(height: t.s20),
        Card2(
          padding: EdgeInsets.zero,
          child: IntrinsicHeight(
            child: Row(
              children: [
                tile(done.businesses, 'Businesses'),
                VerticalDivider(color: t.line, width: 1),
                tile(done.contacts, 'Contacts'),
                VerticalDivider(color: t.line, width: 1),
                tile(done.teammates, 'Teammates'),
              ],
            ),
          ),
        ),
        if (done.grouped.isNotEmpty) ...[
          SizedBox(height: t.s24),
          MicroLabelText('Grouped for you', color: t.muted),
          SizedBox(height: t.s8),
          for (final (name, n) in done.grouped)
            Container(
              padding: EdgeInsets.symmetric(vertical: t.s12),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: t.line, width: t.hairline),
                ),
              ),
              child: Row(
                children: [
                  IconTile(
                    icon: name == 'Your team'
                        ? Icons.groups_outlined
                        : Icons.apartment_outlined,
                    dark: true,
                    size: 52,
                  ),
                  SizedBox(width: t.s16),
                  Expanded(
                    child: Text(
                      name,
                      style: t.bodyStrong.copyWith(fontSize: 17),
                    ),
                  ),
                  Text(
                    '$n ${n == 1 ? 'person' : 'people'}',
                    style: t.secondary,
                  ),
                ],
              ),
            ),
        ],
        SizedBox(height: t.s24),
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(t.rXl),
            border: Border.all(color: t.line, width: 1.5),
          ),
          child: Column(
            children: [
              row(
                Icons.sync,
                'Add from phone contacts',
                'Bring in new people any time from + on Directory.',
                () => Navigator.of(context).pushReplacement(
                  fieldrRoute<void>(
                    (_) => const ContactSync(),
                    fullscreen: true,
                  ),
                ),
              ),
              row(
                Icons.ios_share,
                'Push to phone contacts',
                'Send people you add or change here back to your phone.',
                () => showPushSheet(context),
              ),
              Padding(
                padding: EdgeInsets.all(t.s16),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Ask about new businesses',
                            style: t.bodyStrong.copyWith(fontSize: 17),
                          ),
                          Text(
                            'When a new contact has a work address, we’ll check '
                            'with you first.',
                            style: t.secondary,
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      value: _askNew,
                      onChanged: (v) {
                        setState(() => _askNew = v);
                        _directory.book.setAskAboutNewBusinesses(v);
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: t.s24),
        _ArrowButton(
          label: widget.doneLabel,
          onTap: () => Navigator.of(context).pop(),
        ),
        SizedBox(height: t.s24),
      ],
    );
  }
}

class _WhiteButton extends StatelessWidget {
  const _WhiteButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Tap(
      onTap: onTap,
      label: label,
      child: Container(
        height: 52,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: t.bg,
          borderRadius: BorderRadius.circular(t.rMd),
        ),
        child: Text(label, style: t.bodyStrong),
      ),
    );
  }
}
