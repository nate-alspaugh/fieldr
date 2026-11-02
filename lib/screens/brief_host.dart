import 'package:flutter/material.dart';

import '../app_services.dart';
import '../brief_desk.dart';
import '../dev_auto_notes.dart';
import '../your_day.dart';
import 'brief_screens.dart';

class BriefHost extends StatefulWidget {
  const BriefHost({super.key, required this.child, this.enabled = true});

  final Widget child;
  final bool enabled;

  @override
  State<BriefHost> createState() => _BriefHostState();
}

class _BriefHostState extends State<BriefHost> with WidgetsBindingObserver {
  AppServices? _services;
  bool _showing = false;

  bool get _on => widget.enabled && !DevAutoNotes.enabled;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final services = Services.of(context);
    if (_services == services) return;
    _services?.briefs.opened.removeListener(_check);
    _services?.recording.removeListener(_check);
    _services = services;
    services.briefs.opened.addListener(_check);
    services.recording.addListener(_check);
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _services?.briefs.opened.removeListener(_check);
    _services?.recording.removeListener(_check);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    final services = _services;
    if (!_on || services == null || _showing || !mounted) return;
    if (services.recording.value) return;
    _showing = true;
    try {
      final briefs = services.briefs;
      var open = briefs.opened.value;
      if (open != null) {
        briefs.opened.value = null;
      } else {
        final kind = await briefs.dueOnOpen();
        if (kind == null || !mounted || services.recording.value) return;
        open = BriefOpen(kind, dayOf(services.now()));
      }
      await openBrief(context, open);
    } finally {
      _showing = false;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
