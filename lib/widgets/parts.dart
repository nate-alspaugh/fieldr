import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../design_tokens.dart';
import '../note_models.dart';

String clockMs(int? ms) {
  if (ms == null) return '';
  final s = (ms / 1000).floor();
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

String timerText(Duration d) {
  final s = d.inSeconds;
  return '${(s ~/ 60).toString().padLeft(2, '0')}:'
      '${(s % 60).toString().padLeft(2, '0')}';
}

String lengthText(int ms) {
  final s = (ms / 1000).round();
  if (s < 60) return '${s}s';
  return '${s ~/ 60}m ${(s % 60).toString().padLeft(2, '0')}s';
}

String timeOfDay(DateTime at) {
  final h = at.hour % 12 == 0 ? 12 : at.hour % 12;
  final m = at.minute.toString().padLeft(2, '0');
  return '$h:$m ${at.hour < 12 ? 'AM' : 'PM'}';
}

const List<String> _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const List<String> _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String dayText(DateTime at, DateTime now) {
  final day = DateTime(at.year, at.month, at.day);
  final today = DateTime(now.year, now.month, now.day);
  final gap = today.difference(day).inDays;
  if (gap == 0) return 'Today';
  if (gap == 1) return 'Yesterday';
  if (gap < 7) return _weekdays[at.weekday - 1];
  return '${_months[at.month - 1]} ${at.day}';
}

String snippet(String quote, {int words = 6}) {
  final parts = quote.trim().split(RegExp(r'\s+'));
  if (parts.length <= words) return quote.trim();
  return '…${parts.sublist(parts.length - words).join(' ')}';
}

class FieldrLogo extends StatelessWidget {
  const FieldrLogo({super.key, this.width = 208, this.color});

  final double width;
  final Color? color;

  @override
  Widget build(BuildContext context) => SvgPicture.asset(
        'assets/brand/fieldr-logo.svg',
        width: width,
        height: width * 56 / 208,
        colorFilter: color == null
            ? null
            : ColorFilter.mode(color!, BlendMode.srcIn),
        semanticsLabel: 'fieldr',
      );
}

class Tap extends StatefulWidget {
  const Tap({
    super.key,
    required this.onTap,
    required this.child,
    this.label,
    this.onLongPress,
  });

  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Widget child;
  final String? label;

  @override
  State<Tap> createState() => _TapState();
}

class _TapState extends State<Tap> {
  bool _down = false;

  void _set(bool v) {
    if (widget.onTap == null || _down == v) return;
    setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    if (widget.onTap == null &&
        widget.onLongPress == null &&
        widget.label == null) {
      return widget.child;
    }
    return Semantics(
      container: true,
      button: widget.onTap != null,
      enabled: widget.onTap != null,
      label: widget.label,
      excludeSemantics: widget.label != null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        onTapDown: (_) => _set(true),
        onTapUp: (_) => _set(false),
        onTapCancel: () => _set(false),
        child: AnimatedScale(
          scale: _down ? t.pressScale : 1,
          duration: motion(context, t.press),
          curve: t.curve,
          child: AnimatedOpacity(
            opacity: widget.onTap == null ? 0.45 : 1,
            duration: motion(context, t.micro),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

class RoundIconButton extends StatelessWidget {
  const RoundIconButton({
    super.key,
    required this.icon,
    required this.onTap,
    required this.label,
    this.size = 44,
    this.fill,
    this.color,
    this.iconSize = 20,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final String label;
  final double size;
  final Color? fill;
  final Color? color;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Tap(
      onTap: onTap,
      label: label,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: fill ?? t.surface,
          shape: BoxShape.circle,
        ),
        child: Icon(icon, size: iconSize, color: color ?? t.ink),
      ),
    );
  }
}

class TopBar extends StatelessWidget {
  const TopBar({super.key, this.leading, this.title, this.trailing});

  final Widget? leading;
  final String? title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return SizedBox(
      height: 56,
      child: Row(
        children: [
          SizedBox(width: 44, child: leading),
          Expanded(
            child: Text(
              title ?? '',
              textAlign: TextAlign.center,
              style: t.topBarTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          SizedBox(width: 44, child: trailing),
        ],
      ),
    );
  }
}

class BlackButton extends StatelessWidget {
  const BlackButton({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.busy = false,
    this.iconAfter = false,
    this.height = 52,
  });

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool busy;
  final bool iconAfter;
  final double height;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Tap(
      onTap: busy ? null : onTap,
      label: label,
      child: Container(
        height: height,
        decoration: BoxDecoration(
          color: t.ink,
          borderRadius: BorderRadius.circular(t.rMd),
        ),
        padding: EdgeInsets.symmetric(horizontal: t.s20),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (busy)
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: t.onInk,
                ),
              )
            else if (icon != null && !iconAfter)
              Icon(icon, size: 20, color: t.onInk),
            if (busy || (icon != null && !iconAfter)) SizedBox(width: t.s8),
            Flexible(
              child: Text(
                label,
                style: t.bodyStrong.copyWith(color: t.onInk),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (!busy && icon != null && iconAfter) ...[
              SizedBox(width: t.s8),
              Icon(icon, size: 20, color: t.onInk),
            ],
          ],
        ),
      ),
    );
  }
}

class GreyButton extends StatelessWidget {
  const GreyButton({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.color,
  });

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final ink = color ?? t.ink;
    return Tap(
      onTap: onTap,
      label: label,
      child: Container(
        height: 52,
        decoration: BoxDecoration(
          color: t.surface,
          borderRadius: BorderRadius.circular(t.rMd),
        ),
        padding: EdgeInsets.symmetric(horizontal: t.s20),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 20, color: ink),
              SizedBox(width: t.s8),
            ],
            Flexible(
              child: Text(
                label,
                style: t.bodyStrong.copyWith(color: ink),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class TextLink extends StatelessWidget {
  const TextLink({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.color,
  });

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final ink = color ?? t.ink;
    return Tap(
      onTap: onTap,
      label: label,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: t.s8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 18, color: ink),
              SizedBox(width: t.s6),
            ],
            Text(label, style: t.small.copyWith(fontSize: 13, color: ink)),
          ],
        ),
      ),
    );
  }
}

