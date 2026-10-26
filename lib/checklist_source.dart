import 'dart:convert';

import 'coverage_checklist.dart';

abstract class ChecklistSource {
  Future<List<CoverageChecklist>> load();
}

class BuiltInChecklistSource implements ChecklistSource {
  const BuiltInChecklistSource();

  @override
  Future<List<CoverageChecklist>> load() async =>
      [for (final json in _builtIn) CoverageChecklist.fromJson(json)];
}

class JsonChecklistSource implements ChecklistSource {
  const JsonChecklistSource(this.rawJson);

  final String rawJson;

  @override
  Future<List<CoverageChecklist>> load() async {
    final decoded = jsonDecode(rawJson);
    final list = decoded is List ? decoded : [decoded];
    return [
      for (final item in list)
        CoverageChecklist.fromJson(item as Map<String, dynamic>),
    ];
  }
}

const List<Map<String, dynamic>> _builtIn = [
  {
    'id': 'first-call-v4',
    'name': 'First call',
    'items': [
      {
        'label': 'Contact',
        'criteria': 'The person the rep actually talked to at this stop — the '
            'main subject of the conversation. A name, a role, or "the guy at '
            'the counter" all count, as long as it is who they spoke with.',
      },
      {
        'label': 'Financing',
        'criteria': 'Paying for it came up: financing, a payment plan, '
            'credit terms, a lease. A bad year or a tight budget is not this.',
      },
      {
        'label': 'Next visit',
        'criteria': 'A day, date or time was named: tuesday, the 14th, next '
            'week, 9am. Setting something up with no day named does not '
            'count, and nor does coming back some time.',
      },
    ],
  },
];
