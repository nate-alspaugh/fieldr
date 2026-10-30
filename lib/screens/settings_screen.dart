import 'dart:io';

import 'package:flutter/material.dart';

import '../app_services.dart';
import '../app_theme.dart';
import '../design_tokens.dart';
import '../phone_contacts.dart';
import '../widgets/parts.dart';
import '../phone_access.dart';
import '../profile.dart';
import '../remembered.dart';
import 'access_parts.dart';
import 'backup_actions.dart';
import 'brief_screens.dart';
import 'calendar_choice.dart';
import 'contact_sync.dart';
import 'profile_parts.dart';
import 'push_sheet.dart';

class SettingsAvatar extends StatefulWidget {
  const SettingsAvatar({super.key, this.size = 48});

  final double size;

  @override
  State<SettingsAvatar> createState() => _SettingsAvatarState();
}

class _SettingsAvatarState extends State<SettingsAvatar> {
  AppServices? _services;
  String _initial = '';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final services = Services.of(context);
    if (_services == services) return;
    _services?.book.removeListener(_load);
    _services = services..book.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    _services?.book.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final name = (await _services!.book.repName() ?? '').trim();
    if (!mounted) return;
    setState(() => _initial = name.isEmpty ? '' : name[0].toUpperCase());
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Tap(
      label: 'Settings',
      onTap: () => Navigator.of(context).push(
        fieldrRoute<void>((_) => const SettingsScreen()),
      ),
      child: Container(
        width: widget.size,
        height: widget.size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: t.ink, shape: BoxShape.circle),
        child: _initial.isEmpty
            ? Icon(Icons.person_outline, color: t.onInk, size: 22)
            : Text(
                _initial,
                style: t.heading.copyWith(color: t.onInk),
              ),
      ),
    );
  }
}

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  AppServices? _services;
  Profile? _profile;
  Map<Access, AccessState> _access = {};
  late final AppLifecycleListener _lifecycle;
  int? _bytes;
  DateTime? _lastBackup;
  bool? _cloudOn;
  ContactsAccess? _contacts;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final services = Services.of(context);
    if (_services == services) return;
    _services?.book.removeListener(_load);
    _services = services..book.addListener(_load);
    _load();
  }

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _load);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _services?.book.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final s = _services!;
    try {
      final profile = await s.book.profile();
      final access = {
        for (final a in Access.values) a: await s.access.state(a),
      };
      final bytes = await s.book.storedBytes();
      final last = await s.book.lastBackup();
      final cloud = s.cloud.offered ? await s.cloud.isOn() : false;
      final contacts = await s.directory.access();
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _access = access;
        _contacts = contacts;
        _bytes = bytes;
        _lastBackup = last;
        _cloudOn = cloud;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = 'Settings couldn’t be read.');
    }
  }

  Future<void> _save(Profile profile) async {
    try {
      await _services!.book.saveProfile(profile);
    } catch (e) {
      if (mounted) showToast(context, 'That couldn’t be saved. Try again.');
    }
  }

  Future<void> _editText({
    required String title,
    required String initial,
    required Profile Function(String) apply,
  }) async {
    final text = await askText(context, title: title, initial: initial);
    if (text == null) return;
    await _save(apply(text));
  }

  Future<void> _editStart() async {
    final picked = await showSheet<(String, StartPlace?)>(
      context,
      (_) => _StartSheet(label: _profile!.startLabel),
    );
    if (picked == null) return;
    try {
      final s = _services!;
      await s.book.setStart(
        picked.$1,
        spot: picked.$2 ?? await findStart(s, picked.$1),
      );
    } catch (e) {
      if (mounted) showToast(context, 'That couldn’t be saved. Try again.');
    }
  }

  Future<void> _editHours() async {
    final hours = await pickWorkHours(context, _profile!.hours);
    if (hours != null) await _save(_profile!.copyWith(hours: hours));
  }

  Future<void> _turnOn(Access access) async {
    final phone = _services!.access;
    if (_access[access] == AccessState.blocked) {
      await phone.openSettings();
      return;
    }
    final state = await phone.ask(access);
    if (mounted) setState(() => _access = {..._access, access: state});
  }

  Future<void> _addFromPhone() async {
    final directory = _services!.directory;
    var access = await directory.access();
    if (access != ContactsAccess.granted) access = await directory.askAccess();
    if (!mounted) return;
    setState(() => _contacts = access);
    if (access != ContactsAccess.granted) {
      showToast(context, 'Contacts are off for fieldr.');
      return;
    }
    await Navigator.of(context).push(
      fieldrRoute<void>((_) => const ContactSync(), fullscreen: true),
    );
  }

  Future<void> _retryContacts() async {
    final directory = _services!.directory;
    if (_contacts == ContactsAccess.blocked) {
      await directory.contacts.openSettings();
    } else {
      await directory.askAccess();
    }
    await _load();
  }

  String get _cloudName => Platform.isIOS ? 'iCloud' : 'Google';

  Future<void> _setCloud(bool on) async {
    final s = _services!;
    if (on && !await _confirmCloud()) return;
    try {
      await s.cloud.turn(on);
    } catch (e) {
      if (mounted) showToast(context, 'Cloud backup couldn’t be changed.');
    }
    await _load();
  }

  Future<bool> _confirmCloud() async {
    final yes = await showSheet<bool>(context, (c) {
      final t = Tokens.of(c);
      return Column(
        key: const Key('cloud-warning'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Copy your notes off this phone?', style: t.sectionTitle),
          SizedBox(height: t.s12),
          Card2(
            fill: t.caution.wash,
            child: Text(
              'Your phone will copy every recording, transcript and note to '
              'your $_cloudName account. They leave this phone and are kept '
              'by ${Platform.isIOS ? 'Apple' : 'Google'}.',
              style: t.body,
            ),
          ),
          SizedBox(height: t.s12),
          if (!Platform.isIOS) ...[
            Text(
              'Google keeps at most 25 MB for each app. Once your notes pass '
              'that, Google skips the backup.',
              style: t.secondary,
            ),
            SizedBox(height: t.s8),
          ],
          Text(
            'Back up to Files keeps working either way.',
            style: t.secondary,
          ),
          SizedBox(height: t.s20),
          BlackButton(
            label: 'Turn on cloud backup',
            onTap: () => Navigator.of(c).pop(true),
          ),
          SizedBox(height: t.s8),
          GreyButton(
            label: 'Keep it off',
            onTap: () => Navigator.of(c).pop(false),
          ),
        ],
      );
    });
    return yes == true;
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final s = Services.of(context);
    final bytes = _bytes;
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.fromLTRB(t.gutter, 0, t.gutter, t.s32),
          children: [
            TopBar(
              leading: RoundIconButton(
                icon: Icons.arrow_back,
                label: 'Back',
                onTap: () => Navigator.of(context).maybePop(),
              ),
              title: 'Settings',
            ),
            SizedBox(height: t.s16),
            if (_error != null)
              ErrorState(message: _error!, onRetry: _load)
            else if (bytes == null)
              const LoadingState()
            else ...[
              const SectionHeader(title: 'Profile'),
              SizedBox(height: t.s12),
              _profileCard(t, _profile!),
              SizedBox(height: t.s32),
              const SectionHeader(title: 'Calendar'),
              SizedBox(height: t.s12),
              Card2(
                padding: EdgeInsets.zero,
                fill: t.bg,
                border: Border.all(color: t.line, width: t.hairline),
                child: const CalendarChoiceRow(last: true),
              ),
              SizedBox(height: t.s32),
              const SectionHeader(title: 'Contacts'),
              SizedBox(height: t.s12),
              Card2(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    _Row(
                      key: const Key('settings-contacts-add'),
                      icon: Icons.sync,
                      title: 'Add from phone contacts',
                      body: 'Bring in people who aren’t in your Directory yet.',
                      onTap: _addFromPhone,
                    ),
                    Divider(height: t.hairline, thickness: t.hairline, color: t.line),
                    _Row(
                      key: const Key('settings-contacts-push'),
                      icon: Icons.ios_share,
                      title: 'Push to phone contacts',
                      body: 'See what’s new or changed here, then send it to your phone.',
                      onTap: () => showPushSheet(context),
                    ),
                    if (_contacts != ContactsAccess.granted) ...[
                      Divider(height: t.hairline, thickness: t.hairline, color: t.line),
                      _Row(
                        key: const Key('settings-contacts-retry'),
                        icon: Icons.refresh,
                        title: 'Retry contact access',
                        body: _contacts == ContactsAccess.blocked
                            ? 'Contacts are off for fieldr. Opens your phone’s settings.'
                            : 'Contacts are off for fieldr. Ask again.',
                        onTap: _retryContacts,
                      ),
                    ],
                  ],
                ),
              ),
              SizedBox(height: t.s32),
              const BriefTimesSection(),
              SizedBox(height: t.s32),
              const SectionHeader(title: 'Phone access'),
              SizedBox(height: t.s12),
              Card2(
                padding: EdgeInsets.symmetric(horizontal: t.s16),
                fill: t.bg,
                border: Border.all(color: t.line, width: t.hairline),
                child: Column(
                  children: [
                    for (final a in Access.values)
                      _accessRow(a),
                  ],
                ),
              ),
              for (final a in Access.values)
                if (a != Access.contacts &&
                    !(_access[a] ?? AccessState.allowed).settled) ...[
                  SizedBox(height: t.s12),
                  AccessOff(
                    access: a,
                    state: _access[a]!,
                    onRetry: () => _turnOn(a),
                  ),
                ],
              SizedBox(height: t.s32),
              const SectionHeader(title: 'Backup'),
              SizedBox(height: t.s12),
              Card2(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    _Row(
                      key: const Key('settings-backup'),
                      icon: Icons.save_alt,
                      title: 'Back up to Files',
                      body: '${sizeText(bytes)} · '
                          '${lastBackupText(_lastBackup, s.now())}',
                      onTap: () => runBackup(context),
                    ),
                    Divider(height: t.hairline, thickness: t.hairline, color: t.line),
                    _Row(
                      key: const Key('settings-restore'),
                      icon: Icons.settings_backup_restore,
                      title: 'Restore from a backup',
                      body: 'Adds notes that aren’t here yet. Never replaces '
                          'or removes anything.',
                      onTap: () => runRestore(context),
                    ),
                  ],
                ),
              ),
              if (s.cloud.offered) ...[
                SizedBox(height: t.s32),
                const SectionHeader(title: 'Phone cloud backup'),
                SizedBox(height: t.s12),
                Card2(
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Back up to $_cloudName', style: t.rowTitle),
                            SizedBox(height: t.s2),
                            Text(
                              _cloudOn == true
                                  ? 'On. Your phone copies recordings and '
                                      'notes to $_cloudName.'
                                  : 'Off. Recordings and notes stay out of '
                                      '$_cloudName.',
                              style: t.caption,
                            ),
                          ],
                        ),
                      ),
                      SizedBox(width: t.s12),
                      Switch(
                        key: const Key('cloud-switch'),
                        value: _cloudOn == true,
                        activeThumbColor: t.bg,
                        activeTrackColor: t.ink,
                        onChanged: _cloudOn == null ? null : _setCloud,
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

extension on _SettingsScreenState {
  Widget _accessRow(Access a) {
    final row = AccessRow(
      key: Key('settings-access-${a.name}'),
      access: a,
      state: _access[a] == AccessState.notAsked
          ? AccessState.denied
          : _access[a],
      last: a == Access.values.last,
    );
    if ((_access[a] ?? AccessState.allowed).settled) return row;
    return Tap(
      label: AccessText.of[a]!.title,
      onTap: () => _turnOn(a),
      child: row,
    );
  }

  Widget _profileCard(Tokens t, Profile p) => Card2(
        padding: EdgeInsets.zero,
        fill: t.bg,
        border: Border.all(color: t.line, width: t.hairline),
        child: Column(
          children: [
            FieldRow(
              key: const Key('settings-name'),
              icon: Icons.person_outline,
              label: 'Name',
              value: p.name,
              onTap: () => _editText(
                title: 'Your name',
                initial: p.name,
                apply: (v) => p.copyWith(name: v),
              ),
            ),
            FieldRow(
              key: const Key('settings-signoff'),
              icon: Icons.draw_outlined,
              label: 'Sign-off',
              value: p.signOffOrName,
              onTap: () => _editText(
                title: 'How your messages end',
                initial: p.signOffOrName,
                apply: (v) => p.copyWith(signOff: v),
              ),
            ),
            FieldRow(
              key: const Key('settings-domain'),
              icon: Icons.alternate_email,
              label: 'Work email',
              value: p.workDomain.isEmpty ? '' : '@${p.workDomain}',
              onTap: () => _editText(
                title: 'Your work email',
                initial: p.workDomain,
                apply: (v) => p.copyWith(workDomain: v),
              ),
            ),
            FieldRow(
              key: const Key('settings-start'),
              icon: Icons.home_outlined,
              label: 'Day starts from',
              value: p.startLabel,
              onTap: _editStart,
            ),
            FieldRow(
              key: const Key('settings-hours'),
              icon: Icons.schedule,
              label: 'Work hours',
              value: hoursText(p.hours),
              onTap: _editHours,
              last: true,
            ),
          ],
        ),
      );
}

class _StartSheet extends StatefulWidget {
  const _StartSheet({required this.label});

  final String label;

  @override
  State<_StartSheet> createState() => _StartSheetState();
}

class _StartSheetState extends State<_StartSheet> {
  late final TextEditingController _text =
      TextEditingController(text: widget.label);
  StartPlace? _spot;
  bool _locating = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _locate() async {
    setState(() => _locating = true);
    final spot = await Services.of(context).whereabouts.here(ask: true);
    if (!mounted) return;
    setState(() {
      _locating = false;
      if (spot != null) {
        _spot = StartPlace(lat: spot.lat, lng: spot.lng);
        if (_text.text.trim().isEmpty) _text.text = 'Home';
      }
    });
    if (spot == null) {
      showToast(context, 'fieldr couldn’t find where you are. Type it in.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Where your day starts', style: t.sectionTitle),
        SizedBox(height: t.s12),
        TextField(
          key: const Key('start-text'),
          controller: _text,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          style: t.body,
          decoration: const InputDecoration(hintText: 'Home, or a street address'),
          onChanged: (_) => setState(() => _spot = null),
        ),
        SizedBox(height: t.s12),
        Align(
          alignment: Alignment.centerLeft,
          child: _spot != null
              ? Text('Saved where you are now', style: t.caption)
              : TextLink(
                  label: _locating
                      ? 'Finding where you are…'
                      : 'Use where I am now',
                  onTap: _locating ? null : _locate,
                ),
        ),
        SizedBox(height: t.s20),
        BlackButton(
          label: 'Save',
          onTap: () => Navigator.of(context).pop((_text.text, _spot)),
        ),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String body;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Tap(
      onTap: onTap,
      label: title,
      child: Padding(
        padding: EdgeInsets.all(t.s16),
        child: Row(
          children: [
            IconTile(icon: icon, fill: t.bg, size: 44),
            SizedBox(width: t.s12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: t.rowTitle),
                  SizedBox(height: t.s2),
                  Text(body, style: t.caption),
                ],
              ),
            ),
            SizedBox(width: t.s8),
            Icon(Icons.chevron_right, size: 20, color: t.faint),
          ],
        ),
      ),
    );
  }
}
