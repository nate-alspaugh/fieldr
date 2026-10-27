import 'package:flutter/material.dart';

import 'design_tokens.dart';

class Plane extends StatelessWidget {
  const Plane({
    super.key,
    this.child,
    this.fill,
    this.gradient,
    this.radius = BorderRadius.zero,
    this.border,
    this.shadows = const [],
    this.rim,
    this.padding,
    this.duration,
  });

  final Widget? child;
  final Color? fill;
  final Gradient? gradient;
  final BorderRadius radius;
  final BoxBorder? border;
  final List<BoxShadow> shadows;
  final double? rim;
  final EdgeInsetsGeometry? padding;
  final Duration? duration;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final content = padding == null
        ? (child ?? const SizedBox.shrink())
        : Padding(padding: padding!, child: child ?? const SizedBox.shrink());
    return AnimatedContainer(
      duration: motion(context, duration ?? t.micro),
      curve: t.curve,
      decoration: BoxDecoration(
        color: gradient == null ? fill : null,
        gradient: gradient,
        borderRadius: radius,
        border: border,
        boxShadow: shadows,
      ),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          content,
          if (rim != null)
            Positioned.fill(
              child: ExcludeSemantics(
                child: IgnorePointer(
                  child: ClipRRect(
                    borderRadius: radius,
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: SizedBox(
                        height: t.hairline,
                        width: double.infinity,
                        child: ColoredBox(
                          color: Colors.white.withValues(alpha: rim!),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class Well extends StatelessWidget {
  const Well({
    super.key,
    required this.child,
    this.dotField = false,
    this.radius,
    this.padding,
  });

  final Widget child;
  final bool dotField;
  final double? radius;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final corners = BorderRadius.circular(radius ?? t.r2Xl);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: t.well,
        borderRadius: corners,
        border: Border.all(color: t.wellRingInk, width: t.hairline),
      ),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          if (dotField)
            Positioned.fill(
              child: ExcludeSemantics(
                child: ClipRRect(
                  borderRadius: corners,
                  child: CustomPaint(painter: DotField(t)),
                ),
              ),
            ),
          Padding(
            padding: padding ?? EdgeInsets.all(t.s16),
            child: child,
          ),
          Positioned.fill(
            child: ExcludeSemantics(
              child: IgnorePointer(
                child: ClipRRect(
                  borderRadius: corners,
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: SizedBox(
                      height: t.wellLipHeight,
                      width: double.infinity,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [t.wellLipInk, t.wellLipInk.withValues(alpha: 0)],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class DotField extends CustomPainter {
  DotField(this.t);

  final Tokens t;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = t.dotFieldInk;
    final r = t.dotFieldDot / 2;
    for (double y = 1; y < size.height; y += t.dotFieldTile) {
      for (double x = 1; x < size.width; x += t.dotFieldTile) {
        canvas.drawCircle(Offset(x, y), r, paint);
      }
    }
  }

  @override
  bool shouldRepaint(DotField oldDelegate) => false;
}

class Jewel extends StatelessWidget {
  const Jewel({
    super.key,
    required this.family,
    required this.label,
    this.diameter = 12,
  });

  final StatusFamily family;
  final String label;
  final double diameter;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Semantics(
      label: label,
      child: AnimatedContainer(
        duration: motion(context, t.micro),
        curve: t.curve,
        width: diameter,
        height: diameter,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            begin: const Alignment(-0.07, -1.0),
            end: const Alignment(0.07, 1.0),
            colors: [family.light, family.dark],
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.white.withValues(alpha: 0.95),
              blurRadius: 0,
              spreadRadius: 3,
            ),
            BoxShadow(
              color: t.ink.withValues(alpha: 0.30),
              offset: const Offset(0, 1),
              blurRadius: 2,
            ),
          ],
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              center: const Alignment(-0.36, -0.56),
              radius: 1.15,
              stops: const [0.0, 0.5],
              colors: [
                Colors.white.withValues(alpha: 0.55),
                Colors.white.withValues(alpha: 0),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class MicroLabel extends StatelessWidget {
  const MicroLabel(this.text, {super.key, this.color, this.mono = false});

  final String text;
  final Color? color;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final base = mono ? t.microChip : t.microLabel;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: t.microScaleCeiling,
      child: Text(
        text.toUpperCase(),
        style: color == null ? base : base.copyWith(color: color),
      ),
    );
  }
}

class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.onPressed, required this.builder});

  final VoidCallback? onPressed;
  final Widget Function(BuildContext context, bool pressed) builder;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final live = widget.onPressed != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: live ? (_) => _set(true) : null,
      onTapUp: live ? (_) => _set(false) : null,
      onTapCancel: live ? () => _set(false) : null,
      onTap: widget.onPressed,
      child: AnimatedScale(
        scale: _down && live ? t.pressScale : 1.0,
        duration: motion(context, t.press),
        curve: t.curve,
        child: widget.builder(context, _down && live),
      ),
    );
  }
}

class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final off = onPressed == null;
    return Pressable(
      onPressed: onPressed,
      builder: (context, pressed) => Plane(
        fill: off ? t.wash : t.accentText,
        radius: BorderRadius.circular(t.rMd),
        shadows: off ? t.e0 : (pressed ? t.e1 : t.e2),
        rim: off ? null : t.rimAlphaOnAccent,
        duration: t.press,
        padding: EdgeInsets.symmetric(horizontal: t.s20),
        child: SizedBox(
          height: t.tapTarget,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 18, color: off ? t.faint : t.accentInk),
                SizedBox(width: t.s8),
              ],
              Text(
                label,
                style: t.bodyStrong
                    .copyWith(color: off ? t.faint : t.accentInk),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class SecondaryButton extends StatelessWidget {
  const SecondaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final off = onPressed == null;
    return Pressable(
      onPressed: onPressed,
      builder: (context, pressed) => Plane(
        fill: off ? t.wash : t.surface,
        radius: BorderRadius.circular(t.rMd),
        border: Border.all(color: t.line, width: t.hairline),
        shadows: off || pressed ? t.e0 : t.e1,
        rim: off ? null : t.rimAlpha,
        duration: t.press,
        padding: EdgeInsets.symmetric(horizontal: t.s20),
        child: SizedBox(
          height: t.tapTarget,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 18, color: off ? t.faint : t.ink2),
                SizedBox(width: t.s8),
              ],
              Text(label,
                  style: t.bodyStrong.copyWith(color: off ? t.faint : t.ink)),
            ],
          ),
        ),
      ),
    );
  }
}

class IconPill extends StatelessWidget {
  const IconPill({
    super.key,
    required this.icon,
    required this.onPressed,
    required this.semanticLabel,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final off = onPressed == null;
    return Semantics(
      button: true,
      label: semanticLabel,
      child: Pressable(
        onPressed: onPressed,
        builder: (context, pressed) => SizedBox(
          width: t.tapTarget,
          height: t.tapTarget,
          child: Center(
            child: Plane(
              fill: off ? t.wash : t.chip,
              radius: BorderRadius.circular(t.rSm),
              border: Border.all(color: t.line, width: t.hairline),
              shadows: off || pressed ? t.e0 : t.e1,
              rim: off ? null : t.rimAlpha,
              duration: t.press,
              child: SizedBox(
                width: 40,
                height: 40,
                child: Center(
                  child: Icon(icon, size: 18, color: off ? t.faint : t.ink2),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class GhostTap extends StatelessWidget {
  const GhostTap({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final off = onPressed == null;
    return Pressable(
      onPressed: onPressed,
      builder: (context, pressed) => Plane(
        fill: pressed ? t.wash : Colors.transparent,
        radius: BorderRadius.circular(t.rMd),
        duration: t.press,
        padding: EdgeInsets.symmetric(horizontal: t.s12),
        child: SizedBox(
          height: t.tapTarget,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: off ? t.faint : t.muted),
              SizedBox(width: t.s8),
              MicroLabel(label, color: off ? t.faint : t.muted),
            ],
          ),
        ),
      ),
    );
  }
}

class Segmented extends StatelessWidget {
  const Segmented({
    super.key,
    required this.labels,
    required this.selected,
    required this.onChanged,
  });

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final n = labels.length;
    return Plane(
      fill: t.wash,
      radius: BorderRadius.circular(t.rFull),
      border: Border.all(color: t.line, width: t.hairline),
      padding: const EdgeInsets.all(3),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          Positioned.fill(
            child: AnimatedAlign(
              duration: motion(context, t.standard),
              curve: t.curve,
              alignment: Alignment(n < 2 ? 0 : -1 + 2 * selected / (n - 1), 0),
              child: FractionallySizedBox(
                widthFactor: 1 / n,
                heightFactor: 1,
                child: Plane(
                  fill: t.surface,
                  radius: BorderRadius.circular(t.rFull),
                  shadows: t.e1,
                  rim: t.rimAlpha,
                ),
              ),
            ),
          ),
          SizedBox(
            height: 42,
            child: Row(
              children: [
                for (var i = 0; i < n; i++)
                  Expanded(
                    child: Pressable(
                      onPressed: () => onChanged(i),
                      builder: (context, _) => Center(
                        child: AnimatedDefaultTextStyle(
                          duration: motion(context, t.micro),
                          curve: t.curve,
                          style: t.bodyStrong
                              .copyWith(color: i == selected ? t.ink : t.muted),
                          child: Text(labels[i]),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
