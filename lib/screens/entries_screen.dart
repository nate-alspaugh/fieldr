import 'package:flutter/material.dart';

import '../app_services.dart';
import '../app_theme.dart';
import '../design_tokens.dart';
import '../note_book.dart';
import '../note_models.dart';
import '../widgets/parts.dart';
import 'backup_actions.dart';
import 'list_editor_screen.dart';
import 'note_actions.dart';
import 'summary_screen.dart';

class EntriesScreen extends StatefulWidget {
  const EntriesScreen({super.key});

  @override
  State<EntriesScreen> createState() => _EntriesScreenState();
}

class _EntriesScreenState extends State<EntriesScreen> {
  AppServices? _services;
  List<TalkingPointList>? _lists;
  List<NoteSummary>? _notes;
  int _total = 0;
  int _bytes = 0;
  DateTime? _lastBackup;
  String? _error;
  EntryFilter _filter = EntryFilter.all;
  final TextEditingController _search = TextEditingController();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final services = Services.of(context);
    if (_services == services) return;
    _services?.book.removeListener(_load);
    _services = services..book.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    _services?.book.removeListener(_load);
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final book = _services!.book;
    try {
      final lists = await book.lists();
      final all = await book.summaries();
      final notes = await book.summaries(query: _search.text, filter: _filter);
      final bytes = await book.storedBytes();
      final lastBackup = await book.lastBackup();
      if (!mounted) return;
      setState(() {
        _lists = lists;
        _notes = notes;
        _total = all.length;
        _bytes = bytes;
        _lastBackup = lastBackup;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = 'Your entries couldn’t be read.');
    }
  }

  void _openList(TalkingPointList? list) => Navigator.of(context).push(
        fieldrRoute<void>(
          (_) => ListEditorScreen(
            list: list ?? _services!.book.newList(),
            isNew: list == null,
          ),
          fullscreen: true,
        ),
      );

