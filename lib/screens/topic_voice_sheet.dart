import 'package:flutter/material.dart';

import '../app_services.dart';
import '../design_tokens.dart';
import '../note_models.dart';
import '../topic_voice.dart';
import '../widgets/parts.dart';
import 'list_editor_screen.dart';

class VoiceTopic {
  const VoiceTopic({required this.name, required this.meaning, this.scope});

  final String name;
  final String meaning;
  final TopicScope? scope;
}

Future<VoiceTopic?> showTopicVoiceSheet(BuildContext context) async {
  final services = Services.of(context);
  final access = await services.askMic();
  if (!context.mounted) return null;
  if (access != MicAccess.granted) {
    showToast(context, 'fieldr needs the microphone to hear a topic.');
    return null;
  }
  if (!services.readiness.isReady) {
    showToast(context, 'Getting ready… ${services.readiness.percent}%. '
        'Type the topic for now.');
    return null;
  }
  return showModalBottomSheet<VoiceTopic>(
    context: context,
    isScrollControlled: true,
    isDismissible: false,
    enableDrag: false,
    backgroundColor: Colors.transparent,
    barrierColor: Tokens.of(context).scrim,
    builder: (c) => SheetFrame(
      child: TopicVoiceSheet(
        controller: TopicVoiceController(
          speech: services.speech,
          writer: services.topicWriter,
        ),
      ),
    ),
  );
}

class TopicVoiceSheet extends StatefulWidget {
  const TopicVoiceSheet({super.key, required this.controller});

  final TopicVoiceController controller;

  @override
  State<TopicVoiceSheet> createState() => _TopicVoiceSheetState();
}

class _TopicVoiceSheetState extends State<TopicVoiceSheet> {
  TopicScope? _scope;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.controller.listen());
  }

  @override
  void dispose() {
    widget.controller
      ..cancel()
      ..dispose();
    super.dispose();
  }

  Future<void> _close() async {
    await widget.controller.cancel();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _rename() async {
    final draft = widget.controller.draft;
    if (draft == null) return;
    final name = await askText(context, title: 'Topic name', initial: draft.name);
    if (name != null && name.trim().isNotEmpty) {
      widget.controller.edit(name: name.trim());
    }
  }

  Future<void> _editMeaning() async {
    final draft = widget.controller.draft;
    if (draft == null) return;
    final meaning = await askText(
      context,
      title: 'What it means',
      initial: draft.meaning,
      maxLines: 3,
    );
    if (meaning != null && meaning.trim().isNotEmpty) {
      widget.controller.edit(meaning: meaning.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final c = widget.controller;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final listening = c.phase == VoicePhase.listening;
        final heard = c.heard;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (listening) ...[
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: t.live,
                      shape: BoxShape.circle,
                    ),
                  ),
                  SizedBox(width: t.s8),
                ],
                Expanded(
                  child: Text(
                    switch (c.phase) {
                      VoicePhase.listening => 'Listening for a topic',
                      VoicePhase.writing => 'Writing the topic…',
                      VoicePhase.preview => 'Here’s your topic',
                      VoicePhase.heardNothing => 'We didn’t catch that',
                    },
                    style: t.bodyStrong,
                  ),
                ),
                RoundIconButton(
                  icon: Icons.close,
                  label: 'Close',
                  onTap: _close,
                ),
              ],
            ),
            SizedBox(height: t.s20),
            Text(
              heard.isEmpty
                  ? (c.phase == VoicePhase.heardNothing
                      ? 'Try again and say the topic in one sentence.'
                      : 'Say it in one sentence, like “ask about their '
                          'retread program”.')
                  : '“$heard”',
              style: t.title.copyWith(
                fontSize: 24,
                color: heard.isEmpty ? t.muted : t.ink,
              ),
            ),
            SizedBox(height: t.s20),
            Waveform(
              progress: listening ? 0.6 : 1,
              bars: 34,
              height: 32,
              dashedRest: listening,
            ),
            SizedBox(height: t.s20),
            if (c.phase == VoicePhase.writing)
              const LoadingState(label: 'Turning that into a topic')
            else if (c.phase == VoicePhase.preview && c.draft != null)
              _preview(t, c),
            SizedBox(height: t.s20),
            Row(
              children: [
                if (!listening) ...[
                  Tap(
                    onTap: c.listen,
                    label: 'Say it again',
                    child: Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: t.surface,
                        borderRadius: BorderRadius.circular(t.rMd),
                      ),
                      child: Icon(Icons.refresh, color: t.ink),
                    ),
                  ),
                  SizedBox(width: t.s12),
                ],
                Expanded(
                  child: listening
                      ? BlackButton(
                          label: 'Done talking',
                          icon: Icons.stop,
                          onTap: c.stop,
                        )
                      : BlackButton(
                          label: 'Add topic',
                          icon: Icons.check,
                          onTap: c.phase == VoicePhase.preview
                              ? () => Navigator.of(context).pop(
                                    VoiceTopic(
                                      name: c.draft!.name,
                                      meaning: c.draft!.meaning,
                                      scope: _scope,
                                    ),
                                  )
                              : null,
                        ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _preview(Tokens t, TopicVoiceController c) {
    final draft = c.draft!;
    return Card2(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome_outlined, size: 16, color: t.muted),
              SizedBox(width: t.s6),
              const MicroLabelText('New topic'),
            ],
          ),
          SizedBox(height: t.s12),
          Row(
            children: [
              const CheckDot(state: TopicMark.pending),
              SizedBox(width: t.s12),
              Expanded(child: Text(draft.name, style: t.heading)),
              IconButton(
                tooltip: 'Rename',
                onPressed: _rename,
                icon: Icon(Icons.edit_outlined, color: t.muted),
              ),
            ],
          ),
          SizedBox(height: t.s8),
          Tap(
            onTap: _editMeaning,
            label: 'Edit what it means',
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: Text(draft.meaning, style: t.caption)),
                SizedBox(width: t.s8),
                Icon(Icons.edit_outlined, size: 16, color: t.faint),
              ],
            ),
          ),
          Divider(height: t.s32),
          ScopePicker(
            scope: _scope,
            onChanged: (s) => setState(() => _scope = s),
          ),
        ],
      ),
    );
  }
}
