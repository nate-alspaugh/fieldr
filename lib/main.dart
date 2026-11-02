import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_edge_ai/flutter_edge_ai.dart';
import 'package:flutter_edge_ai_litertlm/flutter_edge_ai_litertlm.dart';
import 'package:permission_handler/permission_handler.dart';

import 'app_paths.dart';
import 'app_services.dart';
import 'app_theme.dart';
import 'brief_desk.dart';
import 'calendar_sync.dart';
import 'checklist_store.dart';
import 'cloud_backup.dart';
import 'dev_auto_notes.dart';
import 'diag_log.dart';
import 'directory_book.dart';
import 'directory_rules.dart';
import 'engine_choice.dart';
import 'entry_archive.dart';
import 'entry_screen.dart';
import 'feed_transcriber.dart';
import 'judge_gate.dart';
import 'judge_model.dart';
import 'lab.dart';
import 'local_brief_notices.dart';
import 'model_readiness.dart';
import 'note_book.dart';
import 'note_playback.dart';
import 'note_writers.dart';
import 'people.dart';
import 'phone_access.dart';
import 'remember_writers.dart';
import 'phone_calendar.dart';
import 'phone_contacts.dart';
import 'places.dart';
import 'screens/app_root.dart';
import 'sherpa_transcriber.dart';
import 'task_drafts.dart';
import 'transcriber.dart';
import 'visit_calendar.dart';
import 'whereabouts.dart';

const bool _devScreen =
    Lab.enabled ||
    int.fromEnvironment('FN_MAC_REPLAYS') > 0 ||
    bool.fromEnvironment('FN_DEV');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await DiagLog.init();
  await _importLastEntry();
  await _seedDevDirectory();
  await _applyCloudBackup();
  await FlutterEdgeAi.initialize(inferenceEngines: const [LiteRtLmEngine()]);
  if (_devScreen) {
    runApp(const DevApp());
    return;
  }
  final services = await _services();
  final navigator = GlobalKey<NavigatorState>();
  final speech = services.speech;
  if (DevAutoNotes.enabled) {
    await services.book.markSetupDone();
    if (DevAutoNotes.repName.isNotEmpty) {
      await services.book.setRepName(DevAutoNotes.repName);
    }
  }
  runApp(FieldrApp(services: services, navigator: navigator));
  if (!DevAutoNotes.enabled) unawaited(services.briefs.start());
  final facts = services.facts;
  if (facts != null) {
    services.readiness.addListener(() {
      if (services.readiness.isReady) unawaited(facts.wake());
    });
    unawaited(facts.wake());
  }
  final examples = services.examples;
  if (examples != null) {
    services.readiness.addListener(() {
      if (services.readiness.isReady) unawaited(examples.wake());
    });
    unawaited(examples.wake());
  }
  if (DevAutoNotes.enabled && speech is FeedTranscriber) {
    unawaited(
      DevAutoNotes(
        services: services,
        feed: speech,
        navigator: navigator,
      ).run(),
    );
  }
}

Future<void> _importLastEntry() async {
  try {
    final archive = await EntryArchive.forApp();
    final result = await archive.importLastEntry();
    DiagLog.line('FNIMPORT ${result.outcome.name} note=${result.noteId}');
  } catch (e) {
    DiagLog.line('FNIMPORT failed: $e');
  }
}

Future<void> _seedDevDirectory() async {
  try {
    final archive = await EntryArchive.forApp();
    final file = File('${archive.root.path}/dev-directory.json');
    if (!file.existsSync()) return;
    if ((await archive.directory.people()).isNotEmpty) return;
    final rows = [
      for (final json in jsonDecode(file.readAsStringSync()) as List)
        Person.fromJson(json as Map<String, dynamic>),
    ];
    final directory = DirectoryBook(book: NoteBook(archive));
    final incoming = [
      for (final p in rows)
        IncomingContact(
          card: ContactCard(
            name: p.name,
            company: p.teammate ? '' : p.company,
            phone: p.phone,
            email: p.email,
          ),
        ),
    ];
    final customers = [
      for (final (i, p) in rows.indexed)
        if (!p.teammate) incoming[i],
    ];
    final done = await directory.bringIn(SyncChoices(
      picked: incoming,
      team: [
        for (final (i, p) in rows.indexed)
          if (p.teammate) incoming[i],
      ],
      businesses: BusinessSpotter.spot(customers).businesses,
      origin: PersonOrigin.seed,
    ));
    for (final (i, p) in rows.indexed) {
      if (!p.takesOrders) continue;
      final saved = (await archive.directory.people())
          .firstWhere((s) => s.name == p.name && s.teammate);
      await archive.directory.savePerson(saved.copyWith(takesOrders: true));
      DiagLog.line('FNPEOPLE dev seed takes orders ${incoming[i].card.name}');
    }
    DiagLog.line(
      'FNPEOPLE dev seed businesses=${done.businesses} '
      'contacts=${done.contacts} team=${done.teammates} of ${rows.length}',
    );
  } catch (e) {
    DiagLog.line('FNPEOPLE dev seed failed: $e');
  }
}