  void _openNote(NoteSummary note) => Navigator.of(context).push(
        fieldrRoute<void>((_) => SummaryScreen(noteId: note.id)),
      );

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final lists = _lists;
    final notes = _notes;
    return SafeArea(
      child: _error != null
          ? Padding(
              padding: EdgeInsets.all(t.gutter),
              child: ErrorState(message: _error!, onRetry: _load),
            )
          : lists == null || notes == null
              ? const LoadingState()
              : ListView(
                  padding: EdgeInsets.fromLTRB(0, t.s32, 0, 120),
                  children: [
                    _pad(t, Text(
                      '$_total ${_total == 1 ? 'entry' : 'entries'}',
                      style: t.caption.copyWith(fontWeight: FontWeight.w500),
                    )),
                    _pad(
                      t,
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Entries',
                              style: t.display.copyWith(fontSize: 40),
                            ),
                          ),
                          RoundIconButton(
                            key: const Key('entries-backup-icon'),
                            icon: Icons.move_to_inbox_outlined,
                            label: 'Back up',
                            size: 52,
                            iconSize: 24,
                            onTap: () => runBackup(context),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(height: t.s24),
                    _pad(
                      t,
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Talking point lists',
                              style: t.sectionTitle.copyWith(fontSize: 19),
                            ),
                          ),
                          TextLink(
                            label: '+ New list',
                            onTap: () => _openList(null),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(height: t.s12),
                    SizedBox(
                      height: 150,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: EdgeInsets.symmetric(horizontal: t.gutter),
                        itemCount: lists.length,
                        separatorBuilder: (_, _) => SizedBox(width: t.s12),
                        itemBuilder: (context, i) => _ListCard(
                          list: lists[i],
                          onTap: () => _openList(lists[i]),
                        ),
                      ),
                    ),
                    SizedBox(height: t.s32),
                    _pad(t, Text('Your entries', style: t.sectionTitle.copyWith(fontSize: 19))),
                    SizedBox(height: t.s12),
                    _pad(
                      t,
                      TextField(
                        key: const Key('entries-search'),
                        controller: _search,
                        style: t.body,
                        textInputAction: TextInputAction.search,
                        onChanged: (_) => _load(),
                        decoration: InputDecoration(
                          hintText: 'Search everything you said',
                          prefixIcon: Icon(Icons.search, color: t.ink),
                        ),
                      ),
                    ),
                    SizedBox(height: t.s12),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: EdgeInsets.symmetric(horizontal: t.gutter),
                      child: Row(
                        children: [
                          for (final (filter, label) in const [
                            (EntryFilter.all, 'All'),
                            (EntryFilter.visits, 'Visits'),
                            (EntryFilter.quick, 'Quick notes'),
                            (EntryFilter.openItems, 'Has open items'),
                          ]) ...[
                            ChipPill(
                              label: label,
                              selected: _filter == filter,
                              onTap: () {
                                setState(() => _filter = filter);
                                _load();
                              },
                            ),
                            SizedBox(width: t.s8),
                          ],
                        ],
                      ),
                    ),
                    SizedBox(height: t.s16),
                    if (notes.isEmpty)
                      _pad(
                        t,
                        EmptyState(
                          icon: Icons.graphic_eq,
                          title: _total == 0
                              ? 'No entries yet'
                              : 'Nothing matches',
                          body: _total == 0
                              ? 'Every note you record is kept here.'
                              : 'Try other words or another filter.',
                        ),
                      ),
                    ..._grouped(t, notes),
                    SizedBox(height: t.s32),
                    _pad(
                      t,
                      _BackupCard(
                        bytes: _bytes,
                        lastBackup: _lastBackup,
                        now: _services!.now(),
                        onBackUp: () => runBackup(context),
                      ),
                    ),
                  ],
                ),
    );
  }

  Widget _pad(Tokens t, Widget child) => Padding(
        padding: EdgeInsets.symmetric(horizontal: t.gutter),
        child: child,
      );

  List<Widget> _grouped(Tokens t, List<NoteSummary> notes) {
    final now = _services!.now();
    final today = DateTime(now.year, now.month, now.day);
    String group(NoteSummary n) {
      final d = DateTime(n.createdAt.year, n.createdAt.month, n.createdAt.day);
      final gap = today.difference(d).inDays;
      if (gap <= 0) return 'Today';
      if (gap < 7) return 'This week';
      return 'Earlier';
    }

    final out = <Widget>[];
    String? current;
    for (final note in notes) {
      final g = group(note);
      if (g != current) {
        current = g;
        out.add(Padding(
          padding: EdgeInsets.fromLTRB(t.gutter, t.s16, t.gutter, t.s8),
          child: Text(
            g.toUpperCase(),
            style: t.small.copyWith(fontSize: 13, fontWeight: FontWeight.w700),
          ),
        ));
      }
      out.add(_EntryRow(
        note: note,
        now: now,
        onTap: () => _openNote(note),
        onMenu: () => noteMenu(
          context,
          noteId: note.id,
          title: note.title,
          taskCount: note.taskCount,
        ),
      ));
    }
    return out;
  }
}

class _BackupCard extends StatelessWidget {
  const _BackupCard({
    required this.bytes,
    required this.lastBackup,
    required this.now,
    required this.onBackUp,
  });

  final int bytes;
  final DateTime? lastBackup;
  final DateTime now;
  final VoidCallback onBackUp;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final size = lastBackup == null
        ? '${sizeText(bytes)} on this phone'
        : sizeText(bytes);
    return Tap(
      key: const Key('entries-backup-card'),
      onTap: onBackUp,
      label: 'Back up your entries',
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: t.s20, vertical: t.s16),
        decoration: BoxDecoration(
          color: t.bg,
          borderRadius: BorderRadius.circular(t.rXl),
          border: Border.all(color: t.line, width: t.hairline),
        ),
        child: Row(
          children: [
            Icon(Icons.move_to_inbox_outlined, color: t.ink, size: 24),
            SizedBox(width: t.s16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Back up your entries', style: t.rowTitle),
                  SizedBox(height: t.s2),
                  Text(
                    '$size · ${lastBackupText(lastBackup, now)}',
                    style: t.caption,
                  ),
                ],
              ),
            ),
            SizedBox(width: t.s12),
            Text('Back up', style: t.bodyStrong),
          ],
        ),
      ),
    );
  }
}

