import 'dart:async';

import 'diag_log.dart';
import 'directory.dart';
import 'directory_rules.dart';
import 'directory_store.dart';
import 'note_book.dart';
import 'people.dart';
import 'phone_contacts.dart';
import 'places.dart';
import 'task_calendar.dart';
import 'tasks.dart';

class DirectoryView {
  const DirectoryView({
    required this.people,
    required this.businesses,
    required this.counts,
    required this.todayPeople,
    required this.todayBusinesses,
    required this.here,
  });

  final List<Person> people;
  final List<Business> businesses;
  final VisitCounts counts;
  final Set<int> todayPeople;
  final Set<int> todayBusinesses;
  final MapSpot? here;

  bool get isEmpty => people.isEmpty && businesses.isEmpty;

  List<Person> get team => [
        for (final p in people)
          if (p.teammate) p,
      ];

  List<Person> peopleAt(int businessId) => [
        for (final p in people)
          if (p.businessId == businessId) p,
      ];

  Business? businessOf(Person p) => p.businessId == null
      ? null
      : businesses.where((b) => b.id == p.businessId).firstOrNull;

  String? milesTo(Business b) => Distance.label(here, b.spot);

  List<PinCandidate> get pins => Pinned.pick([
        for (final b in businesses)
          PinCandidate(
            label: b.name,
            visits: counts.ofBusiness(b.id!),
            today: todayBusinesses.contains(b.id),
            businessId: b.id,
          ),
        for (final p in people)
          PinCandidate(
            label: p.name,
            visits: counts.ofPerson(p.id!),
            today: todayPeople.contains(p.id),
            personId: p.id,
          ),
      ]);
}

class SyncChoices {
  SyncChoices({
    required this.picked,
    required this.team,
    required this.businesses,
    required this.origin,
  });

  final List<IncomingContact> picked;
  final List<IncomingContact> team;
  final List<BusinessGuess> businesses;
  final PersonOrigin origin;
}

class SyncDone {
  const SyncDone({
    required this.businesses,
    required this.contacts,
    required this.teammates,
    required this.grouped,
  });

  final int businesses;
  final int contacts;
  final int teammates;
  final List<(String, int)> grouped;
}

class SavedPerson {
  const SavedPerson({required this.id, this.newBusiness});

  final int id;
  final Business? newBusiness;
}

