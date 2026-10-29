import 'package:flutter/material.dart';

import '../app_services.dart';
import '../app_theme.dart';
import '../design_tokens.dart';
import '../model_readiness.dart';
import '../note_book.dart';
import '../note_models.dart';
import '../widgets/parts.dart';
import 'recording_screen.dart';

class NewNoteScreen extends StatefulWidget {
  const NewNoteScreen({super.key, required this.onEditLists});

  final VoidCallback onEditLists;

  @override
  State<NewNoteScreen> createState() => _NewNoteScreenState();
}

class _NewNoteScreenState extends State<NewNoteScreen> {
  List<TalkingPointList>? _lists;
  String? _picked;
  bool _pickedNone = false;
  AppServices? _services;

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
    super.dispose();
  }

  Future<void> _load() async {
    final lists = await _services!.book.lists();
    if (!mounted) return;
    setState(() {
      _lists = lists;
      if (_picked != null && !lists.any((l) => l.id == _picked)) {
        _picked = null;
      }
    });
  }

  TalkingPointList? get _chosen {
    final lists = _lists ?? const [];
    if (_pickedNone) return null;
    return lists.where((l) => l.id == _picked).firstOrNull ??
        lists.where((l) => l.isDefault).firstOrNull ??
        lists.firstOrNull;
  }

  Future<void> _record() async {
    final services = Services.of(context);
    final access = await services.askMic();
    if (!mounted) return;
    if (access != MicAccess.granted) {
      showToast(
        context,
        access == MicAccess.blocked
            ? 'Turn on the microphone for fieldr in Settings to record.'
            : 'fieldr needs the microphone to record.',
      );
      return;
    }
    await Navigator.of(context).push(
      fieldrRoute<void>(
        (_) => RecordingScreen(list: _chosen),
        fullscreen: true,
      ),
    );
    if (mounted) {
      setState(() {
        _picked = null;
        _pickedNone = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final lists = _lists;
    final chosen = _chosen;
    return SafeArea(
      child: lists == null
          ? const LoadingState()
          : ListView(
              padding: EdgeInsets.fromLTRB(t.gutter, t.s32, t.gutter, 120),
              children: [
                Text('Raw note', style: t.caption.copyWith(fontWeight: FontWeight.w500)),
                SizedBox(height: t.s4),
                Text('New note', style: t.display.copyWith(fontSize: 40)),
                SizedBox(height: t.s24),
                Card2(
                  fill: t.accentSoft,
                  child: Row(
                    children: [
                      Icon(Icons.auto_awesome_outlined, color: t.accent),
                      SizedBox(width: t.s12),
                      Expanded(
                        child: Text(
                          'No need to pick a company. We’ll catch the company '
                          'and who you’re with from what you say.',
                          style: t.caption.copyWith(
                            color: t.accent,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: t.s24),
                const MicroLabelText('Which talking points?'),
                SizedBox(height: t.s12),
                for (final list in lists) ...[
                  _ListOption(
                    icon: Icons.local_shipping_outlined,
                    title: list.name,
                    line: _topicsLine(list),
                    isDefault: list.isDefault,
                    selected: chosen?.id == list.id,
                    onTap: () => setState(() {
                      _picked = list.id;
                      _pickedNone = false;
                    }),
                  ),
                  SizedBox(height: t.s12),
                ],
                _ListOption(
                  icon: Icons.graphic_eq,
                  title: 'No list',
                  line: 'Just talk. We’ll still pull out tasks.',
                  selected: chosen == null,
                  onTap: () => setState(() => _pickedNone = true),
                ),
                SizedBox(height: t.s8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextLink(
                    label: 'Edit talking point lists',
                    icon: Icons.edit_outlined,
                    color: t.muted,
                    onTap: widget.onEditLists,
                  ),
                ),
                SizedBox(height: t.s32),
                ListenableBuilder(
                  listenable: Services.of(context).readiness,
                  builder: (context, _) => _RecordButton(
                    readiness: Services.of(context).readiness,
                    listName: chosen?.name,
                    onRecord: _record,
                  ),
                ),
              ],
            ),
    );
  }

  String _topicsLine(TalkingPointList list) {
    final n = list.topics.length;
    return '$n ${n == 1 ? 'topic' : 'topics'}';
  }
}

class _ListOption extends StatelessWidget {
  const _ListOption({
    required this.icon,
    required this.title,
    required this.line,
    required this.selected,
    required this.onTap,
    this.isDefault = false,
  });

  final IconData icon;
  final String title;
  final String line;
  final bool selected;
  final bool isDefault;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Semantics(
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: Tap(
        onTap: onTap,
        label: title,
        child: AnimatedContainer(
          duration: motion(context, t.micro),
          padding: EdgeInsets.all(t.s16),
          decoration: BoxDecoration(
            color: selected ? t.bg : t.surface,
            borderRadius: BorderRadius.circular(t.rXl),
            border: Border.all(
              color: selected ? t.ink : t.surface,
              width: 2,
            ),
          ),
          child: Row(
            children: [
              IconTile(icon: icon, dark: selected, fill: selected ? null : t.bg),
              SizedBox(width: t.s16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            style: t.rowTitle.copyWith(fontWeight: FontWeight.w600),
                          ),
                        ),
                        if (isDefault) ...[
                          SizedBox(width: t.s8),
                          Text('DEFAULT', style: t.tag.copyWith(color: t.accent)),
                        ],
                      ],
                    ),
                    Text(line, style: t.caption),
                  ],
                ),
              ),
              SizedBox(width: t.s12),
              _Radio(selected: selected),
            ],
          ),
        ),
      ),
    );
  }
}

