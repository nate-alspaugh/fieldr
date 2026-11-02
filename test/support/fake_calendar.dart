import 'package:field_note_capture/calendar_sync.dart';
import 'package:field_note_capture/directory.dart';
import 'package:field_note_capture/visit_calendar.dart';
import 'package:field_note_capture/whereabouts.dart';

class FakePhoneCalendar implements PhoneCalendar {
  FakePhoneCalendar({this.granted = true});

  bool granted;
  bool asked = false;
  int _ids = 100;
  final Map<String, PhoneEvent> events = {};
  final Map<String, EventDraft> drafts = {};
  final List<String> deletes = [];
  final List<String> updates = [];

  final List<PhoneCalendarInfo> list = const [
    PhoneCalendarInfo(id: '1', name: 'Personal', account: 'nate@example.com'),
    PhoneCalendarInfo(id: '2', name: 'Work', account: 'nate@example.com'),
  ];

  @override
  Future<bool> allowed() async => granted;

  @override
  Future<bool> ask() async {
    asked = true;
    return granted;
  }

  @override
  Future<List<PhoneCalendarInfo>> calendars() async => granted ? list : const [];

  @override
  Future<String> create(String calendarId, EventDraft draft) async {
    final id = '${_ids++}';
    events[id] = PhoneEvent(
      id: id,
      calendarId: calendarId,
      time: draft.time,
      title: draft.title,
      notes: draft.notes,
    );
    drafts[id] = draft;
    return id;
  }

  String addForeign(String calendarId, EventTime time, String title) {
    final id = '${_ids++}';
    events[id] =
        PhoneEvent(id: id, calendarId: calendarId, time: time, title: title);
    return id;
  }

  void moveInPhone(String id, EventTime time) {
    final e = events[id]!;
    events[id] = PhoneEvent(
      id: id,
      calendarId: e.calendarId,
      time: time,
      title: e.title,
      notes: e.notes,
    );
  }

  @override
  Future<void> update(String eventId, EventDraft draft) async {
    final e = events[eventId];
    if (e == null) return;
    updates.add(eventId);
    events[eventId] = PhoneEvent(
      id: eventId,
      calendarId: e.calendarId,
      time: draft.time,
      title: draft.title,
      notes: draft.notes,
    );
    drafts[eventId] = draft;
  }

  @override
  Future<void> delete(String eventId) async {
    deletes.add(eventId);
    events.remove(eventId);
  }

  @override
  Future<Map<String, PhoneEvent>> read(List<String> eventIds) async => {
        for (final id in eventIds)
          if (events.containsKey(id)) id: events[id]!,
      };

  @override
  Future<List<PhoneEvent>> startingAt(String calendarId, EventTime time) async =>
      [
        for (final e in events.values)
          if (e.calendarId == calendarId &&
              e.time.allDay == time.allDay &&
              e.time.startMs == time.startMs)
            e,
      ];
}

class FakeWhereabouts implements Whereabouts {
  FakeWhereabouts(this.spot);

  MapSpot? spot;
  int asks = 0;

  @override
  Future<MapSpot?> here({bool ask = false}) async {
    if (ask) asks++;
    return spot;
  }
}