class DirectoryBook {
  DirectoryBook({
    required this.book,
    this.contacts = const NoPhoneContacts(),
    this.places = const NoPlaces(),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final NoteBook book;
  final PhoneContacts contacts;
  final Places places;
  final DateTime Function() _now;

  DirectoryStore get store => book.archive.directory;

  MapSpot? _here;

  Future<DirectoryView> view() async {
    final today = TaskCalendar.iso(_now());
    final rows = await book.archive.database.rawQuery(
        'SELECT t.person_id, COALESCE(t.business_id, p.business_id) AS b '
        'FROM tasks t LEFT JOIN people p ON p.id = t.person_id '
        "WHERE t.kind = 'visit' AND t.status != 'dismissed' AND t.day = ?",
        [today]);
    return DirectoryView(
      people: await store.people(),
      businesses: await store.businesses(),
      counts: await store.visitCounts(),
      todayPeople: {
        for (final r in rows)
          if (r['person_id'] != null) r['person_id']! as int,
      },
      todayBusinesses: {
        for (final r in rows)
          if (r['b'] != null) r['b']! as int,
      },
      here: _here,
    );
  }

  Future<MapSpot?> locateRep() async {
    final spot = await places.lastKnown();
    if (spot != null) {
      _here = spot;
      book.changed();
    }
    return spot;
  }

  Future<ContactsAccess> access() async {
    try {
      return await contacts.check();
    } catch (e) {
      DiagLog.line('FNCONTACTS check failed: $e');
      return ContactsAccess.denied;
    }
  }

  Future<ContactsAccess> askAccess() async {
    try {
      return await contacts.ask();
    } catch (e) {
      DiagLog.line('FNCONTACTS ask failed: $e');
      return ContactsAccess.denied;
    }
  }

  Future<List<IncomingContact>> newFromPhone() async {
    final linked = {
      for (final p in await store.people())
        if (p.phoneContactId != null) p.phoneContactId!,
    };
    final all = await contacts.all();
    return [
      for (final c in all)
        if (c.card.name.trim().isNotEmpty && !linked.contains(c.phoneId)) c,
    ]..sort((a, b) => a.card.name.toLowerCase().compareTo(b.card.name.toLowerCase()));
  }

  static bool suggested(IncomingContact c) =>
      c.card.company.trim().isNotEmpty ||
      c.addressKind == AddressKind.work ||
      BusinessSpotter.workDomainOf(c.card.email).isNotEmpty;

  Future<Spotted> spot(List<IncomingContact> picked) async =>
      BusinessSpotter.spot(picked, workDomain: await book.workDomain());

  Future<Business?> businessNamed(String company) async {
    final key = BusinessSpotter.companyKey(company);
    if (key.isEmpty) return null;
    for (final b in await store.businesses()) {
      if (BusinessSpotter.companyKey(b.name) == key) return b;
    }
    return null;
  }

  Future<SyncDone> bringIn(SyncChoices choices) async {
    final team = choices.team.toSet();
    final placed = <IncomingContact, int>{};
    final grouped = <(String, int)>[];
    final toLocate = <int>[];
    for (final guess in choices.businesses) {
      final existing = await businessNamed(guess.name);
      final id = existing?.id ??
          await store.saveBusiness(Business(
            name: guess.name,
            address: guess.address,
            emailDomain: guess.emailDomain,
            origin: choices.origin == PersonOrigin.csv
                ? BusinessOrigin.csv
                : BusinessOrigin.contacts,
            createdAt: _now(),
          ));
      if (existing?.spot == null && guess.address.isNotEmpty) toLocate.add(id);
      for (final m in guess.members) {
        placed[m] = id;
      }
      grouped.add((guess.name, guess.members.length));
    }
    var contactsIn = 0;
    var teammates = 0;
    for (final c in choices.picked) {
      final mate = team.contains(c);
      final businessId = mate ? null : placed[c];
      await store.savePerson(Person(
        name: c.card.name,
        company: businessId == null
            ? c.card.company
            : (await store.business(businessId))!.name,
        role: c.card.role,
        teammate: mate,
        phone: c.card.phone,
        email: c.card.email,
        address: c.card.address,
        businessId: businessId,
        phoneContactId: c.phoneId,
        pushed: c.phoneId == null ? null : c.card,
        origin: choices.origin,
      ));
      if (mate) {
        teammates++;
      } else {
        contactsIn++;
      }
    }
    if (choices.team.isNotEmpty) grouped.add(('Your team', choices.team.length));
    book.changed();
    unawaited(_locateAll(toLocate));
    return SyncDone(
      businesses: choices.businesses.length,
      contacts: contactsIn,
      teammates: teammates,
      grouped: grouped,
    );
  }

  Future<void> _locateAll(List<int> ids) async {
    for (final id in ids) {
      final b = await store.business(id);
      if (b != null) await lookUp(b);
    }
  }

  Future<SavedPerson> savePerson(Person p) async {
    Business? made;
    var person = p;
    if (!p.teammate && p.company.trim().isNotEmpty) {
      final have = await businessNamed(p.company);
      if (have == null) {
        final id = await store.saveBusiness(Business(
          name: p.company.trim(),
          address: p.address,
          emailDomain: BusinessSpotter.workDomainOf(p.email),
          origin: BusinessOrigin.manual,
          createdAt: _now(),
        ));
        made = await store.business(id);
        if (p.address.isNotEmpty) unawaited(lookUp(made!));
      }
      person = p.copyWith(
        company: (made ?? have)!.name,
        businessId: () => (made ?? have)!.id,
      );
    } else if (p.company.trim().isEmpty || p.teammate) {
      person = p.copyWith(businessId: () => null);
    }
    if (p.teammate && (await book.workDomain()).isEmpty) {
      final domain = BusinessSpotter.workDomainOf(p.email);
      if (domain.isNotEmpty) await book.setWorkDomain(domain);
    }
    final id = await store.savePerson(person);
    book.changed();
    return SavedPerson(id: id, newBusiness: made);
  }

  Future<void> removeBusiness(int id) async {
    await store.removeBusiness(id);
    book.changed();
  }

  Future<List<PushChange>> pushPlan() async => PushPlan.of(await store.people());

  Future<int> push(List<PushChange> changes) async {
    var done = 0;
    for (final change in changes) {
      if (await saveToPhone(change.person)) done++;
    }
    return done;
  }

  Future<bool> saveToPhone(Person p) async {
    try {
      if (await access() != ContactsAccess.granted &&
          await askAccess() != ContactsAccess.granted) {
        return false;
      }
      final card = p.card;
      final phoneId = await contacts.save(card, phoneId: p.phoneContactId);
      await store.markPushed(p.id!, phoneId, card);
      DiagLog.line('FNCONTACTS pushed person=${p.id} phone=$phoneId');
      book.changed();
      return true;
    } catch (e) {
      DiagLog.line('FNCONTACTS push failed person=${p.id}: $e');
      return false;
    }
  }

  Future<MapSpot?> lookUp(Business b) async {
    final spot = await places.lookup(b.address);
    if (spot != null) {
      await store.setSpot(b.id!, spot);
      book.changed();
    }
    return spot;
  }

  Future<MapSpot?> pinHere(Business b) async {
    final spot = await places.here(SpotSource.pin);
    if (spot != null) {
      _here = spot;
      await store.setSpot(b.id!, spot);
      book.changed();
    }
    return spot;
  }

  Future<void> visitedAt(int businessId) async {
    final b = await store.business(businessId);
    if (b == null || b.spot != null) return;
    final spot = await places.here(SpotSource.visit);
    if (spot != null) await store.setSpot(businessId, spot);
  }

  Future<List<Person>> phoneCandidates() async {
    try {
      if (await access() != ContactsAccess.granted) return const [];
      final known = {for (final p in await store.people()) p.name.trim()};
      return [
        for (final c in await newFromPhone())
          if (!known.contains(c.card.name.trim()))
          Person(
            name: c.card.name,
            company: c.card.company,
            role: c.card.role,
            phone: c.card.phone,
            email: c.card.email,
            address: c.card.address,
            phoneContactId: c.phoneId,
            pushed: c.card,
            origin: PersonOrigin.phone,
          ),
      ];
    } catch (e) {
      DiagLog.line('FNCONTACTS candidates failed: $e');
      return const [];
    }
  }

  Future<int> addHeard(Person p, {required List<PulledTask> tasks}) async {
    final saved = await savePerson(p);
    for (final t in tasks) {
      if (t.id == null) continue;
      await book.archive.database.update(
        'tasks',
        {
          'person_id': saved.id,
          'person': p.name,
          'business_id': (await store.person(saved.id))!.businessId,
        },
        where: 'id = ?',
        whereArgs: [t.id],
      );
    }
    if (p.heard != null) {
      await store.linkNote(p.heard!.noteId, personId: saved.id);
    }
    book.changed();
    return saved.id;
  }

  Future<List<CsvField>?> csvMatch(CsvTable table) async {
    final saved = await book.csvMatch(table.signature);
    if (saved == null) return null;
    final names = saved.split(',');
    if (names.length != table.headers.length) return null;
    return [for (final n in names) CsvField.values.byName(n)];
  }

  Future<void> rememberCsvMatch(CsvTable table, List<CsvField> match) =>
      book.setCsvMatch(table.signature, [for (final f in match) f.name].join(','));
}