Future<void> _applyCloudBackup() async {
  try {
    await CloudBackup.apply();
  } catch (e) {
    DiagLog.line('FNBACKUP apply failed: $e');
  }
}

Future<AppServices> _services() async {
  final book = NoteBook(await EntryArchive.forApp());
  await book.ensureSeeded(legacy: await ChecklistStore().load());
  final Transcriber speech =
      FeedTranscriber.wavFromEnvironment.isEmpty && !DevAutoNotes.enabled
      ? SherpaTranscriber()
      : FeedTranscriber(
          SherpaTranscriber(),
          '${(await AppPaths.files()).path}/'
          '${FeedTranscriber.wavFromEnvironment}',
        );
  final model = JudgeModel();
  final judge = JudgeGate(model);
  final readiness = ModelReadiness(
    prepareSpeech: (progress) async {
      if (!await speech.init(onDownload: progress)) {
        throw StateError('Speech recognition failed to load.');
      }
    },
    prepareModel: (progress) => model.ensureReady(onDownload: progress),
  );
  if (await book.downloadChoice() == DownloadChoice.now) readiness.start();
  final calendar = CalendarSync(book: book, phone: const ChannelPhoneCalendar());
  await _devCalendar(calendar);
  calendar.watch();
  return AppServices(
    book: book,
    readiness: readiness,
    speech: speech,
    engine: buildEngine(judge),
    playback: NotePlayback(JustAudioOut()),
    askMic: _askMic,
    noteWriter: GemmaNoteWriter(judge),
    topicWriter: GemmaTopicWriter(model, judge),
    directory: DirectoryBook(
      book: book,
      contacts: await _phoneContacts(),
      places: DevicePlaces(lookupOff: _noLookup, gpsOff: Platform.isMacOS),
    ),
    facts: FactKeeper(book: book, writer: GemmaFactWriter(model, judge)),
    examples: TopicExamples(
      book: book,
      writer: GemmaExampleWriter(model, judge),
    ),
    tipWriter: GemmaTipWriter(model, judge),
    briefs: BriefDesk(
      book: book,
      notices: LocalBriefNotices(),
      whereabouts: const PhoneWhereabouts(),
    ),
    drafts: GemmaDraftWriter(model, judge),
    whereabouts: const PhoneWhereabouts(),
    access: const PermissionPhoneAccess(),
    calendar: calendar,
  );
}

const bool _noLookup = bool.fromEnvironment('FN_NO_LOOKUP');

Future<PhoneContacts> _phoneContacts() async {
  final dev = File(
    '${(await AppPaths.files()).path}/${DevPhoneContacts.fileName}',
  );
  if (dev.existsSync()) return DevPhoneContacts(dev);
  if (Platform.isAndroid || Platform.isIOS) return const DevicePhoneContacts();
  return const NoPhoneContacts();
}

const String _devCalendarName = String.fromEnvironment('FN_CALENDAR');

Future<void> _devCalendar(CalendarSync sync) async {
  if (_devCalendarName.isEmpty || await sync.chosen() != null) return;
  try {
    final match = (await sync.phone.calendars())
        .where((c) => c.name == _devCalendarName)
        .firstOrNull;
    DiagLog.line('FNCALSYNC dev calendar "$_devCalendarName" '
        '${match == null ? 'not found' : 'id=${match.id}'}');
    if (match != null) {
      await sync.choose(ChosenCalendar(id: match.id, name: match.name));
    }
  } catch (e) {
    DiagLog.line('FNCALSYNC dev calendar failed: $e');
  }
}

Future<MicAccess> _askMic() async {
  if (Platform.isMacOS) return MicAccess.granted;
  final status = await Permission.microphone.request();
  if (status.isGranted) {
    if (Platform.isAndroid) await Permission.notification.request();
    return MicAccess.granted;
  }
  if (status.isPermanentlyDenied || status.isRestricted) {
    return MicAccess.blocked;
  }
  return MicAccess.denied;
}

class FieldrApp extends StatelessWidget {
  const FieldrApp({super.key, required this.services, this.navigator});

  final AppServices services;
  final GlobalKey<NavigatorState>? navigator;

  @override
  Widget build(BuildContext context) => MaterialApp(
    navigatorKey: navigator,
    title: 'fieldr',
    debugShowCheckedModeBanner: false,
    theme: fieldrTheme(),
    builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Services(services: services, child: child!),
    ),
    home: const AppRoot(),
  );
}

class DevApp extends StatelessWidget {
  const DevApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'fieldr beta',
    debugShowCheckedModeBanner: false,
    theme: fieldrTheme(),
    home: const EntryScreen(),
  );
}
