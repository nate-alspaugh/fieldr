import 'package:flutter/foundation.dart';

import 'people.dart';
import 'task_calendar.dart';

enum TaskKind {
  visit('Visit'),
  call('Call'),
  message('Message'),
  order('Order'),
  other('Other');

  const TaskKind(this.label);

  final String label;

  static TaskKind fromWord(String word) {
    final w = word.trim().toLowerCase();
    for (final kind in values) {
      if (w == kind.name) return kind;
    }
    if (w == 'text' || w == 'email' || w == 'e-mail') return TaskKind.message;
    return TaskKind.other;
  }
}

enum Channel {
  call,
  text,
  email;

  static Channel? fromWord(String word) {
    final w = word.trim().toLowerCase().replaceAll('-', '');
    for (final channel in values) {
      if (w == channel.name) return channel;
    }
    if (w == 'phone') return Channel.call;
    return null;
  }
}

enum TimeBucket {
  saidTime('said time'),
  beforeLunch('before lunch'),
  afternoon('afternoon'),
  endOfDay('end of day'),
  none('none');

  const TimeBucket(this.label);

  final String label;

  static const Map<TimeBucket, ClockTime> fixed = {
    TimeBucket.beforeLunch: ClockTime(10, 0),
    TimeBucket.afternoon: ClockTime(14, 0),
    TimeBucket.endOfDay: ClockTime(16, 0),
  };
}

@immutable
class ClockTime {
  const ClockTime(this.hour, this.minute);

  final int hour;
  final int minute;

  static final RegExp _clock =
      RegExp(r'^(\d{1,2})(?::(\d{2}))?\s*(a\.?\s?m\.?|p\.?\s?m\.?)?$');

  static const List<String> _numbers = [
    'zero', 'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight',
    'nine', 'ten', 'eleven', 'twelve',
  ];

  static ClockTime? parse(String text) {
    var t = text.trim().toLowerCase();
    final word = RegExp(r'^([a-z]+)\b').firstMatch(t);
    if (word != null && _numbers.contains(word.group(1))) {
      t = '${_numbers.indexOf(word.group(1)!)}${t.substring(word.end)}';
    }
    final m = _clock.firstMatch(t);
    if (m == null) return null;
    var hour = int.parse(m.group(1)!);
    final minute = int.parse(m.group(2) ?? '0');
    final half = m.group(3);
    if (half != null && half.startsWith('p') && hour < 12) hour += 12;
    if (half != null && half.startsWith('a') && hour == 12) hour = 0;
    if (hour > 23 || minute > 59) return null;
    return ClockTime(hour, minute);
  }

  @override
  bool operator ==(Object other) =>
      other is ClockTime && other.hour == hour && other.minute == minute;

  @override
  int get hashCode => Object.hash(hour, minute);

  @override
  String toString() =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
}

enum TaskStatus { open, done, dismissed }

enum DoneHow { tick, visitRecorded, sent, called }

@immutable
class TaskDraft {
  const TaskDraft({
    required this.channel,
    this.subject = '',
    required this.body,
    this.edited = false,
  });

  final Channel channel;
  final String subject;
  final String body;
  final bool edited;

  bool get isEmpty => subject.trim().isEmpty && body.trim().isEmpty;

  TaskDraft copyWith({
    Channel? channel,
    String? subject,
    String? body,
    bool? edited,
  }) =>
      TaskDraft(
        channel: channel ?? this.channel,
        subject: subject ?? this.subject,
        body: body ?? this.body,
        edited: edited ?? this.edited,
      );

  Map<String, Object> toJson() => {
        'channel': channel.name,
        'subject': subject,
        'body': body,
        'edited': edited,
      };

  factory TaskDraft.fromJson(Map<String, dynamic> json) => TaskDraft(
        channel: Channel.values.byName(json['channel'] as String),
        subject: json['subject'] as String? ?? '',
        body: json['body'] as String? ?? '',
        edited: json['edited'] as bool? ?? false,
      );

  @override
  bool operator ==(Object other) =>
      other is TaskDraft &&
      other.channel == channel &&
      other.subject == subject &&
      other.body == body &&
      other.edited == edited;

  @override
  int get hashCode => Object.hash(channel, subject, body, edited);
}

enum OrderField {
  item('Item'),
  qty('Qty'),
  shipTo('Ship to'),
  neededBy('Needed by');

  const OrderField(this.label);

  final String label;
}

