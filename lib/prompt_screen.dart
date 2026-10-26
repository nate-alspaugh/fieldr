import 'package:flutter/material.dart';

import 'design_parts.dart';
import 'design_tokens.dart';
import 'prompt_store.dart';

class PromptScreen extends StatefulWidget {
  const PromptScreen({
    super.key,
    required this.initial,
    required this.itemsBlock,
    required this.sampleSentence,
  });

  final String initial;

  final String itemsBlock;

  final String sampleSentence;

  @override
  State<PromptScreen> createState() => _PromptScreenState();
}

class _PromptScreenState extends State<PromptScreen> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initial);

  bool _showAssembled = false;

  String get _assembled =>
      _controller.text.replaceAll('{{items}}', widget.itemsBlock);

  int get _templateChars => _controller.text.length;

  int get _sentChars => _assembled.length;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _saveAndClose() async {
    await PromptStore.save(_controller.text);
    if (mounted) Navigator.of(context).pop(true);
  }

  void _use(String template) => setState(() => _controller.text = template);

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
              const MicroLabel('when this is sent'),
              SizedBox(height: t.labelGap),
              Text(
                'Once, when you hit Record. {{items}} becomes your checklist. '
                'After this, Gemma only receives your new words.',
                style: t.secondary,
              ),
              SizedBox(height: t.s16),
              const MicroLabel('cost'),
              SizedBox(height: t.labelGap),
              Text(
                'you write $_templateChars · Gemma receives $_sentChars',
                style: t.dataStrong,
              ),
              SizedBox(height: t.s4),
              Text(
                'Every 4 characters you cut is about 10 ms off each tick.',
                style: t.caption,
              ),
              SizedBox(height: t.s16),
              Segmented(
                labels: const ['Edit', 'What Gemma gets'],
                selected: _showAssembled ? 1 : 0,
                onChanged: (i) => setState(() => _showAssembled = i == 1),
              ),
              SizedBox(height: t.s12),
              Expanded(
                child: _showAssembled
                    ? Well(
                        child: SingleChildScrollView(
                          child: Text(_assembled, style: t.data),
                        ),
                      )
                    : TextField(
                        controller: _controller,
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
                  label: 'Reset to default',
                  icon: Icons.restart_alt,
                  onPressed: () => _use(PromptStore.briefingDefault),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
