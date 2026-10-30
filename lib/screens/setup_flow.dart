import 'package:flutter/material.dart';

import '../app_services.dart';
import '../app_theme.dart';
import '../design_tokens.dart';
import '../note_book.dart';
import '../phone_access.dart';
import '../phone_contacts.dart';
import '../profile.dart';
import '../remembered.dart';
import '../widgets/parts.dart';
import 'access_parts.dart';
import 'calendar_choice.dart';
import 'contact_sync.dart';
import 'profile_parts.dart';

enum SetupStep { welcome, name, work, access, download, contacts, calendar }

class SetupFlow extends StatefulWidget {
  const SetupFlow({super.key, required this.onDone});

  final VoidCallback onDone;

  @override
  State<SetupFlow> createState() => _SetupFlowState();
}

class _SetupFlowState extends State<SetupFlow> {
  SetupStep _step = SetupStep.welcome;
  final TextEditingController _name = TextEditingController();
  final TextEditingController _signOff = TextEditingController();
  final TextEditingController _domain = TextEditingController();
  final TextEditingController _start = TextEditingController();
  bool _signOffTyped = false;
  WorkHours _hours = const WorkHours();
  StartPlace? _spot;
  bool _locating = false;
  Map<Access, AccessState> _access = {};
  bool _asked = false;
  bool _asking = false;
  bool _syncing = false;
  bool _started = false;
  late final AppLifecycleListener _lifecycle;

