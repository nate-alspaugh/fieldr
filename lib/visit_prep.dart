import 'client_notes.dart';
import 'clients.dart';
import 'directory.dart';
import 'note_book.dart';
import 'note_models.dart';
import 'people.dart';
import 'remember_writers.dart';
import 'remembered.dart';
import 'tasks.dart';
import 'your_day.dart';

class VisitPrep {
  VisitPrep._({
    required this.task,
    required this.business,
    required this.name,
    required this.about,
    required this.notes,
    required this.last,
    required this.lastWith,
    required this.tasks,
    required this.facts,
    required this.people,
    required this.list,
    required this.topics,
    required this.tips,
    required this.tipsKey,
    required this.allNotes,
  });

  final PulledTask task;
  final Business? business;
  final String name;
  final String about;
  final List<NoteSummary> notes;
  final NoteDetail? last;
  final String? lastWith;
  final List<PulledTask> tasks;
  final List<Fact> facts;
  final List<Person> people;
  final TalkingPointList? list;
  final List<Topic> topics;
  final TipsFor? tips;
  final String tipsKey;
  final Map<String, NoteSummary> allNotes;

  String? get clientName => business?.name;

  int? daysSince(DateTime now) =>
      last == null ? null : daysBetween(last!.note.createdAt, now);

  int get openCount => tasks.where((t) => t.status == TaskStatus.open).length;

  List<String> get lastBullets => last == null
      ? const []
      : (last!.repBullets ?? last!.aiBullets);

  bool get tipsFresh => tips != null && tips!.notesKey == tipsKey;

  Set<String> get factNotes => {for (final f in facts) f.noteId};

  static String? whenLabel(PulledTask t, DateTime now) {
    final gap = daysBetween(dayOf(now), t.day);
    final day = gap == 0
        ? 'Today'
        : gap == 1
            ? 'Tomorrow'
            : shortDay(t.day);
    return '$day · ${t.at == null ? 'Anytime' : clockText(t.at!)}';
  }

  static String? countdown(PulledTask t, DateTime now) {
    if (t.at == null || !sameDay(t.day, now)) return null;
    final minutes =
        t.at!.hour * 60 + t.at!.minute - (now.hour * 60 + now.minute);
    if (minutes < 0) return null;
    return minutes < 60
        ? 'in $minutes min'
        : 'in ${minutes ~/ 60} h ${minutes % 60} min';
  }

  static ({String text, bool late}) taskLine(PulledTask t, DateTime now) {
    final kind = switch (t.kind) {
      TaskKind.message => t.channel == Channel.email ? 'Email' : 'Text',
      TaskKind.other => t.yours ? 'Added by you' : 'From your ${monthDay(t.createdAt)} visit',
      TaskKind.order => t.person == null ? 'Order' : 'Order · draft for ${t.person}',
      _ => t.kind.label,
    };
    if (t.done) return (text: '$kind · done ${monthDay(t.day)}', late: false);
    final gap = daysBetween(dayOf(now), t.day);
    final due = gap < 0
        ? 'overdue since ${monthDay(t.day)}'
        : gap == 0
            ? 'due today'
            : 'due ${shortDay(t.day)}';
    return (text: '$kind · $due', late: gap <= 0);
  }

  static Future<VisitPrep?> load(NoteBook book, int taskId,
      {required DateTime now}) async {
    final task = await book.tasks.task(taskId);
    if (task == null) return null;
    final directory = book.archive.directory;
    final clients = ClientIndex(
      people: await directory.people(),
      businesses: await directory.businesses(),
    );
    final business = clients.businessOf(task);
    final people = business == null
        ? [?clients.person(task.personId)]
        : clients.peopleAt(business);
    final clientNotes = await ClientNotes.load(book, clients);
    final notes = business == null
        ? clientNotes.ofPerson(task.personId)
        : clientNotes.ofBusiness(business.id);
    final past = [
      for (final n in notes)
        if (n.id != task.doneNote) n,
    ];
    final last = past.isEmpty ? null : await book.detail(past.first.id);
    final lastWith = last?.pulled
            .where((p) => p.kind == PulledKind.contact && !p.undone)
            .map((p) =>
                FactKeeper.personNamed(p.title, clients.people)?.name ?? p.title)
            .firstOrNull ??
        (business == null ? null : task.person);
    final lastDay = last == null ? null : dayOf(last.note.createdAt);
    final tasks = [
      for (final t in await book.tasks.forClient(
        businessId: business?.id,
        people: [for (final p in people) ?p.id],
      ))
        if (t.id != task.id &&
            t.kind != TaskKind.visit &&
            (t.status == TaskStatus.open ||
                (lastDay != null && !t.day.isBefore(lastDay))))
          t,
    ]..sort((a, b) => a.done == b.done
        ? a.day.compareTo(b.day)
        : (a.done ? 1 : -1));
    final facts = await book.archive.remembered.aboutAny(
      people: [for (final p in people) ?p.id],
      businesses: [?business?.id],
    );
    final lists = await book.lists();
    final list = lists.where((l) => l.id == task.listId).firstOrNull ??
        lists.where((l) => l.isDefault).firstOrNull;
    String key(String s) => s.trim().toLowerCase();
    final names = {for (final p in people) key(p.name)};
    final topics = [
      for (final topic in list?.topics ?? const <Topic>[])
        if (switch (topic.scope) {
          null => true,
          TopicScope(kind: ScopeKind.client, :final name) =>
            business != null && key(name) == key(business.name),
          TopicScope(kind: ScopeKind.person, :final name) =>
            names.contains(key(name)),
        })
          topic,
    ];
    final name = business?.name ??
        TaskText.title(task, company: clients.clientName(task));
    final since = [
      ?business?.createdAt.year,
      if (notes.isNotEmpty) notes.last.createdAt.year,
    ].fold<int?>(null, (a, b) => a == null || b < a ? b : a);
    return VisitPrep._(
      task: task,
      business: business,
      name: name,
      about: [
        if (business != null && business.kind.isNotEmpty) business.kind,
        if (business != null && business.address.isNotEmpty) business.address,
        if (since != null) 'Client since $since',
      ].join(' · '),
      notes: notes,
      last: last,
      lastWith: lastWith,
      tasks: tasks,
      facts: facts,
      people: people,
      list: list,
      topics: topics,
      tips: business?.id == null
          ? null
          : await book.archive.remembered.tipsFor(business!.id!),
      tipsKey: TipsFor.keyOf([for (final n in past) n.id]),
      allNotes: {for (final n in await book.summaries()) n.id: n},
    );
  }

  Future<TipAsk?> tipAsk(NoteBook book) async {
    final past = [
      for (final n in notes)
        if (n.id != task.doneNote) n,
    ];
    if (business == null || past.isEmpty) return null;
    final notesForTips = <TipNote>[];
    for (final n in past.take(TipAsk.keepNotes)) {
      final d = await book.detail(n.id);
      if (d == null) continue;
      final lines = d.repBullets ?? d.aiBullets;
      notesForTips.add(TipNote(
        at: n.createdAt,
        lines: lines.isEmpty ? [_clip(d.transcript)] : lines,
      ));
    }
    final byId = {for (final p in people) p.id: p.name};
    return TipAsk(
      client: business!.name,
      notes: notesForTips,
      facts: [
        for (final f in facts.take(8))
          '${f.personId == null ? business!.name : byId[f.personId] ?? business!.name}: ${f.text}',
      ],
    );
  }

  static String _clip(String s) => s.length <= 400 ? s : s.substring(0, 400);
}
