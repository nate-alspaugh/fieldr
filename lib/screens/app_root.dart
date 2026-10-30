import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_services.dart';
import '../design_tokens.dart';
import '../widgets/parts.dart';
import 'brief_host.dart';
import 'home_shell.dart';
import 'setup_flow.dart';

class AppRoot extends StatefulWidget {
  const AppRoot({
    super.key,
    this.minSplash = const Duration(milliseconds: 1200),
  });

  final Duration minSplash;

  @override
  State<AppRoot> createState() => _AppRootState();
}

enum _Stage { splash, setup, home }

class _AppRootState extends State<AppRoot> {
  _Stage _stage = _Stage.splash;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _boot(Services.of(context));
  }

  Future<void> _boot(AppServices services) async {
    final results = await Future.wait([
      services.book.setupDone(),
      Future<void>.delayed(widget.minSplash).then((_) => true),
    ]);
    if (!mounted) return;
    setState(() => _stage = results.first ? _Stage.home : _Stage.setup);
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return AnimatedSwitcher(
      duration: motion(context, t.page),
      child: switch (_stage) {
        _Stage.splash => const SplashScreen(),
        _Stage.setup => SetupFlow(
            onDone: () => setState(() => _stage = _Stage.home),
          ),
        _Stage.home => const BriefHost(child: HomeShell()),
      },
    );
  }
}

class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: t.ink,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FieldrLogo(width: 208, color: t.onInk),
              SizedBox(height: t.s20),
              Text(
                'Your day in the field, handled.',
                style: t.body.copyWith(color: t.onInkFaint),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
