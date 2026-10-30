import 'package:flutter/material.dart';

import '../design_tokens.dart';
import '../note_models.dart';
import '../widgets/parts.dart';

const String someoneNew = '__someone_new__';

String heardName(PulledItem item) => item.fields['heard'] ?? item.title;

Future<String?> pickNameSheet(BuildContext context, PulledItem item) async {
  final picked = await showSheet<String>(
    context,
    (c) => _NamePicker(item: item),
  );
  if (picked == someoneNew) return heardName(item);
  return picked;
}

class _NamePicker extends StatefulWidget {
  const _NamePicker({required this.item});

  final PulledItem item;

  @override
  State<_NamePicker> createState() => _NamePickerState();
}

class _NamePickerState extends State<_NamePicker> {
  late String _choice = widget.item.title;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final heard = heardName(widget.item);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Which $heard did you mean?', style: t.sectionTitle),
        SizedBox(height: t.s4),
        Text(
          'We used the best match. Pick another if it’s wrong.',
          style: t.caption,
        ),
        SizedBox(height: t.s16),
        NameChoices(
          choices: widget.item.choices,
          best: widget.item.choices.firstOrNull,
          selected: _choice,
          onSelect: (c) => setState(() => _choice = c),
          newLabel: 'Add $heard to your Directory',
        ),
        SizedBox(height: t.s16),
        BlackButton(
          label: _choice == someoneNew ? 'Add someone new' : 'Use $_choice',
          icon: Icons.check,
          onTap: () => Navigator.of(context).pop(_choice),
        ),
      ],
    );
  }
}

class NameChoices extends StatelessWidget {
  const NameChoices({
    super.key,
    required this.choices,
    required this.best,
    required this.selected,
    required this.onSelect,
    required this.newLabel,
  });

