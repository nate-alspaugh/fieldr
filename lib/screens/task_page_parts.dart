import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_services.dart';
import '../app_theme.dart';
import '../design_tokens.dart';
import '../directory.dart';
import '../note_book.dart';
import '../note_models.dart';
import '../people.dart';
import '../task_drafts.dart';
import '../tasks.dart';
import '../widgets/parts.dart';
import '../your_day.dart';
import 'day_parts.dart';
import 'pick_day_sheet.dart';
import 'recording_screen.dart';
import 'transcript_screen.dart';

class TaskPageData {
  const TaskPageData({
    required this.task,
    required this.person,
    required this.business,
    required this.note,
    required this.noteBusiness,
    required this.repName,
    required this.orderTakers,
  });

  final PulledTask task;
  final Person? person;
  final Business? business;
  final NoteDetail? note;
  final Business? noteBusiness;
  final String repName;
  final List<Person> orderTakers;

  static Future<TaskPageData?> load(NoteBook book, int taskId) async {
    final task = await book.tasks.task(taskId);
    if (task == null) return null;
    final directory = book.archive.directory;
    final person = task.personId == null
        ? null
        : await directory.person(task.personId!);
    final businessId = task.businessId ?? person?.businessId;
    final business = businessId == null
        ? null
        : await directory.business(businessId);
    NoteDetail? note;
    for (final id in {...task.sources.map((s) => s.noteId).nonNulls}) {
      final d = await book.detail(id);
      if (d != null &&
          (note == null || d.note.createdAt.isBefore(note.note.createdAt))) {
        note = d;
      }
    }
    final everyone = await directory.people();
    return TaskPageData(
      task: task,
      person: person,
      business: business,
      note: note,
      noteBusiness:
          note == null ? null : await directory.businessOfNote(note.note.id),
      repName: (await book.repName())?.trim().isNotEmpty == true
          ? (await book.repName())!.trim()
          : 'Me',
      orderTakers: [
        for (final p in everyone)
          if (p.teammate && p.takesOrders) p,
      ],
    );
  }

  String get name => person?.name ?? task.person ?? 'Someone';

  String get company => business?.name ?? person?.company ?? '';

  String subtitleFor(Person? p) {
    if (p == null) return task.person == null ? '' : 'Not in your Directory';
    final where = p.teammate
        ? 'your team'
        : (p.businessId == person?.businessId && business != null
              ? business!.name
              : p.company);
    return [
      if (p.role.isNotEmpty) p.role,
      if (where.isNotEmpty) where,
    ].join(' · ');
  }

  String get pickedFrom {
    final n = note;
    if (task.yours || n == null) return 'Added by you';
    if (n.kind == NoteKind.quick) return 'Picked from your quick note';
    final short = n.title.replaceFirst(
      RegExp(r'\s+(visit|note)$', caseSensitive: false),
      '',
    );
    return 'Picked from your $short note';
  }

  List<String> get notePoints => note?.bullets ?? const [];
}

class TaskHeader extends StatelessWidget {
  const TaskHeader({
    super.key,
    required this.name,
    required this.subtitle,
    this.dark = false,
    this.onTap,
  });

  final String name;
  final String subtitle;
  final bool dark;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final row = Row(
      children: [
        Initials(name: name, size: 72, dark: dark),
        SizedBox(width: t.s16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                style: t.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              if (subtitle.isNotEmpty) ...[
                SizedBox(height: t.s2),
                Text(subtitle, style: t.secondary.copyWith(color: t.muted)),
              ],
            ],
          ),
        ),
        if (onTap != null) Icon(Icons.unfold_more, color: t.muted),
      ],
    );
    if (onTap == null) return row;
    return Tap(onTap: onTap, label: 'Change who takes the order', child: row);
  }
}

class KindLine extends StatelessWidget {
  const KindLine({
    super.key,
    required this.kind,
    required this.icon,
    required this.from,
  });