class _ListCard extends StatelessWidget {
  const _ListCard({required this.list, required this.onTap});

  final TalkingPointList list;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final dark = list.isDefault;
    final n = list.topics.length;
    return Tap(
      onTap: onTap,
      child: Container(
        width: 150,
        padding: EdgeInsets.all(t.s16),
        decoration: BoxDecoration(
          color: dark ? t.ink : t.surface,
          borderRadius: BorderRadius.circular(t.rXl),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconTile(
              icon: Icons.local_shipping_outlined,
              size: 36,
              fill: dark ? t.inkTile : t.bg,
              dark: dark,
            ),
            const Spacer(),
            Text(
              list.name,
              style: t.bodyStrong.copyWith(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: dark ? t.onInk : t.ink,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '$n',
                    style: t.meta.copyWith(
                      fontWeight: FontWeight.w600,
                      color: dark ? t.onInkMuted : t.muted,
                    ),
                  ),
                  TextSpan(text: n == 1 ? ' topic' : ' topics'),
                ],
              ),
              style: t.small.copyWith(
                fontWeight: FontWeight.w400,
                color: dark ? t.onInkMuted : t.muted,
              ),
            ),
            if (dark)
              Text(
                'Default list',
                style: t.small.copyWith(
                  fontSize: 11,
                  fontWeight: FontWeight.w400,
                  color: t.onInkFaint,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _EntryRow extends StatelessWidget {
  const _EntryRow({
    required this.note,
    required this.now,
    required this.onTap,
    required this.onMenu,
  });

  final NoteSummary note;
  final DateTime now;
  final VoidCallback onTap;
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final when = dayText(note.createdAt, now) == 'Today'
        ? timeOfDay(note.createdAt)
        : dayText(note.createdAt, now);
    return Dismissible(
      key: ValueKey(note.id),
      direction: DismissDirection.endToStart,
      confirmDismiss: (_) async {
        onMenu();
        return false;
      },
      background: Container(
        alignment: Alignment.centerRight,
        padding: EdgeInsets.only(right: t.s24),
        color: t.surface,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.edit_outlined, color: t.ink),
            SizedBox(width: t.s16),
            Icon(Icons.delete_outline, color: t.live),
          ],
        ),
      ),
      child: Tap(
        onTap: onTap,
        onLongPress: onMenu,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: t.gutter),
          child: Container(
            padding: EdgeInsets.symmetric(vertical: t.s12),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: t.line, width: t.hairline)),
            ),
            child: Row(
              children: [
                IconTile(
                  icon: note.kind == NoteKind.visit
                      ? Icons.apartment_outlined
                      : Icons.graphic_eq,
                  size: 48,
                ),
                SizedBox(width: t.s16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        note.title,
                        style: t.rowTitle.copyWith(fontSize: 17),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      SizedBox(height: t.s2),
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              '$when · ${lengthText(note.durationMs)}',
                              style: t.data,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (note.taskCount > 0) ...[
                            SizedBox(width: t.s8),
                            Container(
                              padding: EdgeInsets.symmetric(
                                horizontal: t.s6,
                                vertical: t.s2,
                              ),
                              decoration: BoxDecoration(
                                color: t.surface,
                                borderRadius: BorderRadius.circular(t.rXs),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.playlist_add, size: 14, color: t.ink),
                                  SizedBox(width: t.s2),
                                  Text(
                                    '${note.taskCount} pulled',
                                    style: t.small.copyWith(
                                      fontSize: 11,
                                      color: t.ink,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                if (note.hasList)
                  Text(
                    '${note.covered}/${note.total}',
                    style: t.dataStrong.copyWith(
                      color: note.complete ? t.accent : t.ink,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
