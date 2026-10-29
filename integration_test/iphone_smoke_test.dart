import 'package:field_note_capture/entry_archive.dart';
import 'package:field_note_capture/main.dart' as app;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

Future<void> _waitFor(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(minutes: 2),
}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 500));
    if (finder.evaluate().isNotEmpty) return;
  }
  throw TestFailure('Timed out waiting for $finder');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('sets up and replays the imported saved note', (tester) async {
    app.main();
    await _waitFor(tester, find.text('Set up'));
    await tester.tap(find.text('Set up'));
    await _waitFor(
      tester,
      find.textContaining(RegExp(r'^Ready\.|failed|denied')),
      timeout: const Duration(minutes: 5),
    );
    expect(find.textContaining('Ready.'), findsOneWidget);

    await tester.tap(find.text('Replay'));
    await _waitFor(tester, find.text(EntryArchive.importedTitle));
    await tester.tap(find.text(EntryArchive.importedTitle).first);
    await _waitFor(tester, find.textContaining('Replaying'));
    await _waitFor(
      tester,
      find.textContaining(RegExp(r'^(Everything covered|Still missing)')),
      timeout: const Duration(minutes: 10),
    );
  });
}
