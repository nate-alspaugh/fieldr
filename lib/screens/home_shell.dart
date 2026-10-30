import 'package:flutter/material.dart';

import '../design_tokens.dart';
import '../widgets/parts.dart';
import 'entries_screen.dart';
import 'new_note_screen.dart';
import 'settings_screen.dart';

enum HomeTab { today, record, directory, entries }

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, this.initial = HomeTab.record});

  final HomeTab initial;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  late HomeTab _tab = widget.initial;

  void _go(HomeTab tab) => setState(() => _tab = tab);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBody: true,
      body: IndexedStack(
        index: _tab.index,
        children: [
          _LaterTab(
            title: 'Today',
            icon: Icons.calendar_today_outlined,
            heading: 'Your day shows here',
            body: 'Visits, calls and messages from your notes land on '
                'the right day.',
            onRecord: () => _go(HomeTab.record),
            trailing: const SettingsAvatar(),
          ),
          NewNoteScreen(onEditLists: () => _go(HomeTab.entries)),
          _LaterTab(
            title: 'Directory',
            icon: Icons.contacts_outlined,
            heading: 'Your people and businesses show here',
            body: 'Companies and contacts you mention in notes are '
                'collected here.',
            onRecord: () => _go(HomeTab.record),
          ),
          const EntriesScreen(),
        ],
      ),
      bottomNavigationBar: FloatingTabBar(current: _tab, onSelect: _go),
    );
  }
}

class FloatingTabBar extends StatelessWidget {
  const FloatingTabBar({
    super.key,
    required this.current,
    required this.onSelect,
  });

  final HomeTab current;
  final ValueChanged<HomeTab> onSelect;

  static const Map<HomeTab, (String, IconData)> _items = {
    HomeTab.today: ('Today', Icons.calendar_today_outlined),
    HomeTab.record: ('Record', Icons.mic_none),
    HomeTab.directory: ('Directory', Icons.contacts_outlined),
    HomeTab.entries: ('Entries', Icons.article_outlined),
  };

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return SafeArea(
      minimum: EdgeInsets.fromLTRB(t.s16, 0, t.s16, t.s8),
      child: Container(
        height: 64,
        padding: EdgeInsets.all(t.s6),
        decoration: BoxDecoration(
          color: t.bg,
          borderRadius: BorderRadius.circular(t.r2Xl + 8),
          border: Border.all(color: t.line, width: t.hairline),
          boxShadow: t.e3,
        ),
        child: Row(
          children: [
            for (final entry in _items.entries)
              Expanded(
                child: Semantics(
                  selected: entry.key == current,
                  child: Tap(
                    onTap: () => onSelect(entry.key),
                    label: entry.value.$1,
                    child: AnimatedContainer(
                      duration: motion(context, t.micro),
                      decoration: BoxDecoration(
                        color: entry.key == current
                            ? t.surface
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(t.r2Xl),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            entry.value.$2,
                            size: 20,
                            color: entry.key == current ? t.ink : t.muted,
                          ),
                          SizedBox(height: t.s2),
                          Text(
                            entry.value.$1,
                            style: t.small.copyWith(
                              fontSize: 10,
                              fontWeight: FontWeight.w500,
                              color: entry.key == current ? t.ink : t.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _LaterTab extends StatelessWidget {
  const _LaterTab({
    required this.title,
    required this.icon,
    required this.heading,
    required this.body,
    required this.onRecord,
    this.trailing,
  });

  final String title;
  final Widget? trailing;
  final IconData icon;
  final String heading;
  final String body;
  final VoidCallback onRecord;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return SafeArea(
      child: ListView(
        padding: EdgeInsets.fromLTRB(t.gutter, t.s32, t.gutter, 120),
        children: [
          Row(
            children: [
              Expanded(child: Text(title, style: t.display)),
              ?trailing,
            ],
          ),
          SizedBox(height: t.s24),
          EmptyState(
            icon: icon,
            title: heading,
            body: body,
            action: BlackButton(
              label: 'Start a note',
              icon: Icons.mic_none,
              onTap: onRecord,
            ),
          ),
        ],
      ),
    );
  }
}
