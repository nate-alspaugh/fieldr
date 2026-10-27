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
    'id': 'topic-coverage-v1',
    'name': 'Topic coverage',
    'items': [
      {
        'label': 'Contact',
        'criteria': 'Who they actually talked to. A name, a job title, '
            'even "the guy at the counter".',
        'examples': 'talked to the new ops manager\n'
            'caught the owner on his way out\n'
            'sat down with their parts guy',
      },
      {
        'label': 'Financing',
        'criteria': 'How they would pay for it came up: financing, a '
            'payment plan, credit terms, a lease.',
        'examples': 'they asked about financing\n'
            'we set them up on a payment plan\n'
            'he wanted the lease terms\n'
            'talked through credit with him',
      },
      {
        'label': 'Next visit',
        'criteria': 'A day, date or time was named: tuesday, the 14th, '
            'next week, 9am.',
        'examples': 'will swing over there next thursday\n'
            'booked him for the 14th at nine\n'
            'back here tuesday morning',
      },
    ],
  },
];