class MicroLabelText extends StatelessWidget {
  const MicroLabelText(this.text, {super.key, this.color});

  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Text(
      text.toUpperCase(),
      style: t.microLabel.copyWith(color: color),
      overflow: TextOverflow.ellipsis,
    );
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.trailing,
    this.icon,
  });

  final String title;
  final String? trailing;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Row(
      children: [
        if (icon != null) ...[
          Icon(icon, size: 20, color: t.ink),
          SizedBox(width: t.s8),
        ],
        Expanded(child: Text(title, style: t.sectionTitle)),
        if (trailing != null) Text(trailing!, style: t.caption),
      ],
    );
  }
}

class IconTile extends StatelessWidget {
  const IconTile({
    super.key,
    required this.icon,
    this.dark = false,
    this.size = 40,
    this.fill,
  });

  final IconData icon;
  final bool dark;
  final double size;
  final Color? fill;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: fill ?? (dark ? t.ink : t.surface),
        borderRadius: BorderRadius.circular(t.rMd),
      ),
      child: Icon(icon, size: size * 0.5, color: dark ? t.onInk : t.ink),
    );
  }
}

class ProgressSegments extends StatelessWidget {
  const ProgressSegments({
    super.key,
    required this.done,
    required this.total,
    this.color,
  });

  final int done;
  final int total;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Row(
      children: [
        for (var i = 0; i < total; i++) ...[
          if (i > 0) SizedBox(width: t.s6),
          Expanded(
            child: AnimatedContainer(
              duration: motion(context, t.standard),
              height: 5,
              decoration: BoxDecoration(
                color: i < done ? color ?? t.accent : t.surface,
                borderRadius: BorderRadius.circular(t.rFull),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class CheckDot extends StatelessWidget {
  const CheckDot({super.key, required this.state, this.size = 26});

  final TopicMark state;
  final double size;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return AnimatedContainer(
      duration: motion(context, t.standard),
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: state == TopicMark.covered ? t.accent : Colors.transparent,
        border: state == TopicMark.covered
            ? null
            : Border.all(
                color: state == TopicMark.missed ? t.live : t.faint,
                width: 1.5,
              ),
      ),
      child: switch (state) {
        TopicMark.covered => Icon(Icons.check, size: size * 0.62, color: t.onInk),
        TopicMark.missed => Icon(Icons.remove, size: size * 0.62, color: t.live),
        TopicMark.pending => null,
      },
    );
  }
}

enum TopicMark { pending, covered, missed }

class TopicRow extends StatelessWidget {
  const TopicRow({
    super.key,
    required this.name,
    required this.mark,
    this.line,
    this.atMs,
    this.highlight = false,
    this.scope,
    this.onTap,
    this.onMarkTap,
    this.lineColor,
  });

  final String name;
  final TopicMark mark;
  final String? line;
  final int? atMs;
  final bool highlight;
  final TopicScope? scope;
  final VoidCallback? onTap;
  final VoidCallback? onMarkTap;
  final Color? lineColor;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final covered = mark == TopicMark.covered;
    final dot = CheckDot(state: mark);
    return Tap(
      onTap: onTap,
      child: AnimatedContainer(
        duration: motion(context, t.standard),
        decoration: BoxDecoration(
          color: highlight ? t.accentSoft : Colors.transparent,
          borderRadius: BorderRadius.circular(t.rLg),
        ),
        padding: EdgeInsets.symmetric(
          horizontal: highlight ? t.s12 : 0,
          vertical: t.s12,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.only(top: t.s2),
              child: onMarkTap == null
                  ? dot
                  : Tap(
                      onTap: onMarkTap,
                      label: covered ? 'Mark not covered' : 'Mark covered',
                      child: dot,
                    ),
            ),
            SizedBox(width: t.s16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: t.rowTitle.copyWith(
                      color: mark == TopicMark.pending ? t.muted : t.ink,
                    ),
                  ),
                  if (scope != null)
                    Padding(
                      padding: EdgeInsets.only(top: t.s2),
                      child: ScopeTag(scope: scope!),
                    ),
                  if (line != null && line!.isNotEmpty)
                    Padding(
                      padding: EdgeInsets.only(top: t.s2),
                      child: Text(
                        line!,
                        style: t.caption.copyWith(
                          color: lineColor ??
                              (highlight
                                  ? t.accent
                                  : (covered ? t.muted : t.faint)),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (atMs != null) ...[
              SizedBox(width: t.s12),
              Padding(
                padding: EdgeInsets.only(top: t.s4),
                child: Text(
                  clockMs(atMs),
                  style: t.meta.copyWith(color: t.accent),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class ScopeTag extends StatelessWidget {
  const ScopeTag({super.key, required this.scope});

  final TopicScope scope;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          scope.kind == ScopeKind.person
              ? Icons.person_outline
              : Icons.apartment_outlined,
          size: 14,
          color: t.ink,
        ),
        SizedBox(width: t.s4),
        Flexible(
          child: Text(
            scope.label,
            style: t.small.copyWith(color: t.ink),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

IconData pulledIcon(PulledItem item) => switch (item.kind) {
      PulledKind.company => Icons.apartment_outlined,
      PulledKind.contact => Icons.person_outline,
      PulledKind.visit => Icons.event_outlined,
      PulledKind.call => Icons.call_outlined,
      PulledKind.message => item.fields['channel'] == 'text'
          ? Icons.chat_bubble_outline
          : Icons.mail_outline,
      PulledKind.order => Icons.inventory_2_outlined,
      PulledKind.other => Icons.checklist_outlined,
    };

String pulledKindLabel(PulledItem item) {
  final channel = item.fields['channel'];
  if (item.kind == PulledKind.message && channel != null) {
    return 'Message · ${channel == 'text' ? 'Text' : 'Email'}';
  }
  return item.kind.label;
}

class PulledItemRow extends StatelessWidget {
  const PulledItemRow({
    super.key,
    required this.item,
    this.onTap,
    this.onUndo,
    this.highlight = false,
    this.showKind = true,
  });

  final PulledItem item;
  final VoidCallback? onTap;
  final VoidCallback? onUndo;
  final bool highlight;
  final bool showKind;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final flagged = item.checkThis;
    final statusColor = flagged ? t.live : t.accent;
    return Tap(
      onTap: onTap,
      child: AnimatedContainer(
        duration: motion(context, t.standard),
        padding: EdgeInsets.all(t.s16),
        decoration: BoxDecoration(
          color: highlight ? t.accentSoft : t.bg,
          borderRadius: BorderRadius.circular(t.rLg),
          border: Border.all(
            color: highlight ? t.accentSoft : t.line,
            width: t.hairline,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconTile(icon: pulledIcon(item), fill: highlight ? t.bg : null),
            SizedBox(width: t.s16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (showKind)
                    Text(
                      pulledKindLabel(item).toUpperCase(),
                      style: t.tag,
                    ),
                  Text(item.title, style: t.rowTitle),
                  SizedBox(height: t.s2),
                  Row(
                    children: [
                      Icon(
                        flagged
                            ? Icons.error_outline
                            : Icons.check_circle_outline,
                        size: 14,
                        color: statusColor,
                      ),
                      SizedBox(width: t.s4),
                      Flexible(
                        child: Text(
                          item.detail,
                          style: t.small.copyWith(color: statusColor),
                        ),
                      ),
                    ],
                  ),
                  if (item.quote != null && item.quote!.isNotEmpty)
                    Padding(
                      padding: EdgeInsets.only(top: t.s4),
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(text: '“${snippet(item.quote!)}”'),
                            if (item.atMs != null)
                              TextSpan(
                                text: '  ${clockMs(item.atMs)}',
                                style: t.meta.copyWith(color: t.muted),
                              ),
                          ],
                        ),
                        style: t.caption,
                      ),
                    ),
                ],
              ),
            ),
            if (onUndo != null) ...[
              SizedBox(width: t.s8),
              Tap(
                onTap: onUndo,
                label: 'Undo ${item.title}',
                child: Container(
                  height: 34,
                  padding: EdgeInsets.symmetric(horizontal: t.s12),
                  decoration: BoxDecoration(
                    color: t.surface,
                    borderRadius: BorderRadius.circular(t.rFull),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.undo, size: 16, color: t.ink),
                      SizedBox(width: t.s4),
                      Text('Undo', style: t.small.copyWith(color: t.ink)),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class ScoreRing extends StatelessWidget {
  const ScoreRing({
    super.key,
    required this.covered,
    required this.total,
    this.size = 76,
    this.track,
    this.ink,
    this.textSize = 22,
    this.stroke = 6,
  });

  final int covered;
  final int total;
  final double size;
  final Color? track;
  final Color? ink;
  final double textSize;
  final double stroke;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Semantics(
      label: '$covered of $total covered',
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _RingPainter(
            share: total == 0 ? 0 : covered / total,
            fill: t.accent,
            track: track ?? t.surface,
            stroke: stroke,
          ),
          child: Center(
            child: Text(
              '$covered/$total',
              style: t.timer.copyWith(fontSize: textSize, color: ink),
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.share,
    required this.fill,
    required this.track,
    required this.stroke,
  });

  final double share;
  final Color fill;
  final Color track;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final arc = rect.deflate(stroke / 2);
    canvas.drawArc(
      arc,
      0,
      math.pi * 2,
      false,
      Paint()
        ..color = track
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );
    canvas.drawArc(
      arc,
      -math.pi / 2,
      math.pi * 2 * share,
      false,
      Paint()
        ..color = fill
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = stroke,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.share != share || old.fill != fill;
}

class Waveform extends StatelessWidget {
  const Waveform({
    super.key,
    required this.progress,
    this.bars = 28,
    this.height = 28,
    this.seed = 7,
    this.dashedRest = false,
  });

  final double progress;
  final int bars;
  final double height;
  final int seed;
  final bool dashedRest;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final rnd = math.Random(seed);
    final heights = [for (var i = 0; i < bars; i++) 0.25 + rnd.nextDouble() * 0.75];
    return SizedBox(
      height: height,
      child: Row(
        children: [
          for (var i = 0; i < bars; i++) ...[
            if (i > 0) const SizedBox(width: 3),
            Expanded(
              child: Center(
                child: Container(
                  height: dashedRest && i / bars >= progress
                      ? 3
                      : height * heights[i],
                  decoration: BoxDecoration(
                    color: i / bars < progress ? t.ink : t.faint,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class Placeholder2 extends StatelessWidget {
  const Placeholder2({super.key, this.width, this.height = 14});

  final double? width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: t.line,
        borderRadius: BorderRadius.circular(t.rXs),
      ),
    );
  }
}

class LoadingState extends StatelessWidget {
  const LoadingState({super.key, this.label});

  final String? label;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Center(
      child: Padding(
        padding: EdgeInsets.all(t.s32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2.5, color: t.ink),
            ),
            if (label != null) ...[
              SizedBox(height: t.s12),
              Text(label!, style: t.caption, textAlign: TextAlign.center),
            ],
          ],
        ),
      ),
    );
  }
}

class ErrorState extends StatelessWidget {
  const ErrorState({
    super.key,
    required this.message,
    this.onRetry,
    this.retryLabel = 'Try again',
  });

  final String message;
  final VoidCallback? onRetry;
  final String retryLabel;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Container(
      padding: EdgeInsets.all(t.s16),
      decoration: BoxDecoration(
        color: t.liveSoft,
        borderRadius: BorderRadius.circular(t.rLg),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline, color: t.live, size: 20),
          SizedBox(width: t.s12),
          Expanded(
            child: Text(message, style: t.caption.copyWith(color: t.ink)),
          ),
          if (onRetry != null)
            TextLink(label: retryLabel, onTap: onRetry, color: t.live),
        ],
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    this.action,
  });

  final IconData icon;
  final String title;
  final String body;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(t.s24),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(t.rXl),
      ),
      child: Column(
        children: [
          IconTile(icon: icon, fill: t.bg, size: 48),
          SizedBox(height: t.s12),
          Text(title, style: t.rowTitle, textAlign: TextAlign.center),
          SizedBox(height: t.s4),
          Text(body, style: t.caption, textAlign: TextAlign.center),
          if (action != null) ...[SizedBox(height: t.s16), action!],
        ],
      ),
    );
  }
}

void showToast(
  BuildContext context,
  String text, {
  String? action,
  VoidCallback? onAction,
}) {
  ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(
      SnackBar(
        content: Text(text),
        duration: const Duration(seconds: 4),
        action: action == null
            ? null
            : SnackBarAction(label: action, onPressed: onAction ?? () {}),
      ),
    );
}

class SheetFrame extends StatelessWidget {
  const SheetFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        decoration: BoxDecoration(
          color: t.bg,
          borderRadius: BorderRadius.vertical(top: Radius.circular(t.r2Xl)),
        ),
        child: SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.9,
            ),
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(t.s16, t.s8, t.s16, t.s20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 5,
                      decoration: BoxDecoration(
                        color: t.lineStrong,
                        borderRadius: BorderRadius.circular(t.rFull),
                      ),
                    ),
                  ),
                  SizedBox(height: t.s16),
                  child,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<T?> showSheet<T>(BuildContext context, WidgetBuilder builder) {
  final t = Tokens.of(context);
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: t.scrim,
    builder: (c) => SheetFrame(child: builder(c)),
  );
}

class FieldRow extends StatelessWidget {
  const FieldRow({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.onTap,
    this.last = false,
  });

  final IconData icon;
  final String label;
  final String value;
  final VoidCallback? onTap;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Tap(
      onTap: onTap,
      label: '$label: $value',
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: t.s16, vertical: t.s16),
        decoration: BoxDecoration(
          border: last
              ? null
              : Border(bottom: BorderSide(color: t.line, width: t.hairline)),
        ),
        child: Row(
          children: [
            Icon(icon, size: 20, color: t.muted),
            SizedBox(width: t.s12),
            Text(label, style: t.body.copyWith(color: t.muted)),
            SizedBox(width: t.s12),
            Expanded(
              child: Text(
                value.isEmpty ? 'Add' : value,
                textAlign: TextAlign.right,
                style: t.body.copyWith(
                  color: value.isEmpty ? t.faint : t.ink,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (onTap != null) ...[
              SizedBox(width: t.s8),
              Icon(Icons.chevron_right, size: 18, color: t.faint),
            ],
          ],
        ),
      ),
    );
  }
}

class Card2 extends StatelessWidget {
  const Card2({
    super.key,
    required this.child,
    this.padding,
    this.fill,
    this.radius,
    this.border,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final Color? fill;
  final double? radius;
  final BoxBorder? border;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Container(
      width: double.infinity,
      padding: padding ?? EdgeInsets.all(t.s16),
      decoration: BoxDecoration(
        color: fill ?? t.surface,
        borderRadius: BorderRadius.circular(radius ?? t.rXl),
        border: border,
      ),
      child: child,
    );
  }
}

class ChipPill extends StatelessWidget {
  const ChipPill({
    super.key,
    required this.label,
    this.selected = false,
    this.onTap,
    this.icon,
    this.iconColor,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final IconData? icon;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Tap(
      onTap: onTap,
      label: onTap == null ? null : label,
      child: AnimatedContainer(
        duration: motion(context, t.micro),
        height: 38,
        padding: EdgeInsets.symmetric(horizontal: t.s16),
        decoration: BoxDecoration(
          color: selected ? t.ink : t.surface,
          borderRadius: BorderRadius.circular(t.rFull),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 16, color: iconColor ?? (selected ? t.onInk : t.ink)),
              SizedBox(width: t.s6),
            ],
            Text(
              label,
              style: t.secondary.copyWith(
                fontWeight: FontWeight.w500,
                color: selected ? t.onInk : t.ink,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<String?> askText(
  BuildContext context, {
  required String title,
  required String initial,
  String action = 'Save',
  int maxLines = 1,
}) =>
    showSheet<String>(
      context,
      (c) => _TextAsk(
        title: title,
        initial: initial,
        action: action,
        maxLines: maxLines,
      ),
    );

class _TextAsk extends StatefulWidget {
  const _TextAsk({
    required this.title,
    required this.initial,
    required this.action,
    required this.maxLines,
  });

  final String title;
  final String initial;
  final String action;
  final int maxLines;

  @override
  State<_TextAsk> createState() => _TextAskState();
}

class _TextAskState extends State<_TextAsk> {
  late final TextEditingController _text =
      TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(widget.title, style: t.sectionTitle),
        SizedBox(height: t.s12),
        TextField(
          controller: _text,
          autofocus: true,
          maxLines: widget.maxLines,
          minLines: 1,
          textCapitalization: TextCapitalization.sentences,
          style: t.body,
        ),
        SizedBox(height: t.s16),
        BlackButton(
          label: widget.action,
          onTap: () => Navigator.of(context).pop(_text.text),
        ),
      ],
    );
  }
}
