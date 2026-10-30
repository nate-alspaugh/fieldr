import 'package:flutter/material.dart';

import '../design_tokens.dart';
import '../phone_access.dart';
import '../widgets/parts.dart';

class AccessText {
  const AccessText({
    required this.title,
    required this.icon,
    required this.why,
    required this.off,
  });

  final String title;
  final IconData icon;
  final String why;
  final String off;

  static const Map<Access, AccessText> of = {
    Access.microphone: AccessText(
      title: 'Microphone',
      icon: Icons.mic_none,
      why: 'Hears your notes while you record.',
      off: 'The microphone is off, so fieldr can’t record notes.',
    ),
    Access.contacts: AccessText(
      title: 'Contacts',
      icon: Icons.contacts_outlined,
      why: 'Brings in the people you visit.',
      off: 'Contacts are off. You can still add people by hand.',
    ),
    Access.calendar: AccessText(
      title: 'Calendar',
      icon: Icons.event_available_outlined,
      why: 'Puts the visits you plan in your calendar.',
      off: 'Calendar is off, so visits stay in fieldr only.',
    ),
    Access.location: AccessText(
      title: 'Location',
      icon: Icons.near_me_outlined,
      why: 'Puts visits nearest first and shows how far.',
      off: 'Location is off, so visits don’t show miles or nearest first.',
    ),
    Access.notifications: AccessText(
      title: 'Notifications',
      icon: Icons.notifications_none,
      why: 'Sends Morning Brief and End of Day at your times.',
      off: 'Notifications are off. Briefs show when you open fieldr instead.',
    ),
  };
}

String accessStatus(AccessState state) => switch (state) {
      AccessState.allowed => 'On',
      AccessState.notAsked => 'Not set',
      AccessState.denied || AccessState.blocked => 'Off',
      AccessState.notOnDevice => 'Not on this device',
    };

class AccessRow extends StatelessWidget {
  const AccessRow({
    super.key,
    required this.access,
    required this.state,
    this.last = false,
  });

  final Access access;
  final AccessState? state;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final text = AccessText.of[access]!;
    final state = this.state;
    return Semantics(
      label: '${text.title}: ${state == null ? '' : accessStatus(state)}',
      child: Container(
        padding: EdgeInsets.symmetric(vertical: t.s12),
        decoration: BoxDecoration(
          border: last
              ? null
              : Border(bottom: BorderSide(color: t.line, width: t.hairline)),
        ),
        child: Row(
          children: [
            IconTile(icon: text.icon, size: 44),
            SizedBox(width: t.s12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(text.title, style: t.rowTitle),
                  SizedBox(height: t.s2),
                  Text(text.why, style: t.caption),
                ],
              ),
            ),
            if (state != null && state != AccessState.notAsked) ...[
              SizedBox(width: t.s8),
              _Status(state: state),
            ],
          ],
        ),
      ),
    );
  }
}

class _Status extends StatelessWidget {
  const _Status({required this.state});

  final AccessState state;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    if (state == AccessState.allowed) {
      return Icon(Icons.check_circle, color: t.affirmative.dark, size: 22);
    }
    return Text(
      accessStatus(state),
      style: t.secondary.copyWith(
        color: state == AccessState.notOnDevice ? t.faint : t.live,
      ),
    );
  }
}

class AccessOff extends StatelessWidget {
  const AccessOff({
    super.key,
    required this.access,
    required this.state,
    required this.onRetry,
  });

  final Access access;
  final AccessState state;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => ErrorState(
        key: ValueKey('access-off-${access.name}'),
        message: AccessText.of[access]!.off,
        onRetry: onRetry,
        retryLabel:
            state == AccessState.blocked ? 'Open settings' : 'Try again',
      );
}
