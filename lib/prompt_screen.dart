import 'package:flutter/material.dart';

import 'coverage_checklist.dart';
import 'coverage_judge.dart';
import 'design_parts.dart';
import 'design_tokens.dart';
import 'prompt_store.dart';

class PromptScreen extends StatefulWidget {
  const PromptScreen({
    super.key,
    required this.initialContext,
    required this.initialBriefing,
    required this.initialFinal,
    required this.items,
    required this.transcriptSample,
    required this.scope,
  });

  final String initialContext;

  final String initialBriefing;

  final String initialFinal;

  final List<ChecklistItem> items;

  final String transcriptSample;

  final JudgeScope scope;

  @override
  State<PromptScreen> createState() => _PromptScreenState();
}

class _PromptScreenState extends State<PromptScreen> {
  late final Map<PromptSlot, TextEditingController> _controllers = {
    PromptSlot.context: TextEditingController(text: widget.initialContext),
    PromptSlot.briefing: TextEditingController(text: widget.initialBriefing),
    PromptSlot.finalPass: TextEditingController(text: widget.initialFinal),
  };

  PromptSlot _slot = PromptSlot.context;

  bool _preview = false;

  static const Map<PromptSlot, String> _titles = {
    PromptSlot.context: 'Harness',
    PromptSlot.briefing: 'Live',
    PromptSlot.finalPass: 'Final',
  };

  static const Map<PromptSlot, String> _blurbs = {
    PromptSlot.context:
        'Who is talking and what kind of recording this is. The only part that '
        'knows about sales. Swap this one line and the same reviewer works a '
        'nursing handoff or a site walkthrough.',
    PromptSlot.briefing:
        'The reviewer itself. Sent once when you hit Record, then it only '
        'receives your new words.',
    PromptSlot.finalPass:
        'The second look. Sent when you hit Stop, with the whole transcript, '
        'to upgrade the quotes.',
  };

  TextEditingController get _current => _controllers[_slot]!;

  String get _assembled => CoverageJudge.assemble(
        _current.text,
        context: _controllers[PromptSlot.context]!.text,
        items: widget.items,
        transcript: widget.transcriptSample,
        rule: widget.scope.rule,
      );

  bool get _hasSlots => _slot != PromptSlot.context;

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _saveAndClose() async {
    for (final entry in _controllers.entries) {
      await PromptStore.save(entry.key, entry.value.text);
    }
    if (mounted) Navigator.of(context).pop(true);
  }

  void _reset() => setState(() => _current.text = _slot.fallback);

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text("Gemma's instructions"),
        titleSpacing: t.s16,
        actions: [
          IconPill(
            icon: Icons.check,
            semanticLabel: 'Save',
            onPressed: _saveAndClose,
          ),
          SizedBox(width: t.s8),
        ],
        bottom: PreferredSize(
          preferredSize: Size.fromHeight(t.hairline),
          child: SizedBox(
            height: t.hairline,
            width: double.infinity,
            child: ColoredBox(color: t.line),
          ),
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: EdgeInsets.all(t.gutter),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Segmented(
                labels: [for (final s in PromptSlot.values) _titles[s]!],
                selected: PromptSlot.values.indexOf(_slot),
                onChanged: (i) => setState(() {
                  _slot = PromptSlot.values[i];
                  _preview = false;
                }),
              ),
              SizedBox(height: t.s16),
              Text(_blurbs[_slot]!, style: t.secondary),
              SizedBox(height: t.s16),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _hasSlots
                          ? 'you write ${_current.text.length} · '
                              'Gemma receives ${_assembled.length}'
                          : '${_current.text.length} characters',
                      style: t.dataStrong,
                    ),
                  ),
                  if (_hasSlots)
                    GhostTap(
                      icon: _preview
                          ? Icons.edit_note
                          : Icons.visibility_outlined,
                      label: _preview ? 'edit' : 'assembled',
                      onPressed: () => setState(() => _preview = !_preview),
                    ),
                ],
              ),
              SizedBox(height: t.s8),
              Expanded(
                child: _preview
                    ? Well(
                        child: SingleChildScrollView(
                          child: Text(_assembled, style: t.data),
                        ),
                      )
                    : TextField(
                        controller: _current,
                        onChanged: (_) => setState(() {}),
                        maxLines: null,
                        expands: true,
                        textAlignVertical: TextAlignVertical.top,
                        style: t.body.copyWith(color: t.ink),
                      ),
              ),
              SizedBox(height: t.s12),
              Align(
                alignment: Alignment.centerLeft,
                child: SecondaryButton(
                  label: 'Reset ${_titles[_slot]!.toLowerCase()}',
                  icon: Icons.restart_alt,
                  onPressed: _preview ? null : _reset,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
