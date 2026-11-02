import 'coverage_checklist.dart';
import 'entry_archive.dart';

enum ScopeKind { person, client }

class TopicScope {
  const TopicScope(this.kind, this.name);

  final ScopeKind kind;
  final String name;

  String get label => switch (kind) {
        ScopeKind.person => 'Only with $name',
        ScopeKind.client => 'Only $name',
      };

  @override
  bool operator ==(Object other) =>
      other is TopicScope && other.kind == kind && other.name == name;

  @override
  int get hashCode => Object.hash(kind, name);
}

class Topic {
  const Topic({
    required this.id,
    required this.name,
    required this.meaning,
    this.examples = '',
    this.scope,
  });

  final String id;
  final String name;
  final String meaning;
  final String examples;
  final TopicScope? scope;

  Topic copyWith({
    String? name,
    String? meaning,
    TopicScope? scope,
    bool clearScope = false,
  }) =>
      Topic(
        id: id,
        name: name ?? this.name,
        meaning: meaning ?? this.meaning,
        examples: examples,
        scope: clearScope ? null : (scope ?? this.scope),
      );

  ChecklistItem toChecklistItem() =>
      ChecklistItem(label: name, criteria: meaning, examples: examples);
}

class TalkingPointList {
  const TalkingPointList({
    required this.id,
    required this.name,
    required this.isDefault,
    required this.topics,
  });

  final String id;
  final String name;
  final bool isDefault;
  final List<Topic> topics;

  static const int softTopicLimit = 8;

  bool get overSoftLimit => topics.length > softTopicLimit;

  TalkingPointList copyWith({
    String? name,
    bool? isDefault,
    List<Topic>? topics,
  }) =>
      TalkingPointList(
        id: id,
        name: name ?? this.name,
        isDefault: isDefault ?? this.isDefault,
        topics: topics ?? this.topics,
      );
}

enum NoteKind { visit, quick }

enum SummaryState { writing, written, none }

enum PulledKind { company, contact, visit, call, message, order, other }

extension PulledKindInfo on PulledKind {
  bool get isTask => switch (this) {
        PulledKind.company || PulledKind.contact => false,
        _ => true,
      };

  String get label => switch (this) {
        PulledKind.company => 'Company',
        PulledKind.contact => 'Contact',
        PulledKind.visit => 'Visit',
        PulledKind.call => 'Call',
        PulledKind.message => 'Message',
        PulledKind.order => 'Order',
        PulledKind.other => 'Other',
      };
}

class PulledItem {
  const PulledItem({
    required this.id,
    required this.kind,
    required this.title,
    required this.detail,
    this.quote,
    this.atMs,
    this.checkThis = false,
    this.choices = const [],
    this.fields = const {},
    this.undone = false,
  });

  final String id;
  final PulledKind kind;
  final String title;
  final String detail;
  final String? quote;
  final int? atMs;
  final bool checkThis;
  final List<String> choices;
  final Map<String, String> fields;
  final bool undone;

  PulledItem copyWith({
    String? title,
    String? detail,
    String? quote,
    bool? checkThis,
    List<String>? choices,
    Map<String, String>? fields,
    bool? undone,
  }) =>
      PulledItem(
        id: id,
        kind: kind,
        title: title ?? this.title,
        detail: detail ?? this.detail,
        quote: quote ?? this.quote,
        atMs: atMs,
        checkThis: checkThis ?? this.checkThis,
        choices: choices ?? this.choices,
        fields: fields ?? this.fields,
        undone: undone ?? this.undone,
      );
}

class TopicResult {
  const TopicResult({
    required this.topicId,
    required this.name,
    required this.covered,
    this.quote,
    this.atMs,
    this.repCovered,
  });

  final String? topicId;
  final String name;
  final bool covered;
  final String? quote;
  final int? atMs;
  final bool? repCovered;

  bool get isCovered => repCovered ?? covered;

  TopicResult withRep(bool? covered) => TopicResult(
        topicId: topicId,
        name: name,
        covered: this.covered,
        quote: quote,
        atMs: atMs,
        repCovered: covered,
      );
}

class TranscriptLine {
  const TranscriptLine({
    required this.index,
    required this.startMs,
    required this.text,
    required this.heard,
    this.source = EntryArchive.audioFile,
  });

  final int index;
  final int startMs;
  final String text;
  final String heard;
  final String source;

  bool get edited => text != heard;
}

class NoteSummary {
  const NoteSummary({
    required this.id,
    required this.title,
    required this.createdAt,
    required this.durationMs,
    required this.kind,
    required this.listName,
    required this.covered,
    required this.total,
    required this.taskCount,
  });

  final String id;
  final String title;
  final DateTime createdAt;
  final int durationMs;
  final NoteKind kind;
  final String? listName;
  final int covered;
  final int total;
  final int taskCount;

  bool get hasList => total > 0;
  bool get complete => hasList && covered == total;
}

class NoteDetail {
  const NoteDetail({
    required this.note,
    required this.kind,
    required this.durationMs,
    required this.listId,
    required this.listName,
    required this.aiTitle,
    required this.repTitle,
    required this.aiBullets,
    required this.repBullets,
    required this.summaryState,
    required this.topics,
    required this.pulled,
    required this.transcript,
  });

  final Note note;
  final NoteKind kind;
  final int durationMs;
  final String? listId;
  final String? listName;
  final String? aiTitle;
  final String? repTitle;
  final List<String> aiBullets;
  final List<String>? repBullets;
  final SummaryState summaryState;
  final List<TopicResult> topics;
  final List<PulledItem> pulled;
  final String transcript;

  String get title => repTitle ?? aiTitle ?? fallbackTitle;

  bool get titlePending =>
      repTitle == null && aiTitle == null && summaryState == SummaryState.writing;

  String get fallbackTitle => listName == null ? 'Quick note' : '$listName note';

  List<String> get bullets => repBullets ?? aiBullets;

  List<PulledItem> get livePulled => [
        for (final item in pulled)
          if (!item.undone) item,
      ];

  int get taskCount => livePulled.where((i) => i.kind.isTask).length;

  int get coveredCount => topics.where((t) => t.isCovered).length;

  List<TopicResult> get missed => [
        for (final t in topics)
          if (!t.isCovered) t,
      ];

  List<PulledItem> get flagged => [
        for (final item in livePulled)
          if (item.checkThis && item.choices.isNotEmpty) item,
      ];
}