@immutable
class OrderForm {
  const OrderForm({
    this.item = '',
    this.qty = '',
    this.shipTo = '',
    this.neededBy,
    this.teammateId,
  });

  static const OrderForm blank = OrderForm();

  final String item;
  final String qty;
  final String shipTo;
  final DateTime? neededBy;
  final int? teammateId;

  String text(OrderField field) => switch (field) {
        OrderField.item => item,
        OrderField.qty => qty,
        OrderField.shipTo => shipTo,
        OrderField.neededBy =>
          neededBy == null ? '' : TaskCalendar.label(neededBy!),
      };

  bool said(OrderField field) => text(field).trim().isNotEmpty;

  OrderForm copyWith({
    String? item,
    String? qty,
    String? shipTo,
    DateTime? Function()? neededBy,
    int? Function()? teammateId,
  }) =>
      OrderForm(
        item: item ?? this.item,
        qty: qty ?? this.qty,
        shipTo: shipTo ?? this.shipTo,
        neededBy: neededBy == null ? this.neededBy : neededBy(),
        teammateId: teammateId == null ? this.teammateId : teammateId(),
      );

  Map<String, Object?> toJson() => {
        'item': item,
        'qty': qty,
        'ship_to': shipTo,
        'needed_by': neededBy == null ? null : TaskCalendar.iso(neededBy!),
        'teammate_id': teammateId,
      };

