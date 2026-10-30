import 'package:flutter/material.dart';

import '../app_services.dart';
import '../design_tokens.dart';
import '../directory_rules.dart';
import '../widgets/parts.dart';
import 'day_parts.dart';

Future<void> showPushSheet(BuildContext context) async {
  final directory = Services.of(context).directory;
  final plan = await directory.pushPlan();
  if (!context.mounted) return;
  if (plan.isEmpty) {
    showToast(context, 'Your phone’s contacts already match the Directory');
    return;
  }
  final picked = await showSheet<List<PushChange>>(
    context,
    (_) => PushSheet(plan: plan),
  );
  if (picked == null || picked.isEmpty || !context.mounted) return;
  final done = await directory.push(picked);
  if (!context.mounted) return;
  showToast(
    context,
    done == picked.length
        ? 'Pushed $done to your phone’s contacts'
        : 'Pushed $done of ${picked.length}. Check that contacts are on for fieldr.',
  );
}

class PushSheet extends StatefulWidget {
  const PushSheet({super.key, required this.plan});

  final List<PushChange> plan;

  @override
  State<PushSheet> createState() => _PushSheetState();
}

class _PushSheetState extends State<PushSheet> {
  late final Set<PushChange> _on = widget.plan.toSet();

  static const Map<String, String> _labels = {
    'name': 'Name',
    'company': 'Company',
    'role': 'Role',
    'phone': 'Phone',
    'email': 'Email',
    'address': 'Address',
  };

  String _line(PushChange change, String field) {
    final now = change.person.card.toJson()[field]!;
    final was = change.person.pushed?.toJson()[field] ?? '';
    final label = _labels[field]!;
    if (change.isNew) return '$label: $now';
    if (was.isEmpty) return '$label: added $now';
    if (now.isEmpty) return '$label: removed $was';
    return '$label: $was → $now';
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final news = widget.plan.where((c) => c.isNew).length;
    final changed = widget.plan.length - news;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Push to phone contacts', style: t.sectionTitle),
        SizedBox(height: t.s4),
        Text(
          [
            if (news > 0) '$news new',
            if (changed > 0) '$changed changed since the last push',
          ].join(' · '),
          style: t.caption,
        ),
        SizedBox(height: t.s16),
        for (final change in widget.plan)
          Container(
            padding: EdgeInsets.symmetric(vertical: t.s12),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(color: t.line, width: t.hairline),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Initials(name: change.person.name),
                SizedBox(width: t.s12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              change.person.name,
                              style: t.bodyStrong,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          SizedBox(width: t.s8),
                          MicroLabelText(
                            change.isNew ? 'New' : 'Changed',
                            color: t.muted,
                          ),
                        ],
                      ),
                      for (final field in change.fields)
                        if (field != 'name' || !change.isNew)
                          Text(_line(change, field), style: t.caption),
                    ],
                  ),
                ),
                Checkbox(
                  value: _on.contains(change),
                  onChanged: (v) => setState(
                    () => v == true ? _on.add(change) : _on.remove(change),
                  ),
                ),
              ],
            ),
          ),
        SizedBox(height: t.s16),
        BlackButton(
          label: 'Push ${_on.length} to phone contacts',
          icon: Icons.ios_share,
          onTap: _on.isEmpty
              ? null
              : () => Navigator.of(context).pop([
                    for (final c in widget.plan)
                      if (_on.contains(c)) c,
                  ]),
        ),
      ],
    );
  }
}
