import 'package:flutter/material.dart';

import '../app_services.dart';
import '../design_tokens.dart';
import '../diag_log.dart';
import '../note_models.dart';
import '../recording_control.dart';
import '../recording_session.dart';
import '../widgets/parts.dart';

Future<void> showFollowUpSheet(
  BuildContext context, {
  required NoteDetail detail,
}) async {
  final services = Services.of(context);
  final access = await services.askMic();
  if (!context.mounted) return;
  if (access != MicAccess.granted) {
    showToast(context, 'fieldr needs the microphone to record.');
    return;
  }
  if (!services.readiness.isReady) {
    showToast(context, 'Getting ready… ${services.readiness.percent}%');
    return;
  }
  final lists = await services.book.lists();
  final list = lists.where((l) => l.id == detail.listId).firstOrNull;
  final positions = <String, int>{};
  final topics = <Topic>[];
  for (final (i, result) in detail.topics.indexed) {
    if (result.isCovered) continue;
    final id = result.topicId ?? 'position-$i';
    positions[id] = i;
    topics.add(
      list?.topics.where((t) => t.id == result.topicId).firstOrNull ??
          Topic(id: id, name: result.name, meaning: result.name),
    );
  }
  if (!context.mounted) return;
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    isDismissible: false,
    enableDrag: false,
    backgroundColor: Colors.transparent,
    barrierColor: Tokens.of(context).scrim,
    builder: (c) => SheetFrame(
      child: _FollowUp(
        services: services,
        list: TalkingPointList(
          id: detail.listId ?? 'follow-up',
          name: detail.listName ?? 'Follow-up',
          isDefault: false,
          topics: topics,
        ),
        target: FollowUpTarget(noteId: detail.note.id, positions: positions),
      ),
    ),
  );
  if (saved == true && context.mounted) {
    showToast(context, 'Follow-up added to this note.');
  }
}

class _FollowUp extends StatefulWidget {
  const _FollowUp({
    required this.services,
    required this.list,
    required this.target,
  });

  final AppServices services;
  final TalkingPointList list;
  final FollowUpTarget target;

  @override
  State<_FollowUp> createState() => _FollowUpState();
}

class _FollowUpState extends State<_FollowUp> {
  late final RecordingControl _control = RecordingControl(onStopTapped: _done);
  late final RecordingSession _session = RecordingSession(
    speech: widget.services.speech,
    engine: widget.services.engine,
    book: widget.services.book,
    list: widget.list,
    readPulled: widget.services.readPulled,
    followUp: widget.target,
    control: _control,
    now: widget.services.now,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _session.start());
  }

  @override
  void dispose() {
    if (_session.isOpen) _session.discard();
    _session.dispose();
    _control.dispose();
    super.dispose();
  }

  Future<void> _cancel() async {
    if (!_session.isOpen) return;
    await _session.discard();
    if (mounted) Navigator.of(context).pop(false);
  }

  Future<void> _done() async {
    if (!_session.isOpen) return;
    var added = false;
    try {
      added = await _session.finish() != null;
    } catch (e) {
      DiagLog.line('FNFOLLOWUP finish failed: $e');
      if (mounted) {
        showToast(
          context,
          _session.savedNoteId == null
              ? 'The follow-up couldn’t be saved.'
              : 'Saved the follow-up, but couldn’t finish adding it.',
        );
      }
    }
    if (mounted) Navigator.of(context).pop(added);
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final session = _session;
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        final finishing = session.phase == RecordingPhase.finishing;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: t.live,
                    shape: BoxShape.circle,
                  ),
                ),
                SizedBox(width: t.s8),
                Expanded(
                  child: Text('Recording a follow-up', style: t.bodyStrong),
                ),
                Text(timerText(session.elapsed), style: t.timer),
                SizedBox(width: t.s12),
                RoundIconButton(
                  icon: Icons.close,
                  label: 'Cancel follow-up',
                  onTap: finishing ? null : _cancel,
                ),
              ],
            ),
            SizedBox(height: t.s16),
            const MicroLabelText('Listening for'),
            SizedBox(height: t.s8),
            for (final topic in session.visibleTopics)
              TopicRow(
                name: topic.topic.name,
                mark: topic.covered ? TopicMark.covered : TopicMark.pending,
                line: topic.covered && topic.quote != null
                    ? '“${snippet(topic.quote!)}”'
                    : 'Not mentioned yet',
              ),
            SizedBox(height: t.s12),
            Card2(
              child: Text(
                session.currentLine.isEmpty
                    ? 'Start talking. We’re listening.'
                    : session.currentLine,
                style: t.listening.copyWith(
                  color: session.currentLine.isEmpty ? t.muted : t.ink,
                ),
              ),
            ),
            SizedBox(height: t.s20),
            BlackButton(
              label: 'Add to this note',
              icon: Icons.check,
              busy: finishing,
              onTap: _done,
            ),
          ],
        );
      },
    );
  }
}
