import 'package:flutter/material.dart';

import '../app_services.dart';
import '../design_tokens.dart';
import '../note_models.dart';
import '../widgets/parts.dart';
import 'topic_voice_sheet.dart';

const List<(String, String)> starterTopics = [
  ('Pricing', 'Prices, a quote, or what something costs came up.'),
  ('Retreads', 'Retreading or recapping their tires came up.'),
  (
    'Competitors',
    'Another supplier or brand they buy from or are considering.',
  ),
  (
    'Roadside downtime',
    'Trucks off the road: blowouts, breakdowns, roadside calls.',
  ),
  ('Fleet size', 'How many trucks, trailers or machines they run.'),
  ('Who makes the call', 'Who decides, approves or signs off on buying.'),
  ('Next visit', 'A day, date or time was named for the next visit.'),
];

class ListEditorScreen extends StatefulWidget {
  const ListEditorScreen({super.key, required this.list, this.isNew = false});

  final TalkingPointList list;
  final bool isNew;

  @override
  State<ListEditorScreen> createState() => _ListEditorScreenState();
}

class _ListEditorScreenState extends State<ListEditorScreen> {
  late TalkingPointList _list = widget.list;
  late final TextEditingController _name = TextEditingController(
    text: widget.list.name,
  );
  final TextEditingController _add = TextEditingController();
  int _listCount = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    Services.of(context).book.lists().then((all) {
      if (mounted) setState(() => _listCount = all.length);
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _add.dispose();
    super.dispose();
  }

  void _setTopics(List<Topic> topics) =>
      setState(() => _list = _list.copyWith(topics: topics));

  void _addTopic(String name, String meaning) {
    if (name.trim().isEmpty) return;
    final topic = Services.of(context).book.newTopic(
      name: name.trim(),
      meaning: meaning.trim().isEmpty ? name.trim() : meaning.trim(),
    );
    _setTopics([..._list.topics, topic]);
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      showToast(context, 'Give the list a name first.');
      return;
    }
    await Services.of(context).book.saveList(
      _list.copyWith(name: name, isDefault: _list.isDefault || _listCount == 0),
    );
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete this list?'),
        content: const Text(
          'Notes already recorded with it keep their topics.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(c).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Tokens.of(c).live),
            onPressed: () => Navigator.of(c).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    await Services.of(context).book.deleteList(_list.id);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _editTopic(int i) async {
    final edited = await showSheet<Topic>(
      context,
      (c) => TopicEditCard(topic: _list.topics[i]),
    );
    if (edited == null) return;
    _setTopics([..._list.topics]..[i] = edited);
  }

  Future<void> _voice() async {
    final draft = await showTopicVoiceSheet(context);
    if (draft == null || !mounted) return;
    final topic = Services.of(
      context,
    ).book.newTopic(name: draft.name, meaning: draft.meaning);
    _setTopics([
      ..._list.topics,
      draft.scope == null ? topic : topic.copyWith(scope: draft.scope),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final names = {for (final x in _list.topics) x.name.toLowerCase()};
    final suggestions = [
      for (final s in starterTopics)
        if (!names.contains(s.$1.toLowerCase())) s,
    ].take(3);
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.fromLTRB(t.gutter, t.s8, t.gutter, t.s48),
          children: [
            SizedBox(
              height: 56,
              child: Row(
                children: [
                  Tap(
                    onTap: () => Navigator.of(context).pop(),
                    label: 'Cancel',
                    child: Text(
                      'Cancel',
                      style: t.body.copyWith(fontSize: 17, color: t.muted),
                    ),
                  ),
                  const Spacer(),
                  Tap(
                    onTap: _save,
                    label: 'Save',
                    child: Text(
                      'Save',
                      style: t.sectionTitle.copyWith(color: t.accent),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(height: t.s16),
            Text('Talking points', style: t.display.copyWith(fontSize: 34)),
            SizedBox(height: t.s8),
            Text(
              'List what you want to cover. We’ll tick each one off the '
              'moment you say it.',
              style: t.body.copyWith(color: t.muted),
            ),
            SizedBox(height: t.s24),
            Card2(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const MicroLabelText('Name'),
                  TextField(
                    key: const Key('list-name'),
                    controller: _name,
                    style: t.body.copyWith(fontSize: 17),
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      hintText: 'Fleet visits',
                      fillColor: t.surface,
                      contentPadding: EdgeInsets.symmetric(vertical: t.s8),
                      constraints: const BoxConstraints(),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(height: t.s12),
            Card2(
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Default list', style: t.rowTitle),
                        Text('New notes start on this list.', style: t.caption),
                      ],
                    ),
                  ),
                  Switch(
                    key: const Key('default-switch'),
                    value: _list.isDefault,
                    activeThumbColor: t.bg,
                    activeTrackColor: t.ink,
                    onChanged: widget.list.isDefault
                        ? null
                        : (v) => setState(
                            () => _list = _list.copyWith(isDefault: v),
                          ),
                  ),
                ],
              ),
            ),
            SizedBox(height: t.s24),
            SectionHeader(title: 'Topics', trailing: '${_list.topics.length}'),
            SizedBox(height: t.s12),
            if (_list.overSoftLimit) ...[
              Card2(
                fill: t.caution.wash,
                child: Text(
                  'That’s a lot to listen for. More than '
                  '${TalkingPointList.softTopicLimit} topics makes each check '
                  'slower.',
                  style: t.caption.copyWith(color: t.ink),
                ),
              ),
              SizedBox(height: t.s12),
            ],
            if (_list.topics.isNotEmpty)
              Container(
                decoration: BoxDecoration(
                  color: t.surface,
                  borderRadius: BorderRadius.circular(t.rXl),
                ),
                child: ReorderableListView(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  buildDefaultDragHandles: false,
                  onReorderItem: (from, to) {
                    final next = [..._list.topics];
                    next.insert(to, next.removeAt(from));
                    _setTopics(next);
                  },
                  children: [
                    for (final (i, topic) in _list.topics.indexed)
                      _TopicLine(
                        key: ValueKey(topic.id),
                        index: i,
                        topic: topic,
                        last: i == _list.topics.length - 1,
                        onTap: () => _editTopic(i),
                        onRemove: () =>
                            _setTopics([..._list.topics]..removeAt(i)),
                      ),
                  ],
                ),
              ),
            SizedBox(height: t.s12),
            TextField(
              key: const Key('add-topic'),
              controller: _add,
              style: t.body,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.done,
              onSubmitted: (v) {
                _addTopic(v, v);
                _add.clear();
              },
              decoration: InputDecoration(
                hintText: 'Add a topic, or say it out loud',
                fillColor: t.bg,
                prefixIcon: Icon(Icons.add, color: t.muted),
                suffixIcon: IconButton(
                  tooltip: 'Say a topic',
                  icon: Icon(Icons.mic_none, color: t.ink),
                  onPressed: _voice,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(t.rLg),
                  borderSide: BorderSide(color: t.lineStrong, width: 1.5),
                ),
              ),
            ),
            if (suggestions.isNotEmpty) ...[
              SizedBox(height: t.s24),
              const MicroLabelText('Suggested'),
              SizedBox(height: t.s12),
              Wrap(
                spacing: t.s8,
                runSpacing: t.s8,
                children: [
                  for (final s in suggestions)
                    ChipPill(
                      label: s.$1,
                      icon: Icons.add,
                      iconColor: t.accent,
                      onTap: () => _addTopic(s.$1, s.$2),
                    ),
                ],
              ),
            ],
            if (!widget.isNew && _listCount > 1) ...[
              SizedBox(height: t.s32),
              Center(
                child: TextLink(
                  label: 'Delete this list',
                  color: t.live,
                  onTap: _delete,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TopicLine extends StatelessWidget {
  const _TopicLine({
    super.key,
    required this.index,
    required this.topic,
    required this.last,
    required this.onTap,
    required this.onRemove,
  });

  final int index;
  final Topic topic;
  final bool last;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Material(
      color: Colors.transparent,
      child: Tap(
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.fromLTRB(t.s8, t.s16, t.s8, t.s16),
          decoration: BoxDecoration(
            border: last
                ? null
                : Border(bottom: BorderSide(color: t.bg, width: 1.5)),
          ),
          child: Row(
            children: [
              ReorderableDragStartListener(
                index: index,
                child: Padding(
                  padding: EdgeInsets.all(t.s4),
                  child: Icon(Icons.drag_indicator, color: t.faint),
                ),
              ),
              SizedBox(width: t.s8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(topic.name, style: t.rowTitle.copyWith(fontSize: 17)),
                    if (topic.meaning.isNotEmpty && topic.meaning != topic.name)
                      Text(
                        topic.meaning,
                        style: t.caption,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    if (topic.scope != null)
                      Padding(
                        padding: EdgeInsets.only(top: t.s4),
                        child: ScopeTag(scope: topic.scope!),
                      ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Remove ${topic.name}',
                onPressed: onRemove,
                icon: Icon(Icons.close, color: t.faint),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class TopicEditCard extends StatefulWidget {
  const TopicEditCard({super.key, required this.topic});

  final Topic topic;

  @override
  State<TopicEditCard> createState() => _TopicEditCardState();
}

class _TopicEditCardState extends State<TopicEditCard> {
  late final TextEditingController _name = TextEditingController(
    text: widget.topic.name,
  );
  late final TextEditingController _meaning = TextEditingController(
    text: widget.topic.meaning,
  );
  late TopicScope? _scope = widget.topic.scope;

  @override
  void dispose() {
    _name.dispose();
    _meaning.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Edit topic', style: t.sectionTitle),
        SizedBox(height: t.s16),
        const MicroLabelText('Name'),
        SizedBox(height: t.s8),
        TextField(
          key: const Key('topic-name'),
          controller: _name,
          style: t.body,
          textCapitalization: TextCapitalization.sentences,
        ),
        SizedBox(height: t.s16),
        const MicroLabelText('What it means'),
        SizedBox(height: t.s8),
        TextField(
          key: const Key('topic-meaning'),
          controller: _meaning,
          style: t.body,
          maxLines: null,
          textCapitalization: TextCapitalization.sentences,
        ),
        SizedBox(height: t.s16),
        ScopePicker(
          scope: _scope,
          onChanged: (s) => setState(() => _scope = s),
        ),
        SizedBox(height: t.s24),
        BlackButton(
          label: 'Done',
          icon: Icons.check,
          onTap: () {
            final name = _name.text.trim();
            if (name.isEmpty) return;
            Navigator.of(context).pop(
              widget.topic.copyWith(
                name: name,
                meaning: _meaning.text.trim().isEmpty
                    ? name
                    : _meaning.text.trim(),
                scope: _scope,
                clearScope: _scope == null,
              ),
            );
          },
        ),
      ],
    );
  }
}

class ScopePicker extends StatelessWidget {
  const ScopePicker({super.key, required this.scope, required this.onChanged});

  final TopicScope? scope;
  final ValueChanged<TopicScope?> onChanged;

  Future<void> _pick(BuildContext context, ScopeKind kind) async {
    final name = await askText(
      context,
      title: kind == ScopeKind.person
          ? 'Only with which person?'
          : 'Only for which client?',
      initial: scope?.kind == kind ? scope!.name : '',
      action: 'Use',
    );
    if (name == null || name.trim().isEmpty) return;
    onChanged(TopicScope(kind, name.trim()));
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Row(
      children: [
        Text('Use for', style: t.body.copyWith(color: t.muted)),
        SizedBox(width: t.s12),
        const Spacer(),
        Flexible(
          flex: 6,
          child: PopupMenuButton<int>(
            tooltip: 'Use for',
            onSelected: (v) => switch (v) {
              0 => onChanged(null),
              1 => _pick(context, ScopeKind.person),
              _ => _pick(context, ScopeKind.client),
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 0, child: Text('Every note')),
              PopupMenuItem(value: 1, child: Text('Only with a person…')),
              PopupMenuItem(value: 2, child: Text('Only for a client…')),
            ],
            child: Container(
              height: 40,
              padding: EdgeInsets.symmetric(horizontal: t.s16),
              decoration: BoxDecoration(
                color: t.bg,
                borderRadius: BorderRadius.circular(t.rFull),
                border: Border.all(color: t.line),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    scope == null
                        ? Icons.public
                        : (scope!.kind == ScopeKind.person
                              ? Icons.person_outline
                              : Icons.apartment_outlined),
                    size: 16,
                  ),
                  SizedBox(width: t.s6),
                  Flexible(
                    child: Text(
                      scope?.label ?? 'Every note',
                      overflow: TextOverflow.ellipsis,
                      style: t.secondary.copyWith(
                        color: t.ink,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  SizedBox(width: t.s4),
                  const Icon(Icons.expand_more, size: 18),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
