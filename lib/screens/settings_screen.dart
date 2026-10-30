import 'dart:io';

import 'package:flutter/material.dart';

import '../app_services.dart';
import '../app_theme.dart';
import '../design_tokens.dart';
import '../phone_contacts.dart';
import '../widgets/parts.dart';
import 'backup_actions.dart';
import 'brief_screens.dart';
import 'contact_sync.dart';
import 'push_sheet.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  AppServices? _services;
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
  void dispose() {
    _services?.book.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final s = _services!;
    try {
      final bytes = await s.book.storedBytes();
      final last = await s.book.lastBackup();
      final cloud = s.cloud.offered ? await s.cloud.isOn() : false;
      final contacts = await s.directory.access();
      if (!mounted) return;
      setState(() {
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
            ],
          ],
        ),
      ),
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