  final String kind;
  final IconData icon;
  final String from;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Row(
      children: [
        Container(
          height: 32,
          padding: EdgeInsets.symmetric(horizontal: t.s12),
          decoration: BoxDecoration(
            color: t.ink,
            borderRadius: BorderRadius.circular(t.rSm),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: t.onInk),
              SizedBox(width: t.s6),
              Text(
                kind.toUpperCase(),
                style: t.microLabel.copyWith(
                  color: t.onInk,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
        SizedBox(width: t.s12),
        Expanded(
          child: Text(
            from,
            style: t.secondary.copyWith(color: t.muted),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

class WhyCard extends StatelessWidget {
  const WhyCard({
    super.key,
    required this.label,
    required this.when,
    required this.late,
    required this.body,
    required this.onMove,
  });

  final String label;
  final String when;
  final bool late;
  final String body;
  final VoidCallback onMove;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Card2(
      padding: EdgeInsets.all(t.s20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: MicroLabelText(label)),
              Tap(
                onTap: onMove,
                label: 'Move · $when',
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: t.s8,
                    vertical: t.s4,
                  ),
                  decoration: BoxDecoration(
                    color: late ? t.liveSoft : t.bg,
                    borderRadius: BorderRadius.circular(t.rSm),
                  ),
                  child: Text(
                    when,
                    style: t.secondary.copyWith(
                      fontWeight: FontWeight.w500,
                      color: late ? t.live : t.ink,
                    ),
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: t.s12),
          Text(body, style: t.body),
        ],
      ),
    );
  }
}

class CheckDayCard extends StatelessWidget {
  const CheckDayCard({super.key, required this.onMove});

  final VoidCallback onMove;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Card2(
      fill: t.liveSoft,
      child: Row(
        children: [
          Icon(Icons.error_outline, color: t.live),
          SizedBox(width: t.s12),
          Expanded(
            child: Text(
              'The day you said didn’t match the calendar, so this is on '
              'today. Move it if it belongs on another day.',
              style: t.caption.copyWith(color: t.live),
            ),
          ),
          SizedBox(width: t.s8),
          TextLink(label: 'Move', color: t.live, onTap: onMove),
        ],
      ),
    );
  }
}

Future<bool> moveTaskDay(BuildContext context, PulledTask task) async {
  final picked = await showPickDay(
    context,
    selected: task.day,
    choose: true,
    bucket: task.bucket,
    at: task.at,
  );
  if (picked == null || !context.mounted) return false;
  final services = Services.of(context);
  await services.book.moveTask(
    task.id!,
    picked.day,
    bucket: picked.bucket,
    at: picked.at,
  );
  if (context.mounted) {
    showToast(context, 'Moved to ${addLabel(picked.day, services.now())}');
  }
  return true;
}

String whenText(PulledTask task, DateTime now) {
  final gap = daysBetween(dayOf(now), task.day);
  if (gap == 0) {
    return task.at == null ? 'Anytime today' : 'Today, ${clockText(task.at!)}';
  }
  final day = shortDay(task.day);
  return gap < 0 ? 'Was due $day' : 'Due $day';
}

bool isLate(PulledTask task, DateTime now) =>
    daysBetween(dayOf(now), task.day) != 0;

class NoteSummaryCard extends StatelessWidget {
  const NoteSummaryCard({super.key, required this.note, required this.now});

  final NoteDetail note;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final at = note.note.createdAt;
    final when = dayText(at, now) == 'Today'
        ? 'Today, ${timeOfDay(at).replaceAll(RegExp(r' [AP]M$'), '')}'
        : '${dayText(at, now)}, ${timeOfDay(at)}';
    final header = note.kind == NoteKind.quick
        ? '${note.repTitle ?? note.aiTitle ?? 'Quick note'} · ${timeOfDay(at)}'
        : '${note.title} · $when';
    return Card2(
      key: const Key('note-summary'),
      padding: EdgeInsets.all(t.s20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.graphic_eq, size: 16, color: t.muted),
              SizedBox(width: t.s6),
              Expanded(
                child: Text(
                  header,
                  style: t.secondary.copyWith(color: t.muted),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          SizedBox(height: t.s12),
          for (final point in note.bullets)
            Padding(
              padding: EdgeInsets.only(bottom: t.s12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: EdgeInsets.only(top: t.s8, right: t.s12),
                    child: Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: t.ink,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                  Expanded(child: Text(point, style: t.body)),
                ],
              ),
            ),
          if (note.bullets.isEmpty)
            Padding(
              padding: EdgeInsets.only(bottom: t.s12),
              child: Text(
                snippet(note.transcript, words: 24),
                style: t.body.copyWith(color: t.muted),
              ),
            ),
          TextLink(
            label: 'Open full note',
            icon: Icons.play_circle_outline,
            onTap: () => Navigator.of(context).push(
              fieldrRoute<void>((_) => TranscriptScreen(noteId: note.note.id)),
            ),
          ),
        ],
      ),
    );
  }
}

class Sparkle extends StatelessWidget {
  const Sparkle({super.key, required this.text, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Row(
      children: [
        Icon(Icons.auto_awesome_outlined, size: 16, color: t.muted),
        SizedBox(width: t.s8),
        Expanded(
          child: Text(text, style: t.secondary.copyWith(color: t.muted)),
        ),
        ?trailing,
      ],
    );
  }
}

class SendAs extends StatelessWidget {
  const SendAs({super.key, required this.channel, required this.onChanged});

  final Channel channel;
  final ValueChanged<Channel> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final email = channel == Channel.email;
    Widget side(Channel c, IconData icon, String label) {
      final on = channel == c;
      return Expanded(
        child: Tap(
          onTap: () {
            if (!on) onChanged(c);
          },
          label: label,
          child: AnimatedContainer(
            duration: motion(context, t.micro),
            height: 46,
            decoration: BoxDecoration(
              color: on ? t.bg : Colors.transparent,
              borderRadius: BorderRadius.circular(t.rMd),
              boxShadow: on ? t.e1 : null,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 20, color: on ? t.ink : t.muted),
                SizedBox(width: t.s8),
                Text(
                  label,
                  style: t.bodyStrong.copyWith(
                    color: on ? t.ink : t.muted,
                    fontWeight: on ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      key: Key('send-as-${email ? 'email' : 'text'}'),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(t.rLg),
      ),
      child: Row(
        children: [
          side(Channel.text, Icons.chat_bubble_outline, 'Text'),
          side(Channel.email, Icons.mail_outline, 'Email'),
        ],
      ),
    );
  }
}

class ToneMenu extends StatelessWidget {
  const ToneMenu({super.key, required this.onPick, required this.busy});

  final ValueChanged<Tone> onPick;
  final Tone? busy;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return PopupMenuButton<Tone>(
      key: const Key('tone-menu'),
      tooltip: 'Change the tone',
      enabled: busy == null,
      position: PopupMenuPosition.under,
      color: t.bg,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(t.rLg)),
      onSelected: onPick,
      itemBuilder: (_) => [
        for (final tone in Tone.values)
          PopupMenuItem(
            value: tone,
            child: Text(tone.label, style: t.body),
          ),
      ],
      child: Container(
        height: 36,
        padding: EdgeInsets.symmetric(horizontal: t.s12),
        decoration: BoxDecoration(
          color: t.surface,
          borderRadius: BorderRadius.circular(t.rFull),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.auto_awesome_outlined, size: 16, color: t.ink),
            SizedBox(width: t.s6),
            Text(
              busy == null ? 'Tone' : '${busy!.label}…',
              style: t.secondary.copyWith(
                fontWeight: FontWeight.w500,
                color: t.ink,
              ),
            ),
            if (busy == null) ...[
              SizedBox(width: t.s2),
              Icon(Icons.expand_more, size: 16, color: t.ink),
            ],
          ],
        ),
      ),
    );
  }
}

class DraftBox extends StatefulWidget {
  const DraftBox({
    super.key,
    required this.session,
    required this.showTapToEdit,
    required this.emptyHint,
    required this.channel,
  });

  final DraftSession session;
  final bool showTapToEdit;
  final String emptyHint;
  final Channel channel;

  @override
  State<DraftBox> createState() => DraftBoxState();
}

class DraftBoxState extends State<DraftBox> {
  final TextEditingController _subject = TextEditingController();
  final TextEditingController _body = TextEditingController();
  final FocusNode _bodyFocus = FocusNode();
  final FocusNode _subjectFocus = FocusNode();

  DraftSession get _session => widget.session;

  @override
  void initState() {
    super.initState();
    _session.addListener(_changed);
    _bodyFocus.addListener(_blur);
    _subjectFocus.addListener(_blur);
    _sync();
  }

  @override
  void dispose() {
    _session.removeListener(_changed);
    _subject.dispose();
    _body.dispose();
    _bodyFocus.dispose();
    _subjectFocus.dispose();
    super.dispose();
  }

  void _sync() {
    final d = _session.draft;
    if (_session.writing) {
      _bodyFocus.unfocus();
      _subjectFocus.unfocus();
    } else if (_bodyFocus.hasFocus || _subjectFocus.hasFocus) {
      return;
    }
    final subject = d?.subject ?? '';
    final body = d?.body ?? '';
    if (_subject.text != subject) _subject.text = subject;
    if (_body.text != body) _body.text = body;
  }

  void _changed() {
    _sync();
    if (mounted) setState(() {});
  }

  void _blur() {
    if (_session.writing) return;
    if (_bodyFocus.hasFocus || _subjectFocus.hasFocus) return;
    commit();
  }

  void commit() {
    final d = _session.draft;
    if (d != null && d.subject == _subject.text && d.body == _body.text) return;
    if (d == null && _body.text.trim().isEmpty) return;
    _session.edit(
      TaskDraft(
        channel: widget.channel,
        subject: _subject.text,
        body: _body.text,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final writing = _session.writing;
    final email = widget.channel == Channel.email;
    final plain = InputDecoration(
      isDense: true,
      filled: false,
      border: InputBorder.none,
      contentPadding: EdgeInsets.zero,
      hintStyle: t.body.copyWith(color: t.faint),
    );
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(t.s20),
      decoration: BoxDecoration(
        color: t.bg,
        borderRadius: BorderRadius.circular(t.rXl),
        border: Border.all(color: t.line, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (email) ...[
            Text('Subject', style: t.caption.copyWith(color: t.muted)),
            SizedBox(height: t.s2),
            TextField(
              key: const Key('draft-subject'),
              controller: _subject,
              focusNode: _subjectFocus,
              readOnly: writing,
              style: t.bodyStrong,
              maxLines: null,
              decoration: plain.copyWith(hintText: 'Add a subject'),
              onSubmitted: (_) => commit(),
            ),
            SizedBox(height: t.s12),
            Divider(height: 1, color: t.line),
            SizedBox(height: t.s16),
          ],
          TextField(
            key: const Key('draft-body'),
            controller: _body,
            focusNode: _bodyFocus,
            readOnly: writing,
            style: t.body.copyWith(height: 1.45),
            maxLines: null,
            minLines: 2,
            keyboardType: TextInputType.multiline,
            textCapitalization: TextCapitalization.sentences,
            decoration: plain.copyWith(
              hintText: switch (_session.state) {
                DraftState.writing => 'Writing…',
                DraftState.unavailable => widget.emptyHint,
                DraftState.failed =>
                  'The draft didn’t come out. Write it here.',
                DraftState.ready => 'Write your message',
              },
            ),
          ),
          if (writing) ...[
            SizedBox(height: t.s12),
            Row(
              key: const Key('draft-writing'),
              children: [
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: t.muted,
                  ),
                ),
                SizedBox(width: t.s8),
                Text(
                  _session.tone == null
                      ? 'Writing your draft…'
                      : 'Making it ${_session.tone!.label.toLowerCase()}…',
                  style: t.caption.copyWith(color: t.muted),
                ),
              ],
            ),
          ] else if (widget.showTapToEdit && _session.draft != null) ...[
            SizedBox(height: t.s12),
            Row(
              children: [
                Icon(Icons.edit_outlined, size: 16, color: t.muted),
                SizedBox(width: t.s6),
                Text('Tap to edit', style: t.caption.copyWith(color: t.muted)),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class ReturnPrompt extends StatelessWidget {
  const ReturnPrompt({
    super.key,
    required this.question,
    required this.yes,
    required this.onYes,
    required this.onNotYet,
  });

  final String question;
  final String yes;
  final VoidCallback onYes;
  final VoidCallback onNotYet;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Card2(
      key: const Key('return-prompt'),
      fill: t.ink,
      padding: EdgeInsets.all(t.s16),
      child: Row(
        children: [
          Expanded(
            child: Text(question, style: t.bodyStrong.copyWith(color: t.onInk)),
          ),
          Tap(
            onTap: onNotYet,
            label: 'Not yet',
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: t.s12, vertical: t.s8),
              child: Text(
                'Not yet',
                style: t.bodyStrong.copyWith(color: t.onInkMuted),
              ),
            ),
          ),
          SizedBox(width: t.s4),
          Tap(
            onTap: onYes,
            label: yes,
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: t.s16, vertical: t.s8),
              decoration: BoxDecoration(
                color: t.bg,
                borderRadius: BorderRadius.circular(t.rFull),
              ),
              child: Text(yes, style: t.bodyStrong),
            ),
          ),
        ],
      ),
    );
  }
}

class DoneTick extends StatelessWidget {
  const DoneTick({super.key, required this.done, required this.onTap});

  final bool done;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return RoundIconButton(
      key: const Key('done-tick'),
      icon: done ? Icons.check_circle : Icons.check_circle_outline,
      color: done ? t.accent : t.ink,
      label: done ? 'Mark not done' : 'Mark done',
      onTap: onTap,
    );
  }
}

class TaskBottomBar extends StatelessWidget {
  const TaskBottomBar({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: t.line)),
        color: t.bg,
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(t.gutter, t.s16, t.gutter, t.s16),
        child: Column(mainAxisSize: MainAxisSize.min, children: children),
      ),
    );
  }
}

Future<void> copyDraft(BuildContext context, TaskDraft? draft) async {
  if (draft == null || draft.body.trim().isEmpty) {
    showToast(context, 'Nothing to copy yet.');
    return;
  }
  final text = draft.channel == Channel.email && draft.subject.isNotEmpty
      ? '${draft.subject}\n\n${draft.body}'
      : draft.body;
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) showToast(context, 'Draft copied');
}

Future<void> startQuickNote(BuildContext context) async {
  final services = Services.of(context);
  final access = await services.askMic();
  if (!context.mounted) return;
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
      (_) => const RecordingScreen(list: null),
      fullscreen: true,
    ),
  );
}

class StartNoteButton extends StatelessWidget {
  const StartNoteButton({super.key});

  @override
  Widget build(BuildContext context) => GreyButton(
    label: 'Start a note',
    icon: Icons.mic_none,
    onTap: () => startQuickNote(context),
  );
}
