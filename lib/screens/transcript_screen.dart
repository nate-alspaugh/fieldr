import 'package:flutter/material.dart';

import '../app_services.dart';
import '../coverage_engine.dart';
import '../design_tokens.dart';
import '../note_models.dart';
import '../transcript_edits.dart';
import '../widgets/parts.dart';

List<(int, int)> proofRanges(String line, Iterable<String> quotes) {
  final ranges = <(int, int)>[];
  for (final quote in quotes) {
    final exact = Quotes.verbatimFrom(quote, line);
    if (exact == null) continue;
    final at = line.indexOf(exact);
    if (at >= 0) ranges.add((at, at + exact.length));
  }
  ranges.sort((a, b) => a.$1.compareTo(b.$1));
  final merged = <(int, int)>[];
  for (final r in ranges) {
    if (merged.isNotEmpty && r.$1 <= merged.last.$2) {
      final last = merged.removeLast();
      merged.add((last.$1, r.$2 > last.$2 ? r.$2 : last.$2));
    } else {
      merged.add(r);
    }
  }
  return merged;
}

class TranscriptScreen extends StatefulWidget {
  const TranscriptScreen({super.key, required this.noteId});

  final String noteId;

  @override
  State<TranscriptScreen> createState() => _TranscriptScreenState();
}

class _TranscriptScreenState extends State<TranscriptScreen> {
  AppServices? _services;
  List<TranscriptLine>? _lines;
  NoteDetail? _detail;
  bool _editing = false;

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
    _services?.playback.stop();
    super.dispose();
  }

  Future<void> _load() async {
    final book = _services!.book;
    final lines = await book.lines(widget.noteId);
    final detail = await book.detail(widget.noteId);
    if (!mounted) return;
    setState(() {
      _lines = lines;
      _detail = detail;
    });
  }

  String _pathOf(TranscriptLine line) =>
      _services!.book.archive.fileOf(widget.noteId, line.source).path;

  Future<void> _play(TranscriptLine line) => _services!.playback.playFrom(
        _pathOf(line),
        Duration(milliseconds: line.startMs),
      );

  Future<void> _edit(TranscriptLine line) async {
    final services = _services!;
    final text = await askText(
      context,
      title: 'Fix this line',
      initial: line.text,
      maxLines: 4,
    );
    if (text == null || text.trim().isEmpty || text.trim() == line.text) {
      return;
    }
    final outcome = await TranscriptEditor(
      book: services.book,
      engine: services.engine,
      engineReady: () => services.readiness.isReady,
    ).edit(widget.noteId, line, text);
    if (!mounted) return;
    final changed = outcome.topicsChanged + outcome.itemsChanged;
    showToast(
      context,
      changed == 0
          ? 'Line updated.'
          : 'Line updated. $changed matching '
              '${changed == 1 ? 'item' : 'items'} changed.',
    );
  }

  List<String> get _quotes {
    final detail = _detail;
    if (detail == null) return const [];
    return [
      for (final t in detail.topics)
        if (t.isCovered && t.quote != null) t.quote!,
      for (final p in detail.livePulled)
        if (p.quote != null) p.quote!,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final lines = _lines;
    final playback = _services!.playback;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: t.gutter),
              child: TopBar(
                leading: RoundIconButton(
                  icon: Icons.chevron_left,
                  label: 'Back',
                  onTap: () => Navigator.of(context).maybePop(),
                ),
                title: 'Transcript',
                trailing: RoundIconButton(
                  icon: _editing ? Icons.check : Icons.edit_outlined,
                  label: _editing ? 'Done editing' : 'Edit lines',
                  fill: _editing ? t.ink : null,
                  color: _editing ? t.onInk : null,
                  onTap: () => setState(() => _editing = !_editing),
                ),
              ),
            ),
            Expanded(
              child: lines == null
                  ? const LoadingState()
                  : ListenableBuilder(
                      listenable: playback,
                      builder: (context, _) => ListView(
                        padding: EdgeInsets.fromLTRB(
                          t.gutter,
                          t.s8,
                          t.gutter,
                          t.s48,
                        ),
                        children: [
                          if (_detail != null) ...[
                            Text(_detail!.title, style: t.title),
                            SizedBox(height: t.s4),
                            Text(
                              _editing
                                  ? 'Tap a line to fix a word we misheard.'
                                  : 'Tap a line to play from there. '
                                      'Highlighted words are the proof for a '
                                      'topic or task.',
                              style: t.caption,
                            ),
                            SizedBox(height: t.s16),
                          ],
                          if (lines.isEmpty)
                            const EmptyState(
                              icon: Icons.notes_outlined,
                              title: 'No transcript',
                              body: 'Nothing was heard in this recording.',
                            ),
                          for (final line in lines)
                            _LineRow(
                              line: line,
                              ranges: proofRanges(line.text, _quotes),
                              editing: _editing,
                              playing: playback.playing &&
                                  playback.path == _pathOf(line) &&
                                  _isCurrent(line, lines, playback.position),
                              onTap: () =>
                                  _editing ? _edit(line) : _play(line),
                            ),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  bool _isCurrent(
    TranscriptLine line,
    List<TranscriptLine> lines,
    Duration position,
  ) {
    final ms = position.inMilliseconds;
    final same = [
      for (final l in lines)
        if (l.source == line.source) l,
    ];
    final i = same.indexOf(line);
    final next = i + 1 < same.length ? same[i + 1].startMs : 1 << 31;
    return ms >= line.startMs && ms < next;
  }
}

class _LineRow extends StatelessWidget {
  const _LineRow({
    required this.line,
    required this.ranges,
    required this.editing,
    required this.playing,
    required this.onTap,
  });

  final TranscriptLine line;
  final List<(int, int)> ranges;
  final bool editing;
  final bool playing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final spans = <TextSpan>[];
    var at = 0;
    for (final (start, end) in ranges) {
      if (start > at) spans.add(TextSpan(text: line.text.substring(at, start)));
      spans.add(
        TextSpan(
          text: line.text.substring(start, end),
          style: TextStyle(
            backgroundColor: t.accentSoft,
            color: t.accent,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
      at = end;
    }
    if (at < line.text.length) spans.add(TextSpan(text: line.text.substring(at)));
    return Tap(
      onTap: onTap,
      label: editing ? 'Fix line ${clockMs(line.startMs)}' : 'Play from ${clockMs(line.startMs)}',
      child: AnimatedContainer(
        duration: motion(context, t.micro),
        margin: EdgeInsets.only(bottom: t.s4),
        padding: EdgeInsets.symmetric(horizontal: t.s12, vertical: t.s12),
        decoration: BoxDecoration(
          color: playing ? t.surface : Colors.transparent,
          borderRadius: BorderRadius.circular(t.rMd),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 48,
              child: Text(
                clockMs(line.startMs),
                style: t.meta.copyWith(color: playing ? t.ink : t.muted),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text.rich(TextSpan(children: spans), style: t.body),
                  if (line.edited)
                    Text('Edited · heard “${line.heard}”', style: t.caption),
                ],
              ),
            ),
            if (editing) ...[
              SizedBox(width: t.s8),
              Icon(Icons.edit_outlined, size: 18, color: t.muted),
            ],
          ],
        ),
      ),
    );
  }
}
