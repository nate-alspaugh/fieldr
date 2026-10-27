import 'package:flutter_test/flutter_test.dart';

import 'package:field_note_capture/checklist_source.dart';
import 'package:field_note_capture/coverage_checklist.dart';

void main() {
  test('a checklist survives a json round trip with its examples', () async {
    final original = (await const BuiltInChecklistSource().load()).first;
    final restored = CoverageChecklist.fromJson(original.toJson());

    expect(restored.id, original.id);
    expect(restored.length, original.length);
    for (var i = 0; i < original.length; i++) {
      expect(restored.items[i].label, original.items[i].label);
      expect(restored.items[i].criteria, original.items[i].criteria);
    }
  });

  test('a user-authored checklist loads from raw json', () async {
    const raw = '''
    {"id":"mine","name":"My list","items":[
      {"label":"Asked about the trade-in"}
    ]}''';
    final lists = await const JsonChecklistSource(raw).load();

    expect(lists, hasLength(1));
    expect(lists.first.id, 'mine');
    expect(lists.first.items.single.label, 'Asked about the trade-in');
    expect(lists.first.items.single.criteria, 'Asked about the trade-in');
  });

  test('coverage is a yes or no, never a maybe', () {
    expect(Coverage.values, [Coverage.pending, Coverage.covered]);
  });

  test('missed reports only the items that never got covered', () async {
    final checklist = (await const BuiltInChecklistSource().load()).first;
    checklist.items.first.status = Coverage.covered;

    expect(checklist.coveredCount, 1);
    expect(checklist.missed, hasLength(checklist.length - 1));
    expect(checklist.missed.map((i) => i.label),
        isNot(contains(checklist.items.first.label)));
  });

  test('clear resets every item so a new entry starts blank', () async {
    final checklist = (await const BuiltInChecklistSource().load()).first;
    for (final item in checklist.items) {
      item.status = Coverage.covered;
      item.evidence = 'something';
    }

    checklist.clear();

    expect(checklist.coveredCount, 0);
    expect(checklist.missed, hasLength(checklist.length));
    expect(checklist.items.every((i) => i.evidence == null), isTrue);
  });
}
