library;

enum Coverage { pending, covered }

class ChecklistItem {
  ChecklistItem({
    required this.label,
    String? criteria,
    this.examples = '',
  }) : criteria = criteria ?? label;

  String label;

  String criteria;

  String examples;

  List<String> get exampleLines => [
        for (final line in examples.split('\n'))
          if (line.trim().isNotEmpty) line.trim(),
      ];

  Coverage status = Coverage.pending;

  bool confirmed = false;

  String? evidence;

  bool get isBlank => label.trim().isEmpty;

  void clear() {
    status = Coverage.pending;
    confirmed = false;
    evidence = null;
  }

  factory ChecklistItem.fromJson(Map<String, dynamic> json) => ChecklistItem(
        label: json['label'] as String,
        criteria: json['criteria'] as String?,
        examples: json['examples'] as String? ?? '',
      );

  Map<String, dynamic> toJson() => {
        'label': label,
        'criteria': criteria,
        'examples': examples,
      };
}

class CoverageChecklist {
  CoverageChecklist({
    required this.id,
    required this.name,
    required this.items,
  });

  final String id;

  final String name;

  final List<ChecklistItem> items;

  int get length => items.length;

  int get coveredCount =>
      items.where((i) => i.status == Coverage.covered).length;

  List<ChecklistItem> get missed =>
      items.where((i) => i.status != Coverage.covered).toList();

  List<ChecklistItem> get pending => [
        for (final i in items)
          if (i.status != Coverage.covered && !i.isBlank) i,
      ];

  ChecklistItem? byLabel(String label) {
    final want = label.trim().toLowerCase();
    for (final i in items) {
      if (i.label.trim().toLowerCase() == want) return i;
    }
    return null;
  }

  void clear() {
    for (final item in items) {
      item.clear();
    }
  }

  factory CoverageChecklist.fromJson(Map<String, dynamic> json) =>
      CoverageChecklist(
        id: json['id'] as String,
        name: json['name'] as String,
        items: [
          for (final i in (json['items'] as List? ?? const []))
            ChecklistItem.fromJson(i as Map<String, dynamic>),
        ],
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'items': [for (final i in items) i.toJson()],
      };
}