  final List<String> choices;
  final String? best;
  final String selected;
  final ValueChanged<String> onSelect;
  final String newLabel;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    Widget row(String value, String title, String? line, {bool isNew = false}) {
      final on = selected == value;
      return Semantics(
        selected: on,
        inMutuallyExclusiveGroup: true,
        child: Tap(
          onTap: () => onSelect(value),
          label: title,
          child: Container(
            margin: EdgeInsets.only(bottom: t.s8),
            padding: EdgeInsets.all(t.s12),
            decoration: BoxDecoration(
              color: on ? t.bg : t.surface,
              borderRadius: BorderRadius.circular(t.rLg),
              border: Border.all(color: on ? t.ink : t.surface, width: 2),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: on ? t.ink : t.bg,
                  child: isNew
                      ? Icon(Icons.add, size: 18, color: on ? t.onInk : t.ink)
                      : Text(
                          _initials(title),
                          style: t.small.copyWith(
                            color: on ? t.onInk : t.ink,
                          ),
                        ),
                ),
                SizedBox(width: t.s12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              title,
                              style: t.bodyStrong.copyWith(fontSize: 14),
                            ),
                          ),
                          if (value == best) ...[
                            SizedBox(width: t.s8),
                            Container(
                              padding: EdgeInsets.symmetric(
                                horizontal: t.s6,
                                vertical: t.s2,
                              ),
                              color: t.accentSoft,
                              child: Text(
                                'BEST MATCH',
                                style: t.tag.copyWith(color: t.accent),
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (line != null) Text(line, style: t.caption),
                    ],
                  ),
                ),
                Icon(
                  on ? Icons.radio_button_checked : Icons.radio_button_off,
                  color: on ? t.ink : t.faint,
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Column(
      children: [
        for (final c in choices) row(c, c, null),
        row(someoneNew, 'Someone new', newLabel, isNew: true),
      ],
    );
  }

  static String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    return parts.take(2).map((p) => p.isEmpty ? '' : p[0].toUpperCase()).join();
  }
}

sealed class ItemEdit {
  const ItemEdit();
}

class ItemChanged extends ItemEdit {
  const ItemChanged(this.item);

  final PulledItem item;
}

class ItemRemoved extends ItemEdit {
  const ItemRemoved();
}

Future<ItemEdit?> editItemSheet(
  BuildContext context, {
  required PulledItem item,
  required void Function(int atMs) onPlay,
}) =>
    showSheet<ItemEdit>(
      context,
      (c) => _ItemSheet(item: item, onPlay: onPlay),
    );

IconData _fieldIcon(String key) => switch (key) {
      'client' || 'company' => Icons.apartment_outlined,
      'date' || 'day' => Icons.calendar_today_outlined,
      'time' => Icons.schedule_outlined,
      'who' || 'see' || 'to' => Icons.person_outline,
      'phone' => Icons.call_outlined,
      'email' => Icons.mail_outline,
      'calendar' => Icons.event_available_outlined,
      'role' => Icons.badge_outlined,
      _ => Icons.notes_outlined,
    };

String _fieldLabel(String key) =>
    key.isEmpty ? key : key[0].toUpperCase() + key.substring(1);

class _ItemSheet extends StatefulWidget {
  const _ItemSheet({required this.item, required this.onPlay});

  final PulledItem item;
  final void Function(int atMs) onPlay;

  @override
  State<_ItemSheet> createState() => _ItemSheetState();
}

class _ItemSheetState extends State<_ItemSheet> {
  late PulledItem _item = widget.item;

  static const Set<String> _hidden = {'channel', 'heard'};

  Future<void> _rename() async {
    final text = await askText(
      context,
      title: 'Rename',
      initial: _item.title,
    );
    if (text == null || text.trim().isEmpty) return;
    setState(() => _item = _item.copyWith(title: text.trim()));
  }

  Future<void> _editField(String key) async {
    final text = await askText(
      context,
      title: _fieldLabel(key),
      initial: _item.fields[key] ?? '',
      maxLines: key == 'notes' ? 4 : 1,
    );
    if (text == null) return;
    setState(() {
      _item = _item.copyWith(fields: {..._item.fields, key: text.trim()});
    });
  }

  void _setChannel(String channel) => setState(() {
        _item = _item.copyWith(fields: {..._item.fields, 'channel': channel});
      });

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final keys = [
      for (final k in _item.fields.keys)
        if (!_hidden.contains(k)) k,
    ];
    if (_item.kind == PulledKind.other && !keys.contains('notes')) {
      keys.add('notes');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(pulledIcon(_item), size: 16, color: t.muted),
                      SizedBox(width: t.s6),
                      Flexible(
                        child: MicroLabelText(
                          '${pulledKindLabel(_item)} · added from your note',
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: t.s8),
                  Tap(
                    onTap: _rename,
                    label: 'Rename',
                    child: Text(_item.title, style: t.title),
                  ),
                ],
              ),
            ),
            RoundIconButton(
              icon: Icons.close,
              label: 'Close',
              onTap: () => Navigator.of(context).pop(),
            ),
          ],
        ),
        if (_item.quote != null && _item.quote!.isNotEmpty) ...[
          SizedBox(height: t.s16),
          Card2(
            child: Row(
              children: [
                RoundIconButton(
                  icon: Icons.play_arrow,
                  label: 'Play this moment',
                  fill: t.ink,
                  color: t.onInk,
                  onTap: _item.atMs == null
                      ? null
                      : () => widget.onPlay(_item.atMs!),
                ),
                SizedBox(width: t.s12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '“${_item.quote}”',
                        style: t.body.copyWith(fontStyle: FontStyle.italic),
                      ),
                      if (_item.atMs != null)
                        Text(
                          'Heard at ${clockMs(_item.atMs)}',
                          style: t.caption,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
        if (_item.kind == PulledKind.message) ...[
          SizedBox(height: t.s16),
          Row(
            children: [
              ChipPill(
                label: 'Email',
                icon: Icons.mail_outline,
                selected: _item.fields['channel'] != 'text',
                onTap: () => _setChannel('email'),
              ),
              SizedBox(width: t.s8),
              ChipPill(
                label: 'Text',
                icon: Icons.chat_bubble_outline,
                selected: _item.fields['channel'] == 'text',
                onTap: () => _setChannel('text'),
              ),
            ],
          ),
        ],
        if (keys.isNotEmpty) ...[
          SizedBox(height: t.s16),
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(t.rLg),
              border: Border.all(color: t.line, width: t.hairline),
            ),
            child: Column(
              children: [
                for (final (i, key) in keys.indexed)
                  FieldRow(
                    icon: _fieldIcon(key),
                    label: _fieldLabel(key),
                    value: _item.fields[key] ?? '',
                    last: i == keys.length - 1,
                    onTap: () => _editField(key),
                  ),
              ],
            ),
          ),
        ],
        SizedBox(height: t.s24),
        BlackButton(
          label: 'Done',
          icon: Icons.check,
          onTap: () => Navigator.of(context).pop(ItemChanged(_item)),
        ),
        SizedBox(height: t.s8),
        Center(
          child: TextLink(
            label: _item.kind.isTask ? 'Remove this task' : 'Remove',
            color: t.live,
            onTap: () => Navigator.of(context).pop(const ItemRemoved()),
          ),
        ),
      ],
    );
  }
}
