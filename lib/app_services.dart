import 'package:flutter/widgets.dart';

import 'backups.dart';
import 'cloud_backup.dart';
import 'calendar_sync.dart';
import 'coverage_engine.dart';
import 'model_readiness.dart';
import 'note_book.dart';
import 'note_playback.dart';
import 'note_writers.dart';
import 'phone_access.dart';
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
    this.files = const PlatformBackupFiles(),
    this.cloud = const PhoneCloudBackup(),
    this.whereabouts = const NoWhereabouts(),
    this.access = const NoPhoneAccess(),
    CalendarSync? calendar,
    DateTime Function()? now,
  })  : now = now ?? DateTime.now,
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
  final BackupFiles files;
  final CloudSwitch cloud;
  final Whereabouts whereabouts;
  final PhoneAccess access;
  final CalendarSync calendar;
  final DateTime Function() now;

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
