import 'package:flutter/material.dart';

import '../app_services.dart';
import '../design_tokens.dart';
import '../hand_off.dart';
import '../task_drafts.dart';
import '../tasks.dart';
import '../widgets/parts.dart';
import 'task_page_parts.dart';

class MessageTaskPage extends StatefulWidget {
  const MessageTaskPage({super.key, required this.taskId});

  final int taskId;

  @override
  State<MessageTaskPage> createState() => _MessageTaskPageState();
}

class _MessageTaskPageState extends State<MessageTaskPage> {
  TaskPageData? _data;
  DraftSession? _session;
  Channel _channel = Channel.text;
  bool _switched = false;
  bool _loaded = false;
  final GlobalKey<DraftBoxState> _draftKey = GlobalKey();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    _open();
  }

  @override
  void dispose() {
    _session?.dispose();
    super.dispose();
  }

  bool get _hasPhone => (_data?.person?.phone ?? '').trim().isNotEmpty;

  bool get _hasEmail => (_data?.person?.email ?? '').trim().isNotEmpty;

  Future<void> _open() async {
    final services = Services.of(context);
    final data = await TaskPageData.load(services.book, widget.taskId);
    if (!mounted || data == null) return;
    final task = data.task;
    var channel = task.draft?.channel ?? task.channel ?? Channel.text;
    final person = data.person;
    final switched =
        channel == Channel.text &&
        person != null &&
        person.phone.trim().isEmpty &&
        person.email.trim().isNotEmpty;
    if (switched) channel = Channel.email;
    final kept = task.draft?.channel == channel ? task.draft : null;
    final session = DraftSession(
      writer: services.drafts,
      kept: kept,
      save: (d) => services.book.saveDraft(task.id!, d),
    );
    setState(() {
      _data = data;
      _channel = channel;
      _switched = switched || task.channelWhy.contains('no phone number');
      _session = session;
    });
    if (kept == null) await _write();
  }

  DraftFacts _facts() {
    final data = _data!;
    return DraftFacts(
      task: data.task,
      to: data.person,
      repName: data.repName,
      today: Services.of(context).now(),
      notePoints: data.notePoints,
    );
  }

  Future<void> _write() async {
    final channel = _channel;
    await _session!.write(
      prompt: DraftPrompts.message(_facts(), channel),
      maxTokens: DraftPrompts.messageTokens,
      parse: (raw) => DraftReplies.message(raw, channel),
    );
  }

  Future<void> _tone(Tone tone) async {
    _commitEdits();
    final draft = _session!.draft;
    if (draft == null || draft.body.trim().isEmpty) {
      showToast(context, 'Write a draft first.');
      return;
    }
    await _session!.write(
      prompt: DraftPrompts.rewrite(draft, tone),
      maxTokens: DraftPrompts.messageTokens,
      parse: (raw) => DraftReplies.message(raw, draft.channel),
      tone: tone,
    );
  }

  Future<void> _sendAs(Channel next) async {
    if (next == Channel.text && !_hasPhone && _hasEmail) {
      showToast(context, 'No number for ${_data!.name}, so it stays email.');
      return;
    }
    setState(() {
      _channel = next;
      _switched = false;
    });
    await _write();
  }

  void _commitEdits() => _draftKey.currentState?.commit();

  Future<void> _handOff() async {
    _commitEdits();
    final services = Services.of(context);
    final data = _data!;
    final draft = _session!.draft ?? TaskDraft(channel: _channel, body: '');
    final uri = HandOff.forDraft(
      draft.copyWith(channel: _channel),
      phone: data.person?.phone ?? '',
      email: data.person?.email ?? '',
    );
    final opened = await services.openUri(uri);
    if (!mounted) return;
    if (!opened) {
      await copyDraft(context, draft);
      if (mounted) {
        showToast(
          context,
          _channel == Channel.email
              ? 'No mail app opened. The draft is copied.'
              : 'Messages didn’t open. The draft is copied.',
        );
      }
      return;
    }
    await services.book.handedOff(data.task.id!, services.now());
    await _reload();
  }

  Future<void> _reload() async {
    final data = await TaskPageData.load(
      Services.of(context).book,
      widget.taskId,
    );
    if (mounted && data != null) setState(() => _data = data);
  }

  Future<void> _sent() async {
    await Services.of(context).book.finishTask(widget.taskId, DoneHow.sent);
    if (mounted) Navigator.of(context).maybePop();
  }

  Future<void> _notYet() async {
    await Services.of(context).book.notSentYet(widget.taskId);
    await _reload();
  }

  Future<void> _move() async {
    if (await moveTaskDay(context, _data!.task)) await _reload();
  }

  Future<void> _toggleDone() async {
    final book = Services.of(context).book;
    final task = _data!.task;
    if (task.done) {
      await book.reopenTask(task.id!);
      await _reload();
      return;
    }
    await book.tickTask(task.id!);
    if (mounted) Navigator.of(context).maybePop();
  }

  String? _sparkle() {
    final data = _data!;
    if (_switched && _channel == Channel.email) {
      return 'No number for ${data.person?.name.split(' ').first ?? data.name}, '
          'switched to email.';
    }
    if (_channel == Channel.text && !_hasPhone && !_hasEmail) {
      return data.person == null && data.task.person == null
          ? 'No one was named. Pick who in Messages.'
          : 'No number for ${data.name}. Pick them in Messages.';
    }
    final why = data.task.channelWhy.trim();
    if (why.isEmpty || data.task.channel != _channel) return null;
    final picked = _channel == Channel.email ? 'Email' : 'Text';
    final reason = RegExp(r'^(for|to)\b', caseSensitive: false).hasMatch(why)
        ? why
        : 'because $why';
    return '$picked picked $reason${why.endsWith('.') ? '' : '.'}';
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final data = _data;
    final session = _session;
    return Scaffold(
      body: SafeArea(
        child: data == null || session == null
            ? const LoadingState()
            : Column(
                children: [
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: t.gutter),
                    child: TopBar(
                      leading: RoundIconButton(
                        icon: Icons.chevron_left,
                        label: 'Back',
                        onTap: () => Navigator.of(context).maybePop(),
                      ),
                      title: 'Message',
                      trailing: DoneTick(
                        done: data.task.done,
                        onTap: _toggleDone,
                      ),
                    ),
                  ),
                  Expanded(child: _body(t, data, session)),
                  _bottom(t, data, session),
                ],
              ),
      ),
    );
  }

  Widget _body(Tokens t, TaskPageData data, DraftSession session) {
    final now = Services.of(context).now();
    final task = data.task;
    final sparkle = _sparkle();
    return ListView(
      padding: EdgeInsets.fromLTRB(t.gutter, t.s16, t.gutter, t.s24),
      children: [
        TaskHeader(name: data.name, subtitle: data.subtitleFor(data.person)),
        SizedBox(height: t.s24),
        KindLine(
          kind: 'Message',
          icon: Icons.chat_bubble_outline,
          from: data.pickedFrom,
        ),
        if (task.checkThis) ...[
          SizedBox(height: t.s16),
          CheckDayCard(onMove: _move),
        ],
        SizedBox(height: t.s24),
        WhyCard(
          label: 'Why this message',
          when: whenText(task, now),
          late: isLate(task, now),
          body: task.why.trim().isEmpty ? task.what : task.why,
          onMove: _move,
        ),
        if (!task.yours && data.note != null) ...[
          SizedBox(height: t.s24),
          NoteSummaryCard(note: data.note!, now: now),
        ],
        SizedBox(height: t.s24),
        Text('Send as', style: t.secondary.copyWith(color: t.muted)),
        SizedBox(height: t.s8),
        SendAs(channel: _channel, onChanged: _sendAs),
        if (sparkle != null) ...[
          SizedBox(height: t.s12),
          Sparkle(key: const Key('channel-why'), text: sparkle),
        ],
        SizedBox(height: t.s24),
        Row(
          children: [
            Expanded(child: Text('Your draft', style: t.sectionTitle)),
            ToneMenu(onPick: _tone, busy: session.tone),
          ],
        ),
        SizedBox(height: t.s12),
        ListenableBuilder(
          listenable: session,
          builder: (context, _) => DraftBox(
            key: _draftKey,
            session: session,
            showTapToEdit: true,
            emptyHint:
                'The AI is still getting ready. Write your message here.',
            channel: _channel,
          ),
        ),
        SizedBox(height: t.s24),
        const StartNoteButton(),
      ],
    );
  }

  Widget _bottom(Tokens t, TaskPageData data, DraftSession session) {
    final email = _channel == Channel.email;
    final task = data.task;
    return TaskBottomBar(
      children: [
        if (task.handedOffAt != null && !task.done) ...[
          ReturnPrompt(
            question: 'Sent?',
            yes: 'Sent',
            onYes: _sent,
            onNotYet: _notYet,
          ),
          SizedBox(height: t.s12),
        ],
        Row(
          children: [
            SizedBox(
              width: 120,
              child: GreyButton(
                label: 'Copy',
                icon: Icons.copy_outlined,
                onTap: () {
                  _commitEdits();
                  copyDraft(context, session.draft);
                },
              ),
            ),
            SizedBox(width: t.s12),
            Expanded(
              child: ListenableBuilder(
                listenable: session,
                builder: (context, _) => BlackButton(
                  label: email ? 'Open in Mail' : 'Open Messages',
                  icon: email ? Icons.mail_outline : Icons.chat_bubble_outline,
                  onTap: session.writing ? null : _handOff,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
