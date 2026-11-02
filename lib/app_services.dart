import 'package:flutter/widgets.dart';

import 'brief_desk.dart';
import 'backups.dart';
import 'calendar_sync.dart';
import 'cloud_backup.dart';
import 'coverage_engine.dart';
import 'directory_book.dart';
import 'hand_off.dart';
import 'model_readiness.dart';
import 'note_book.dart';
import 'note_playback.dart';
import 'note_writers.dart';
import 'phone_access.dart';
import 'remember_writers.dart';
import 'task_drafts.dart';
import 'transcriber.dart';
import 'whereabouts.dart';

class AppServices {
  AppServices({
    required this.book,
    required this.readiness,
    required this.speech,
    required this.engine,
    required this.playback,
    required this.askMic,
    this.noteWriter = const NoNoteWriter(),
    required this.topicWriter,
    this.readPulled = noPulledItems,
    DirectoryBook? directory,
    this.facts,
    this.examples,
    this.tipWriter = const NoTipWriter(),
    BriefDesk? briefs,
    this.whereabouts = const NoWhereabouts(),
    this.access = const NoPhoneAccess(),
    CalendarSync? calendar,
    this.files = const PlatformBackupFiles(),
    this.cloud = const PhoneCloudBackup(),
    this.drafts = const NoDraftWriter(),
    this.openUri = openOutside,
    DateTime Function()? now,
  })  : now = now ?? DateTime.now,
        directory = directory ?? DirectoryBook(book: book, now: now),
        briefs = briefs ?? BriefDesk(book: book, whereabouts: whereabouts, now: now),
        calendar = calendar ??
            CalendarSync(book: book, phone: const NoPhoneCalendar(), now: now);

  final NoteBook book;
  final ModelReadiness readiness;
  final Transcriber speech;
  final CoverageEngine engine;
  final NotePlayback playback;
  final Future<MicAccess> Function() askMic;
  final NoteWriter noteWriter;
  final TopicWriter topicWriter;
  final PulledReader readPulled;
  final DirectoryBook directory;
  final FactKeeper? facts;
  final TopicExamples? examples;
  final TipWriter tipWriter;
  final BriefDesk briefs;
  final Whereabouts whereabouts;
  final PhoneAccess access;
  final CalendarSync calendar;
  final DraftWriter drafts;
  final OpenUri openUri;
  final DateTime Function() now;
  final ValueNotifier<DateTime?> showDay = ValueNotifier(null);
  final ValueNotifier<bool> recording = ValueNotifier(false);
  final BackupFiles files;
  final CloudSwitch cloud;

  late final Backups backups = Backups(book, files);
}

enum MicAccess { granted, denied, blocked }

class Services extends InheritedWidget {
  const Services({super.key, required this.services, required super.child});

  final AppServices services;

  static AppServices of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<Services>()!.services;

  @override
  bool updateShouldNotify(Services old) => old.services != services;
}
