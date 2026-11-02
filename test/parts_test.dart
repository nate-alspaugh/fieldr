import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:field_note_capture/app_theme.dart';
import 'package:field_note_capture/widgets/parts.dart';

void main() {
  Future<void> show(WidgetTester tester, Widget child) => tester.pumpWidget(
        MaterialApp(theme: fieldrTheme(), home: Scaffold(body: child)),
      );

  double opacityAbove(WidgetTester tester, Finder f) {
    var opacity = 1.0;
    for (final o in tester.widgetList<AnimatedOpacity>(
      find.ancestor(of: f, matching: find.byType(AnimatedOpacity)),
    )) {
      opacity *= o.opacity;
    }
    return opacity;
  }

  testWidgets('a covered topic with nothing to tap is drawn at full strength',
      (tester) async {
    await show(
      tester,
      const TopicRow(name: 'Contact', mark: TopicMark.covered, line: '“met with rick”'),
    );
    expect(opacityAbove(tester, find.text('Contact')), 1.0);
  });

  testWidgets('a disabled button is still drawn dimmed', (tester) async {
    await show(tester, const BlackButton(label: 'Continue', onTap: null));
    expect(opacityAbove(tester, find.text('Continue')), lessThan(1.0));
  });

  testWidgets('time and length read the way the design writes them', (tester) async {
    expect(clockMs(149000), '2:29');
    expect(timerText(const Duration(seconds: 151)), '02:31');
    expect(lengthText(252000), '4m 12s');
    expect(timeOfDay(DateTime(2026, 10, 29, 10, 34)), '10:34 AM');
    expect(snippet('send the q4 pricing by friday and more'), '…q4 pricing by friday and more');
  });
}