  factory OrderForm.fromJson(Map<String, dynamic> json) {
    final neededBy = json['needed_by'] as String?;
    return OrderForm(
      item: json['item'] as String? ?? '',
      qty: json['qty'] as String? ?? '',
      shipTo: json['ship_to'] as String? ?? '',
      neededBy: neededBy == null ? null : TaskCalendar.parseIso(neededBy),
      teammateId: json['teammate_id'] as int?,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is OrderForm &&
      other.item == item &&
      other.qty == qty &&
      other.shipTo == shipTo &&
      other.neededBy == neededBy &&
      other.teammateId == teammateId;

  @override
  int get hashCode => Object.hash(item, qty, shipTo, neededBy, teammateId);
}

@immutable
class TaskSource {
  const TaskSource({this.noteId, required this.quote, this.saidAtMs});

  final String? noteId;
  final String quote;
  final int? saidAtMs;
}

class PulledTask {
  PulledTask({
    required this.ref,
    this.id,
    required this.kind,
    required this.checkOnIt,
    this.person,
    this.personId,
    this.businessId,
    required this.day,
    required this.bucket,
    this.at,
    this.channel,
    this.channelWhy = '',
    required this.what,
    required this.why,
    this.checkThis = false,
    this.status = TaskStatus.open,
    this.doneHow,
    this.doneNote,
    this.notes = '',
    this.listId,
    this.draft,
    this.order,
    this.handedOffAt,
    required this.createdAt,
    required List<TaskSource> sources,
  }) : sources = List.of(sources);

  final String ref;
  int? id;
  final TaskKind kind;
  final bool checkOnIt;
  final String? person;
  int? personId;
  int? businessId;
  final DateTime day;
  final TimeBucket bucket;
  final ClockTime? at;
  final Channel? channel;
  final String channelWhy;
  final String what;
  final String why;
  final bool checkThis;
  final TaskStatus status;
  final DoneHow? doneHow;
  final String? doneNote;
  final String notes;
  final String? listId;
  final TaskDraft? draft;
  final OrderForm? order;
  final DateTime? handedOffAt;
  final DateTime createdAt;
  final List<TaskSource> sources;

  bool get anytime => at == null;

  bool get done => status == TaskStatus.done;

  bool get yours => sources.isEmpty;

  String get promptLine => '$ref ${checkOnIt ? 'Check on: ' : ''}'
      '${kind.label}${person == null ? '' : ' $person'}: $what, '
      '${TaskCalendar.label(day)}';
}

@immutable
class TaskLine {
  const TaskLine({
    required this.checkOnIt,
    required this.kind,
    required this.person,
    required this.day,
    required this.time,
    required this.channel,
    required this.what,
    required this.why,
    required this.quote,
  });

  final bool checkOnIt;
  final String kind;
  final String person;
  final String day;
  final String time;
  final String channel;
  final String what;
  final String why;
  final String quote;
}

@immutable
class SameLine {
  const SameLine({required this.ref, required this.quote});

  final String ref;
  final String quote;
}

@immutable
class TaskReply {
  const TaskReply({
    this.lines = const [],
    this.same = const [],
    this.rejected = const [],
  });

  static const TaskReply none = TaskReply();

  final List<TaskLine> lines;
  final List<SameLine> same;
  final List<String> rejected;
}

class TaskLines {
  TaskLines._();

  static final RegExp _head = RegExp(
      r'^[\s\-*•]*(?:tasks?\s*:\s*)?(TASK|CHECK|SAME)\b',
      caseSensitive: false);

  static final RegExp _labelled = RegExp(
      r'^\s*(words|kind|person|day|time|channel|what|why|task)\s*:(.*)$',
      caseSensitive: false,
      dotAll: true);

  static final RegExp _hasWords =
      RegExp(r'\|\s*words\s*:', caseSensitive: false);

  static bool _taskShaped(String line) => '|'.allMatches(line).length >= 6;

  static bool isTaskLine(String line) =>
      _head.hasMatch(line) || _hasWords.hasMatch(line) || _taskShaped(line);

  static String _field(String s) {
    var f = s.trim();
    while (f.isNotEmpty && '"\'`*'.contains(f[0])) {
      f = f.substring(1).trim();
    }
    while (f.isNotEmpty && '"\'`*.,'.contains(f[f.length - 1])) {
      f = f.substring(0, f.length - 1).trim();
    }
    return f == '-' || f.toLowerCase() == 'none' ? '' : f;
  }

  static const List<String> _positional = [
    'words', 'kind', 'person', 'day', 'time', 'channel', 'what', 'why',
  ];

  static const Set<String> _validKinds = {
    'visit', 'call', 'message', 'order', 'other', 'check',
  };

  static Map<String, String> _parts(String rest) {
    final out = <String, String>{};
    final parts = rest.split('|');
    var start = 0;
    while (start < parts.length && parts[start].trim().isEmpty) {
      start++;
    }
    final columns = parts.sublist(start);
    final firstLabel =
        columns.isNotEmpty ? _labelled.firstMatch(columns[0]) : null;
    final hasWordsAnchor =
        firstLabel != null && firstLabel.group(1)!.toLowerCase() == 'words';
    final positionalKindOk = columns.length >= 7 &&
        _validKinds.contains(_field(columns[1]).toLowerCase());
    final allowPositional = hasWordsAnchor && positionalKindOk;

    for (var i = 0; i < columns.length; i++) {
      final part = columns[i];
      final m = _labelled.firstMatch(part);
      if (m != null) {
        out.putIfAbsent(m.group(1)!.toLowerCase(), () => _field(m.group(2)!));
      } else if (allowPositional && i < _positional.length) {
        final key = _positional[i];
        var val = _field(part);
        if (key == 'why' &&
            RegExp(r'^(calendar|people|tasks)\s*:', caseSensitive: false)
                .hasMatch(val)) {
          val = '';
        }
        out.putIfAbsent(key, () => val);
      }
    }
    return out;
  }

  static ({List<TaskLine> lines, List<SameLine> same, List<String> bad}) parse(
      String raw) {
    final lines = <TaskLine>[];
    final same = <SameLine>[];
    final bad = <String>[];
    for (final row in raw.split('\n')) {
      final m = _head.firstMatch(row);
      if (m == null && !_hasWords.hasMatch(row) && !_taskShaped(row)) continue;
      final head = m?.group(1)!.toUpperCase() ?? 'TASK';
      final f = _parts(m == null ? row : row.substring(m.end));
      final words = f['words'] ?? '';
      if (head == 'SAME') {
        final ref = RegExp(r'T\d+', caseSensitive: false)
            .firstMatch(f['task'] ?? '')
            ?.group(0)
            ?.toUpperCase();
        if (ref == null || words.isEmpty) {
          bad.add(row.trim());
        } else {
          same.add(SameLine(ref: ref, quote: words));
        }
        continue;
      }
      if (words.isEmpty || (f['kind'] ?? '').isEmpty || (f['what'] ?? '').isEmpty) {
        bad.add(row.trim());
        continue;
      }
      lines.add(TaskLine(
        checkOnIt: head == 'CHECK' || f['kind']!.toLowerCase() == 'check',
        kind: f['kind']!,
        person: f['person'] ?? '',
        day: f['day'] ?? '',
        time: f['time'] ?? '',
        channel: f['channel'] ?? '',
        what: f['what']!,
        why: f['why'] ?? '',
        quote: words,
      ));
    }
    return (lines: lines, same: same, bad: bad);
  }
}

@immutable
class TaskAsk {
  const TaskAsk({
    required this.calendar,
    required this.people,
    required this.open,
    required this.newPart,
  });

  final TaskCalendar calendar;
  final List<Person> people;
  final List<PulledTask> open;
  final String newPart;

  String get peopleBlock => people.isEmpty
      ? 'none'
      : [
          for (var i = 0; i < people.length; i++)
            'P${i + 1} ${people[i].promptLine}',
        ].join('\n');

  String get openBlock =>
      open.isEmpty ? 'none' : [for (final t in open) t.promptLine].join('\n');
}

class TaskDesk {
  TaskDesk._();

  static PulledTask resolve({
    required TaskLine line,
    required TaskAsk ask,
    required String ref,
    required String quote,
    required int? saidAtMs,
    required DateTime now,
  }) {
    final kind = TaskKind.fromWord(line.kind);
    final pick = ask.calendar.pick(line.day);
    final person = _person(line.person, ask.people);
    final time = _time(line.time);
    final channel = _channel(kind, line, person);
    return PulledTask(
      ref: ref,
      kind: kind,
      checkOnIt: line.checkOnIt,
      person: person?.name ?? (line.person.isEmpty ? null : line.person),
      personId: person?.id,
      businessId: person?.businessId,
      day: pick.date ?? ask.calendar.today,
      bucket: time.bucket,
      at: time.at,
      channel: channel.channel,
      channelWhy: channel.why,
      what: line.what,
      why: line.why,
      checkThis: pick.mismatch,
      createdAt: now,
      sources: [TaskSource(quote: quote, saidAtMs: saidAtMs)],
    );
  }

  static Person? _person(String said, List<Person> people) {
    final ref = RegExp(r'^P(\d+)\b', caseSensitive: false).firstMatch(said);
    if (ref != null) {
      final i = int.parse(ref.group(1)!) - 1;
      return i >= 0 && i < people.length ? people[i] : null;
    }
    final want = said.toLowerCase();
    for (final p in people) {
      if (p.name.toLowerCase() == want) return p;
    }
    final saidWords = want.split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    final named = [
      for (final p in people)
        if (saidWords.isNotEmpty &&
            saidWords.every(p.name.toLowerCase().split(' ').contains))
          p,
    ];
    return named.length == 1 ? named.single : null;
  }

  static ({TimeBucket bucket, ClockTime? at}) _time(String said) {
    final w = said.trim().toLowerCase();
    for (final bucket in TimeBucket.fixed.keys) {
      if (w == bucket.label) return (bucket: bucket, at: TimeBucket.fixed[bucket]);
    }
    final clock = ClockTime.parse(w);
    if (clock != null) return (bucket: TimeBucket.saidTime, at: clock);
    return (bucket: TimeBucket.none, at: null);
  }

  static ({Channel? channel, String why}) _channel(
    TaskKind kind,
    TaskLine line,
    Person? person,
  ) {
    if (kind != TaskKind.call && kind != TaskKind.message) {
      return (channel: null, why: '');
    }
    final said = RegExp(r'^\s*([a-z-]+)[\s,.:;]*(.*)$', caseSensitive: false, dotAll: true)
        .firstMatch(line.channel);
    final picked = said == null ? null : Channel.fromWord(said.group(1)!);
    var channel = picked ??
        (kind == TaskKind.call
            ? Channel.call
            : Channel.fromWord(line.kind) ?? Channel.text);
    var why = picked == null ? line.channel : said!.group(2)!;
    why = why.replaceFirst(RegExp(r'^(because|since|-|:)\s*'), '').trim();
    if (channel == Channel.text &&
        person != null &&
        person.phone.isEmpty &&
        person.email.isNotEmpty) {
      channel = Channel.email;
      why = why.isEmpty ? 'no phone number on file' : '$why; no phone number on file';
    }
    return (channel: channel, why: why);
  }
}

class PulledSoFar extends ChangeNotifier {
  final List<PulledTask> _tasks = [];

  List<PulledTask> get tasks => List.unmodifiable(_tasks);

  int get count => _tasks.length;

  void clear() {
    _tasks.clear();
    notifyListeners();
  }

  void add(PulledTask task) {
    _tasks.add(task);
    notifyListeners();
  }

  void replace(int index, PulledTask updated) {
    _tasks[index] = updated;
    notifyListeners();
  }

  void merged(PulledTask task, TaskSource source) {
    task.sources.add(source);
    if (!_tasks.contains(task)) _tasks.add(task);
    notifyListeners();
  }
}