class _Radio extends StatelessWidget {
  const _Radio({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? t.ink : Colors.transparent,
        border: selected ? null : Border.all(color: t.faint, width: 1.5),
      ),
      child: selected
          ? Center(
              child: Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(color: t.bg, shape: BoxShape.circle),
              ),
            )
          : null,
    );
  }
}

class _RecordButton extends StatelessWidget {
  const _RecordButton({
    required this.readiness,
    required this.listName,
    required this.onRecord,
  });

  final ModelReadiness readiness;
  final String? listName;
  final VoidCallback onRecord;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final ready = readiness.isReady;
    final caption = switch (readiness.state) {
      Readiness.ready => listName == null
          ? 'Tap to start · No list'
          : 'Tap to start · $listName loaded',
      Readiness.downloading => 'Getting ready… ${readiness.percent}%',
      Readiness.notStarted => 'The AI isn’t downloaded yet.',
      Readiness.failed => 'The download stopped.',
    };
    return Column(
      children: [
        SizedBox(
          width: 112,
          height: 112,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: 112,
                height: 112,
                decoration: BoxDecoration(
                  color: t.surface,
                  shape: BoxShape.circle,
                ),
              ),
              if (readiness.state == Readiness.downloading)
                SizedBox(
                  width: 112,
                  height: 112,
                  child: CircularProgressIndicator(
                    value: readiness.percent / 100,
                    strokeWidth: 4,
                    color: t.ink,
                    backgroundColor: t.surface,
                  ),
                ),
              Tap(
                onTap: ready ? onRecord : null,
                label: 'Start recording',
                child: Container(
                  width: 88,
                  height: 88,
                  decoration: BoxDecoration(
                    color: t.ink,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.mic_none, size: 36, color: t.onInk),
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: t.s16),
        Text(
          caption,
          key: const Key('record-caption'),
          style: t.secondary,
          textAlign: TextAlign.center,
        ),
        if (readiness.state == Readiness.notStarted) ...[
          SizedBox(height: t.s12),
          GreyButton(
            label: 'Download now',
            icon: Icons.download_outlined,
            onTap: () {
              Services.of(context).book.setDownloadChoice(DownloadChoice.now);
              readiness.start();
            },
          ),
        ],
        if (readiness.state == Readiness.failed) ...[
          SizedBox(height: t.s12),
          ErrorState(
            message: 'Check your connection, then try again.',
            onRetry: readiness.retry,
          ),
        ],
      ],
    );
  }
}
