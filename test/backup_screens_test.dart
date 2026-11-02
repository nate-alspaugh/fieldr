import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:field_note_capture/backup.dart';
import 'package:field_note_capture/screens/entries_screen.dart';
import 'package:field_note_capture/screens/home_shell.dart';
import 'package:field_note_capture/screens/settings_screen.dart';

import 'support/fakes.dart';

void main() {
  late Harness h;

  setUp(() async {
    h = await Harness.open();
  });

  tearDown(() => h.close());

  Future<void> show(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(h.app(screen));
    await settle(tester);
  }

  Future<void> scrollTo(WidgetTester tester, Finder f) async {
    await tester.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first);
    await tester.pump();
  }

  Future<void> waitFor(WidgetTester tester, Finder f) async {
    for (var i = 0; i < 400 && f.evaluate().isEmpty; i++) {
      await settle(tester, rounds: 1);
    }
    await settle(tester);
  }

  bool switchOn(WidgetTester tester) =>
      tester.widget<Switch>(find.byKey(const Key('cloud-switch'))).value;

  Future<void> reveal(WidgetTester tester, Finder f) async {
    await tester.scrollUntilVisible(
      f,
      200,
      scrollable: find
          .descendant(
            of: find.byType(SettingsScreen),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.ensureVisible(f);
    await tester.pump();
  }

  group('Settings', () {
    testWidgets('the avatar on Today opens Settings', (tester) async {
      await h.book.setRepName('Nate');
      await show(tester, const HomeShell(initial: HomeTab.today));
      expect(find.text('N'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Settings'));
      await settle(tester);
      expect(find.byType(SettingsScreen), findsOneWidget);
      await reveal(tester, find.text('Restore from a backup'));
      expect(find.text('Back up to Files'), findsOneWidget);
      expect(find.text('Restore from a backup'), findsOneWidget);
    });

    testWidgets('phone cloud backup is off by default', (tester) async {
      await show(tester, const SettingsScreen());
      await reveal(tester, find.byKey(const Key('cloud-switch')));
      expect(switchOn(tester), isFalse);
      expect(find.textContaining('Off. Recordings and notes stay out of'), findsOneWidget);
      expect(h.cloud.turns, isEmpty);
    });

    testWidgets('the warning shows before cloud backup turns on', (tester) async {
      await show(tester, const SettingsScreen());
      await reveal(tester, find.byKey(const Key('cloud-switch')));
      await tester.tap(find.byKey(const Key('cloud-switch')));
      await settle(tester);

      expect(find.byKey(const Key('cloud-warning')), findsOneWidget);
      expect(find.text('Copy your notes off this phone?'), findsOneWidget);
      expect(h.cloud.turns, isEmpty);
      expect(h.cloud.on, isFalse);

      await tester.tap(find.text('Keep it off'));
      await settle(tester);
      expect(h.cloud.turns, isEmpty);
      expect(switchOn(tester), isFalse);

      await tester.tap(find.byKey(const Key('cloud-switch')));
      await settle(tester);
      await tester.tap(find.text('Turn on cloud backup'));
      await settle(tester);
      expect(h.cloud.turns, [true]);
      expect(switchOn(tester), isTrue);
    });

    testWidgets('turning cloud backup off needs no warning', (tester) async {
      h.cloud.on = true;
      await show(tester, const SettingsScreen());
      await reveal(tester, find.byKey(const Key('cloud-switch')));
      await tester.tap(find.byKey(const Key('cloud-switch')));
      await settle(tester);
      expect(find.byKey(const Key('cloud-warning')), findsNothing);
      expect(h.cloud.turns, [false]);
      expect(switchOn(tester), isFalse);
    });

    testWidgets('Restore shows what was added and what was skipped', (tester) async {
      final other = await tester.runAsync(Harness.open);
      final backup = await tester.runAsync(() async {
        await other!.recordedNote(seed: 5, at: DateTime(2026, 10, 27, 9));
        await h.recordedNote(seed: 9, at: DateTime(2026, 10, 28, 9));
        await other.recordedNote(seed: 9, at: DateTime(2026, 10, 28, 9));
        final scratch = await other.files.scratch();
        return (await BackupMaker.write(
          other.archive,
          out: File('${scratch.path}/b.tar'),
          scratch: scratch,
        ))
            .file;
      });
      final picked = File('${h.home.path}/b.tar');
      await tester.runAsync(() async {
        await backup!.copy(picked.path);
        await other!.close();
      });
      h.files.toPick = picked;
      await show(tester, const SettingsScreen());
      await reveal(tester, find.byKey(const Key('cloud-switch')));

      await tester.tap(find.text('Restore from a backup'));
      await settle(tester);
      expect(find.textContaining('Nothing on this phone is replaced or removed'), findsOneWidget);
      await tester.tap(find.text('Choose backup file'));
      await waitFor(tester, find.byKey(const Key('restore-result')));

      expect(find.byKey(const Key('restore-result')), findsOneWidget);
      expect(find.text('1 note added'), findsOneWidget);
      expect(find.text('1 note was already here, skipped'), findsOneWidget);
      expect(find.textContaining('files restored, each size and hash checked'), findsOneWidget);
      expect(await tester.runAsync(() async => (await h.book.summaries()).length), 2);
    });

    testWidgets('a damaged backup file adds nothing and says so', (tester) async {
      final junk = File('${h.home.path}/junk.tar')..writeAsBytesSync(List.filled(2048, 1));
      h.files.toPick = junk;
      await show(tester, const SettingsScreen());
      await reveal(tester, find.byKey(const Key('cloud-switch')));
      await tester.tap(find.text('Restore from a backup'));
      await settle(tester);
      await tester.tap(find.text('Choose backup file'));
      await waitFor(tester, find.text('That file couldn’t be restored'));
      expect(find.text('That file couldn’t be restored'), findsOneWidget);
      expect(find.textContaining('No notes were added'), findsOneWidget);
      expect(
        find.textContaining('Any files copied before it stopped stay on this phone'),
        findsOneWidget,
      );
      expect(find.textContaining('nothing here was changed'), findsNothing);
    });
  });

  group('15 Entries backup', () {
    testWidgets('the backup card is the one “on this phone” line', (tester) async {
      await tester.runAsync(() => h.recordedNote(seed: 4));
      await show(tester, const Scaffold(body: EntriesScreen()));
      final card = find.byKey(const Key('entries-backup-card'));
      await scrollTo(tester, card);
      expect(find.text('Back up your entries'), findsOneWidget);
      expect(find.text('128 KB on this phone · not backed up yet'), findsOneWidget);
      expect(find.textContaining('on this phone'), findsOneWidget);
    });

    testWidgets('Back up on the card saves a checked file and updates the card',
        (tester) async {
      await tester.runAsync(() => h.recordedNote(seed: 4));
      await show(tester, const Scaffold(body: EntriesScreen()));
      final card = find.byKey(const Key('entries-backup-card'));
      await scrollTo(tester, card);
      await tester.tap(card);
      await waitFor(tester, find.text('Backed up 1 note. Every file checked.'));

      expect(h.files.saved, hasLength(1));
      expect(find.text('Backed up 1 note. Every file checked.'), findsOneWidget);
      expect(find.text('128 KB · last backup to Files: Today'), findsOneWidget);
    });

    testWidgets('the top icon backs up too', (tester) async {
      await show(tester, const Scaffold(body: EntriesScreen()));
      await tester.tap(find.byKey(const Key('entries-backup-icon')));
      await waitFor(tester, find.textContaining('Backed up 0 notes'));
      expect(h.files.saved, hasLength(1));
    });

    testWidgets('a copy that does not match is shown as a failed backup',
        (tester) async {
      h.files.damageSavedCopy = true;
      await show(tester, const Scaffold(body: EntriesScreen()));
      await tester.tap(find.byKey(const Key('entries-backup-icon')));
      await waitFor(tester, find.text('Backup didn’t finish'));
      expect(find.text('Backup didn’t finish'), findsOneWidget);
      expect(await tester.runAsync(h.book.lastBackup), isNull);
    });

    testWidgets('a cancelled save says it was not saved', (tester) async {
      h.files.cancel = true;
      await show(tester, const Scaffold(body: EntriesScreen()));
      await tester.tap(find.byKey(const Key('entries-backup-icon')));
      await waitFor(tester, find.text('Backup not saved.'));
      expect(find.text('Backup not saved.'), findsOneWidget);
    });
  });
}
