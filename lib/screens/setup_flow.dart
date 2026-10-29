import 'package:flutter/material.dart';

import '../app_services.dart';
import '../design_tokens.dart';
import '../note_book.dart';
import '../widgets/parts.dart';

enum SetupStep { welcome, name, mic, download }

class SetupFlow extends StatefulWidget {
  const SetupFlow({super.key, required this.onDone});

  final VoidCallback onDone;

  @override
  State<SetupFlow> createState() => _SetupFlowState();
}

class _SetupFlowState extends State<SetupFlow> {
  SetupStep _step = SetupStep.welcome;
  final TextEditingController _name = TextEditingController();
  MicAccess? _mic;
  bool _asking = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _next() => setState(
        () => _step = SetupStep.values[_step.index + 1],
      );

  void _back() => setState(
        () => _step = SetupStep.values[_step.index - 1],
      );

  Future<void> _saveName() async {
    await Services.of(context).book.setRepName(_name.text);
    _next();
  }

  Future<void> _askMic() async {
    setState(() => _asking = true);
    final access = await Services.of(context).askMic();
    if (!mounted) return;
    setState(() {
      _asking = false;
      _mic = access;
    });
    if (access == MicAccess.granted) _next();
  }

  Future<void> _finish(DownloadChoice choice) async {
    final services = Services.of(context);
    await services.book.setDownloadChoice(choice);
    if (choice == DownloadChoice.now) services.readiness.start();
    await services.book.markSetupDone();
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return PopScope(
      canPop: _step == SetupStep.welcome,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: t.gutter),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(height: t.s16),
                _Progress(step: _step),
                Expanded(
                  child: AnimatedSwitcher(
                    duration: motion(context, t.standard),
                    child: KeyedSubtree(
                      key: ValueKey(_step),
                      child: _body(t),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _body(Tokens t) => switch (_step) {
        SetupStep.welcome => _Step(
            art: FieldrLogo(width: 156, color: t.ink),
            title: 'Your day in the field, handled.',
            body: 'Talk through each visit. fieldr ticks off your talking '
                'points as you say them and pulls out the follow-ups.',
            actions: [
              BlackButton(label: 'Get started', onTap: _next),
            ],
          ),
        SetupStep.name => _Step(
            title: 'What should we call you?',
            body: 'Your name goes on your notes and the messages fieldr '
                'drafts for you.',
            field: TextField(
              key: const Key('setup-name'),
              controller: _name,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.done,
              style: t.body,
              decoration: const InputDecoration(hintText: 'Your first name'),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) {
                if (_name.text.trim().isNotEmpty) _saveName();
              },
            ),
            actions: [
              BlackButton(
                label: 'Continue',
                onTap: _name.text.trim().isEmpty ? null : _saveName,
              ),
            ],
          ),
        SetupStep.mic => _Step(
            art: IconTile(icon: Icons.mic_none, size: 64),
            title: 'Turn on the microphone',
            body: 'fieldr listens while you talk through a visit, then '
                'writes it up. It only listens while you record.',
            notice: _mic == null || _mic == MicAccess.granted
                ? null
                : ErrorState(
                    message: _mic == MicAccess.blocked
                        ? 'The microphone is off for fieldr. Turn it on in '
                            'your phone’s Settings to record.'
                        : 'fieldr can’t record without the microphone.',
                    onRetry: _mic == MicAccess.denied ? _askMic : null,
                  ),
            actions: [
              BlackButton(
                label: 'Allow microphone',
                icon: Icons.mic_none,
                busy: _asking,
                onTap: _askMic,
              ),
              if (_mic != null && _mic != MicAccess.granted)
                GreyButton(label: 'Not now', onTap: _next),
            ],
          ),
        SetupStep.download => _Step(
            art: IconTile(icon: Icons.download_outlined, size: 64),
            title: 'Download the AI now, on Wi-Fi?',
            body: 'It’s about 2.7 GB and downloads once, in the background. '
                'You can look around while it does. Record shows how far '
                'along it is.',
            actions: [
              BlackButton(
                label: 'Download now',
                onTap: () => _finish(DownloadChoice.now),
              ),
              GreyButton(
                label: 'Later',
                onTap: () => _finish(DownloadChoice.later),
              ),
            ],
          ),
      };
}

class _Progress extends StatelessWidget {
  const _Progress({required this.step});

  final SetupStep step;

  @override
  Widget build(BuildContext context) => ProgressSegments(
        done: step.index + 1,
        total: SetupStep.values.length,
      );
}

class _Step extends StatelessWidget {
  const _Step({
    this.art,
    required this.title,
    required this.body,
    this.field,
    this.notice,
    required this.actions,
  });

  final Widget? art;
  final String title;
  final String body;
  final Widget? field;
  final Widget? notice;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            padding: EdgeInsets.only(top: t.s48),
            children: [
              if (art != null) ...[
                Align(alignment: Alignment.centerLeft, child: art!),
                SizedBox(height: t.s32),
              ],
              Text(title, style: t.display),
              SizedBox(height: t.s12),
              Text(body, style: t.body.copyWith(color: t.muted)),
              if (field != null) ...[SizedBox(height: t.s24), field!],
              if (notice != null) ...[SizedBox(height: t.s24), notice!],
            ],
          ),
        ),
        for (final action in actions) ...[
          action,
          SizedBox(height: t.s12),
        ],
        SizedBox(height: t.s8),
      ],
    );
  }
}
