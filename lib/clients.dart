import 'directory.dart';
import 'people.dart';
import 'tasks.dart';

class ClientIndex {
  ClientIndex({
    required List<Person> people,
    required List<Business> businesses,
  })  : _people = {
          for (final p in people)
            if (p.id != null) p.id!: p,
        },
        _businesses = {
          for (final b in businesses)
            if (b.id != null) b.id!: b,
        },
        _byName = {
          for (final b in businesses)
            if (b.id != null) _key(b.name): b,
        };

  final Map<int, Person> _people;
  final Map<int, Business> _businesses;
  final Map<String, Business> _byName;

  static String _key(String name) =>
      name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  Person? person(int? id) => id == null ? null : _people[id];

  Business? business(int? id) => id == null ? null : _businesses[id];

  Business? named(String? name) =>
      name == null || name.trim().isEmpty ? null : _byName[_key(name)];

  Iterable<Person> get people => _people.values;

  Iterable<Business> get businesses => _businesses.values;

  Business? businessOfPerson(Person? p) {
    if (p == null) return null;
    return business(p.businessId) ?? named(p.company);
  }

  Business? businessOf(PulledTask task) =>
      business(task.businessId) ?? businessOfPerson(person(task.personId));

  List<Person> peopleAt(Business b) => [
        for (final p in _people.values)
          if (p.businessId == b.id ||
              (p.businessId == null && _key(p.company) == _key(b.name)))
            p,
      ]..sort((a, b) => a.name.compareTo(b.name));

  String? clientName(PulledTask task) {
    final b = businessOf(task);
    if (b != null) return b.name;
    final company = person(task.personId)?.company.trim() ?? '';
    return company.isEmpty ? null : company;
  }
}
