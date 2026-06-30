import 'package:flutter_test/flutter_test.dart';

import 'package:field_note_capture/main.dart';

void main() {
  testWidgets('eager listener renders the load action', (tester) async {
    await tester.pumpWidget(const FieldNoteApp());
    expect(find.text('Load'), findsOneWidget);
  });
}