  static const int _numbered = 6;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _readAccess);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _prefill();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    for (final c in [_name, _signOff, _domain, _start]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _prefill() async {
    final profile = await Services.of(context).book.profile();
    if (!mounted) return;
    setState(() {
      _name.text = profile.name;
      _signOff.text = profile.signOff;
      _signOffTyped = profile.signOff.isNotEmpty;
      _domain.text = profile.workDomain;
      _start.text = profile.startLabel;
      _hours = profile.hours;
    });
  }

  Future<void> _readAccess() async {
    final phone = Services.of(context).access;
    final states = {for (final a in Access.values) a: await phone.state(a)};
    if (!mounted) return;
    setState(() {
      _access = {
        for (final a in Access.values)
          a: _asked && states[a] == AccessState.notAsked
              ? AccessState.denied
              : states[a]!,
      };
    });
  }

  void _go(SetupStep step) {
    FocusScope.of(context).unfocus();
    setState(() => _step = step);
    if (step == SetupStep.access ||
        step == SetupStep.contacts ||
        step == SetupStep.calendar) {
      _readAccess();
    }
  }

  void _next() => _go(SetupStep.values[_step.index + 1]);

  void _back() => _go(SetupStep.values[_step.index - 1]);

  void _nameChanged(String name) {
    if (!_signOffTyped) {
      _signOff.text = Profile(name: name).firstName;
    }
    setState(() {});
  }

  Future<void> _saveName() async {
    final book = Services.of(context).book;
    final profile = await book.profile();
    await book.saveProfile(
      profile.copyWith(name: _name.text, signOff: _signOff.text),
    );
    _next();
  }

  Future<void> _locate() async {
    setState(() => _locating = true);
    final spot = await Services.of(context).whereabouts.here(ask: true);
    if (!mounted) return;
    setState(() {
      _locating = false;
      if (spot != null) {
        _spot = StartPlace(lat: spot.lat, lng: spot.lng);
        if (_start.text.trim().isEmpty) _start.text = 'Home';
      }
    });
    if (spot == null) {
      showToast(context, 'fieldr couldn’t find where you are. Type it in.');
    }
  }

  Future<void> _pickHours() async {
    final hours = await pickWorkHours(context, _hours);
    if (hours != null) setState(() => _hours = hours);
  }

  Future<void> _saveWork() async {
    final services = Services.of(context);
    final book = services.book;
    final profile = await book.profile();
    await book.saveProfile(
      profile.copyWith(workDomain: _domain.text, hours: _hours),
    );
    if (_spot != null || _start.text.trim() != profile.startLabel) {
      await book.setStart(
        _start.text,
        spot: _spot ?? await findStart(services, _start.text),
      );
    }
    if (mounted) _next();
  }

  Future<void> _askAll() async {
    final phone = Services.of(context).access;
    setState(() => _asking = true);
    for (final a in Access.values) {
      if ((_access[a] ?? AccessState.notAsked).settled) continue;
      final state = await phone.ask(a);
      if (!mounted) return;
      setState(() => _access = {..._access, a: state});
    }
    if (!mounted) return;
    setState(() {
      _asking = false;
      _asked = true;
    });
  }

  Future<void> _retry(Access access) async {
    final phone = Services.of(context).access;
    if (_access[access] == AccessState.blocked) {
      await phone.openSettings();
      return;
    }
    final state = await phone.ask(access);
    if (mounted) setState(() => _access = {..._access, access: state});
  }

  Future<void> _download(DownloadChoice choice) async {
    final services = Services.of(context);
    await services.book.setDownloadChoice(choice);
    if (choice == DownloadChoice.now) services.readiness.start();
    _next();
  }

  Future<void> _syncContacts() async {
    final directory = Services.of(context).directory;
    setState(() => _syncing = true);
    var access = await directory.access();
    if (access != ContactsAccess.granted) access = await directory.askAccess();
    if (!mounted) return;
    setState(() => _syncing = false);
    if (access != ContactsAccess.granted) {
      await _readAccess();
      return;
    }
    await Navigator.of(context).push(
      fieldrRoute<void>(
        (_) => const ContactSync(doneLabel: 'Continue setup'),
        fullscreen: true,
      ),
    );
    if (mounted) _next();
  }

  Future<void> _finish() async {
    await Services.of(context).book.markSetupDone();
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return PopScope(
      canPop: _step == SetupStep.welcome,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: t.gutter),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_step != SetupStep.welcome) ...[
                  TopBar(
                    leading: RoundIconButton(
                      icon: Icons.chevron_left,
                      label: 'Back',
                      size: 44,
                      onTap: _back,
                    ),
                    title: 'Step ${_step.index} of $_numbered',
                  ),
                  SizedBox(height: t.s16),
                  ProgressSegments(
                    done: _step.index,
                    total: _numbered,
                    color: t.ink,
                  ),
                ],
                Expanded(
                  child: AnimatedSwitcher(
                    duration: motion(context, t.standard),
                    child: KeyedSubtree(
                      key: ValueKey(_step),
                      child: _body(t),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _body(Tokens t) => switch (_step) {
        SetupStep.welcome => _Step(
            art: FieldrLogo(width: 156, color: t.ink),
            title: 'Your day in the field, handled.',
            body: 'Talk through each visit. fieldr ticks off your talking '
                'points as you say them and pulls out the follow-ups.',
            actions: [
              BlackButton(label: 'Get started', onTap: _next),
            ],
          ),
        SetupStep.name => _Step(
            title: 'What should we call you?',
            body: 'Your name goes on your notes. Your sign-off ends the '
                'messages fieldr drafts for you.',
            fields: [
              TextField(
                key: const Key('setup-name'),
                controller: _name,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                style: t.body,
                decoration: const InputDecoration(hintText: 'Your name'),
                onChanged: _nameChanged,
              ),
              FieldLabel(
                label: 'Sign-off',
                child: TextField(
                  key: const Key('setup-signoff'),
                  controller: _signOff,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.done,
                  style: t.body,
                  decoration: const InputDecoration(hintText: 'Like “Nate”'),
                  onChanged: (_) => setState(() => _signOffTyped = true),
                  onSubmitted: (_) {
                    if (_name.text.trim().isNotEmpty) _saveName();
                  },
                ),
              ),
            ],
            actions: [
              BlackButton(
                label: 'Continue',
                onTap: _name.text.trim().isEmpty ? null : _saveName,
              ),
            ],
          ),
        SetupStep.work => _Step(
            title: 'About your work',
            body: 'fieldr uses these to spot your teammates and plan your '
                'day. You can change them later in Settings.',
            fields: [
              FieldLabel(
                label: 'Work email',
                child: TextField(
                  key: const Key('setup-domain'),
                  controller: _domain,
                  keyboardType: TextInputType.emailAddress,
                  autocorrect: false,
                  textInputAction: TextInputAction.next,
                  style: t.body,
                  decoration: const InputDecoration(
                    hintText: 'you@yourcompany.com',
                  ),
                ),
              ),
              FieldLabel(
                label: 'Your day starts from',
                child: TextField(
                  key: const Key('setup-start'),
                  controller: _start,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.done,
                  style: t.body,
                  decoration: const InputDecoration(
                    hintText: 'Home, or a street address',
                  ),
                  onChanged: (_) => setState(() => _spot = null),
                ),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: _spot != null
                    ? Row(
                        children: [
                          Icon(
                            Icons.check_circle,
                            size: 18,
                            color: t.affirmative.dark,
                          ),
                          SizedBox(width: t.s6),
                          Text('Saved where you are now', style: t.caption),
                        ],
                      )
                    : TextLink(
                        label: _locating
                            ? 'Finding where you are…'
                            : 'Use where I am now',
                        onTap: _locating ? null : _locate,
                      ),
              ),
              FieldLabel(
                label: 'Work hours',
                child: WorkHoursField(
                  key: const Key('setup-hours'),
                  hours: _hours,
                  onTap: _pickHours,
                ),
              ),
            ],
            actions: [
              BlackButton(label: 'Continue', onTap: _saveWork),
            ],
          ),
        SetupStep.access => _Step(
            title: 'Let fieldr use your phone',
            body: 'fieldr asks for all of these now, once. You can change '
                'any of them later in Settings.',
            fields: [
              Column(
                children: [
                  for (final a in Access.values)
                    AccessRow(
                      access: a,
                      state: _access[a],
                      last: a == Access.values.last,
                    ),
                ],
              ),
              for (final a in Access.values)
                if (_access[a] == AccessState.denied ||
                    _access[a] == AccessState.blocked)
                  AccessOff(
                    access: a,
                    state: _access[a]!,
                    onRetry: () => _retry(a),
                  ),
            ],
            actions: [
              if (!_asked &&
                  Access.values
                      .any((a) => !(_access[a] ?? AccessState.notAsked).settled))
                BlackButton(
                  label: 'Allow all',
                  busy: _asking,
                  onTap: _asking ? null : _askAll,
                )
              else
                BlackButton(label: 'Continue', onTap: _next),
            ],
          ),
        SetupStep.download => _Step(
            art: IconTile(icon: Icons.download_outlined, size: 64),
            title: 'Download now on Wi-Fi?',
            body: 'fieldr’s AI is about 2.7 GB and downloads once, in the '
                'background. You can look around while it does. Record '
                'shows how far along it is.',
            actions: [
              BlackButton(
                label: 'Download now',
                onTap: () => _download(DownloadChoice.now),
              ),
              GreyButton(
                label: 'Later',
                onTap: () => _download(DownloadChoice.later),
              ),
            ],
          ),
        SetupStep.contacts => _Step(
            art: IconTile(icon: Icons.contacts_outlined, size: 64),
            title: 'Bring in the people you visit',
            body: 'Pick contacts from your phone. We’ll spot which ones work '
                'at a business from their address, and group people under it.',
            fields: [
              if (_access[Access.contacts] == AccessState.denied ||
                  _access[Access.contacts] == AccessState.blocked ||
                  _access[Access.contacts] == AccessState.notAsked)
                AccessOff(
                  access: Access.contacts,
                  state: _access[Access.contacts]!,
                  onRetry: () => _retry(Access.contacts),
                ),
            ],
            actions: [
              if (_access[Access.contacts] == AccessState.allowed)
                BlackButton(
                  label: 'Sync contacts',
                  icon: Icons.sync,
                  busy: _syncing,
                  onTap: _syncing ? null : _syncContacts,
                ),
              GreyButton(label: 'Skip for now', onTap: _next),
            ],
          ),
        SetupStep.calendar => _Step(
            title: 'Which calendar gets your visits?',
            body: calendarChoiceWhy,
            fields: [
              if (_access[Access.calendar] == AccessState.allowed)
                CalendarChoices(
                  onChoose: Services.of(context).calendar.choose,
                )
              else if (_access[Access.calendar] == AccessState.notOnDevice)
                Text(
                  'Calendar sync works on a phone.',
                  style: t.body.copyWith(color: t.muted),
                )
              else if (_access[Access.calendar] != null)
                AccessOff(
                  access: Access.calendar,
                  state: _access[Access.calendar]!,
                  onRetry: () => _retry(Access.calendar),
                ),
            ],
            actions: [
              BlackButton(label: 'Finish setup', onTap: _finish),
            ],
          ),
      };
}

class _Step extends StatelessWidget {
  const _Step({
    this.art,
    required this.title,
    required this.body,
    this.fields = const [],
    required this.actions,
  });

  final Widget? art;
  final String title;
  final String body;
  final List<Widget> fields;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            padding: EdgeInsets.only(top: art == null ? t.s32 : t.s48),
            children: [
              if (art != null) ...[
                Align(alignment: Alignment.centerLeft, child: art!),
                SizedBox(height: t.s32),
              ],
              Text(title, style: t.display),
              SizedBox(height: t.s12),
              Text(body, style: t.body.copyWith(color: t.muted)),
              for (final field in fields) ...[SizedBox(height: t.s20), field],
              SizedBox(height: t.s16),
            ],
          ),
        ),
        for (final action in actions) ...[
          action,
          SizedBox(height: t.s12),
        ],
        SizedBox(height: t.s8),
      ],
    );
  }
}
