import 'package:flutter/foundation.dart';

import 'client_notes.dart';
import 'clients.dart';
import 'directory.dart';
import 'note_book.dart';
import 'remembered.dart';
import 'tasks.dart';
import 'your_day.dart';

@immutable
class CallReminder {
  const CallReminder({required this.title, required this.detail, this.noteId});

  final String title;
  final String detail;
  final String? noteId;
}

class CallReminders {
  CallReminders._();

  static const int atRiskDays = 30;
  static const int most = 4;

  static List<CallReminder> build({
    required PulledTask call,
    required DateTime now,
    List<Fact> facts = const [],
    List<PulledTask> theirTasks = const [],
    Business? business,
    DateTime? lastVisit,
  }) {
    final ownNotes = {for (final s in call.sources) ?s.noteId};
    final out = <CallReminder>[
      for (final f in facts)
        if (!ownNotes.contains(f.noteId))
          CallReminder(
            title: f.text,
            detail: 'From your ${monthDay(f.createdAt)} note',
            noteId: f.noteId,
          ),
    ].take(2).toList();
    final open = [
      for (final t in theirTasks)
        if (t.id != call.id && t.status == TaskStatus.open) t,
    ]..sort((a, b) => a.day.compareTo(b.day));
    if (open.isNotEmpty) {
      out.add(CallReminder(
        title: 'Open tasks',
        detail: '${[
          for (final t in open.take(2))
            '${TaskText.title(t)} is due ${_due(t.day, now)}',
          if (open.length > 2) '${open.length - 2} more',
        ].join('; ')}.',
      ));
    }
    if (business != null && lastVisit != null) {
      final days = daysBetween(lastVisit, now);
      if (days >= atRiskDays) {
        out.add(CallReminder(
          title: '${business.name} is at risk',
          detail: '$days days since a visit.',
        ));
      }
    }
    return out.take(most).toList();
  }

  static String _due(DateTime day, DateTime now) {
    final gap = daysBetween(dayOf(now), day);
    if (gap < 0) return 'since ${monthDay(day)}';
    if (gap == 0) return 'today';
    if (gap == 1) return 'tomorrow';
    if (gap < 7) return weekdayNames[day.weekday - 1];
    return monthDay(day);
  }

  static Future<List<CallReminder>> load(NoteBook book, PulledTask call,
      {required DateTime now}) async {
    if (call.personId == null) return const [];
    final directory = book.archive.directory;
    final clients = ClientIndex(
      people: await directory.people(),
      businesses: await directory.businesses(),
    );
    final person = clients.person(call.personId);
    final business = clients.businessOfPerson(person);
    final notes = await ClientNotes.load(book, clients);
    return build(
      call: call,
      now: now,
      facts: await book.archive.remembered.aboutAny(
        people: [call.personId!],
        businesses: [?business?.id],
      ),
      theirTasks: await book.tasks.forClient(people: [call.personId!]),
      business: business,
      lastVisit: business?.id == null
          ? null
          : notes.lastBefore(business!.id!, now)?.createdAt,
    );
  }
}
