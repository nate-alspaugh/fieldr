import 'package:flutter/material.dart';

const Color _bg = Color(0xFFFFFFFF);
const Color _surface = Color(0xFFF3F3F3);
const Color _ink = Color(0xFF000000);
const Color _muted = Color(0xFF5E5E5E);
const Color _faint = Color(0xFFAFAFAF);
const Color _line = Color(0xFFEEEEEE);
const Color _accent = Color(0xFF05944F);
const Color _accentSoft = Color(0xFFE7F6EE);
const Color _live = Color(0xFFE11900);
const Color _liveSoft = Color(0xFFFDECEA);
const Color _caution = Color(0xFFB45309);

const String _sans = 'Figtree';
const String _mono = 'GoogleSansCode';

const List<FontFeature> _noLigatures = [
  FontFeature.disable('liga'),
  FontFeature.disable('calt'),
];

@immutable
class StatusFamily {
  const StatusFamily({
    required this.dark,
    required this.light,
    required this.wash,
  });

  final Color dark;
  final Color light;
  final Color wash;
}

@immutable
class Tokens extends ThemeExtension<Tokens> {
  const Tokens();

  static Tokens of(BuildContext context) =>
      Theme.of(context).extension<Tokens>() ?? const Tokens();

  Color get bg => _bg;
  Color get surface => _surface;
  Color get ink => _ink;
  Color get muted => _muted;
  Color get faint => _faint;
  Color get line => _line;
  Color get accent => _accent;
  Color get accentSoft => _accentSoft;
  Color get live => _live;
  Color get liveSoft => _liveSoft;
  Color get onInk => _bg;
  Color get onInkMuted => _bg.withValues(alpha: 0.70);
  Color get onInkFaint => _bg.withValues(alpha: 0.60);
  Color get inkTile => const Color(0xFF1F1F1F);

  Color get ground => _bg;
  Color get well => _surface;
  Color get tray => _surface;
  Color get band => _surface;
  Color get chip => _bg;
  Color get wash => _ink.withValues(alpha: 0.04);
  Color get scrim => _ink.withValues(alpha: 0.40);
  Color get snackbarFill => _ink;
  Color get snackbarInk => _bg;

  Color get ink2 => _muted;

  Color get lineStrong => const Color(0xFFDDDDDD);
  Color get edgeInk => _ink.withValues(alpha: 0.07);

  Color get accentText => _accent;
  Color get accentInk => _bg;
  Color get accentWash => _accentSoft;

  StatusFamily get affirmative => const StatusFamily(
        dark: _accent,
        light: Color(0xFF7FD4A8),
        wash: _accentSoft,
      );

  StatusFamily get neutral => StatusFamily(
        dark: _muted,
        light: _faint,
        wash: _ink.withValues(alpha: 0.04),
      );

  StatusFamily get caution => StatusFamily(
        dark: _caution,
        light: const Color(0xFFFCD34D),
        wash: const Color(0xFFD97706).withValues(alpha: 0.10),
      );

  StatusFamily get destructive => const StatusFamily(
        dark: _live,
        light: Color(0xFFFDA4AF),
        wash: _liveSoft,
      );

  double get rimAlpha => 0.0;
  double get rimAlphaOnAccent => 0.0;

  List<BoxShadow> get e0 => const [];

  List<BoxShadow> get e1 => [
        BoxShadow(
          color: _ink.withValues(alpha: 0.06),
          offset: const Offset(0, 1),
          blurRadius: 2,
        ),
      ];

  List<BoxShadow> get e2 => e1;

  List<BoxShadow> get e3 => [
        BoxShadow(
          color: _ink.withValues(alpha: 0.08),
          offset: const Offset(0, 4),
          blurRadius: 16,
          spreadRadius: -4,
        ),
      ];

  List<BoxShadow> get e4 => [
        BoxShadow(
          color: _ink.withValues(alpha: 0.12),
          offset: const Offset(0, 8),
          blurRadius: 32,
          spreadRadius: -8,
        ),
      ];

  Color get wellLipInk => _ink.withValues(alpha: 0.04);
  Color get wellRingInk => _ink.withValues(alpha: 0.03);
  double get wellLipHeight => 0;

  Color get dotFieldInk => _line;
  double get dotFieldTile => 20;
  double get dotFieldDot => 2.0;

  double get rXs => 6;
  double get rSm => 8;
  double get rMd => 12;
  double get rLg => 16;
  double get rXl => 20;
  double get r2Xl => 24;
  double get rFull => 999;

  double get s2 => 2;
  double get s4 => 4;
  double get s6 => 6;
  double get s8 => 8;
  double get s12 => 12;
  double get s16 => 16;
  double get s20 => 20;
  double get s24 => 24;
  double get s32 => 32;
  double get s40 => 40;
  double get s48 => 48;
  double get s64 => 64;

  double get gutter => 16;
  double get labelGap => 10;
  double get tapTarget => 48;
  double get hairline => 1.0;

  TextStyle get display => const TextStyle(
        fontFamily: _sans,
        fontSize: 32,
        fontWeight: FontWeight.w700,
        height: 1.10,
        letterSpacing: -0.8,
        color: _ink,
      );

  TextStyle get title => const TextStyle(
        fontFamily: _sans,
        fontSize: 28,
        fontWeight: FontWeight.w700,
        height: 1.15,
        letterSpacing: -0.6,
        color: _ink,
      );

  TextStyle get heading => const TextStyle(
        fontFamily: _sans,
        fontSize: 19,
        fontWeight: FontWeight.w700,
        height: 1.25,
        letterSpacing: -0.30,
        color: _ink,
      );

  TextStyle get sectionTitle => const TextStyle(
        fontFamily: _sans,
        fontSize: 17,
        fontWeight: FontWeight.w700,
        height: 1.30,
        color: _ink,
      );

  TextStyle get topBarTitle => const TextStyle(
        fontFamily: _sans,
        fontSize: 15,
        fontWeight: FontWeight.w600,
        height: 1.30,
        color: _ink,
      );

  TextStyle get rowTitle => const TextStyle(
        fontFamily: _sans,
        fontSize: 16,
        fontWeight: FontWeight.w500,
        height: 1.30,
        color: _ink,
      );

  TextStyle get listening => const TextStyle(
        fontFamily: _sans,
        fontSize: 19,
        fontWeight: FontWeight.w400,
        height: 1.35,
        color: _ink,
      );

  TextStyle get identity => const TextStyle(
        fontFamily: _sans,
        fontSize: 16,
        fontWeight: FontWeight.w600,
        height: 1.30,
        color: _ink,
      );

  TextStyle get body => const TextStyle(
        fontFamily: _sans,
        fontSize: 15,
        fontWeight: FontWeight.w400,
        height: 1.45,
        color: _ink,
      );

  TextStyle get bodyStrong => const TextStyle(
        fontFamily: _sans,
        fontSize: 15,
        fontWeight: FontWeight.w600,
        height: 1.45,
        color: _ink,
      );

  TextStyle get secondary => const TextStyle(
        fontFamily: _sans,
        fontSize: 14,
        fontWeight: FontWeight.w400,
        height: 1.40,
        color: _muted,
      );

  TextStyle get caption => const TextStyle(
        fontFamily: _sans,
        fontSize: 13,
        fontWeight: FontWeight.w400,
        height: 1.40,
        color: _muted,
      );

  TextStyle get small => const TextStyle(
        fontFamily: _sans,
        fontSize: 12,
        fontWeight: FontWeight.w600,
        height: 1.35,
        color: _muted,
      );

  TextStyle get tag => const TextStyle(
        fontFamily: _sans,
        fontSize: 10,
        fontWeight: FontWeight.w700,
        height: 1.20,
        letterSpacing: 0.8,
        color: _muted,
      );

  TextStyle get data => const TextStyle(
        fontFamily: _mono,
        fontSize: 13,
        fontWeight: FontWeight.w500,
        height: 1.45,
        color: _muted,
        fontFeatures: _noLigatures,
      );

  TextStyle get dataStrong => const TextStyle(
        fontFamily: _mono,
        fontSize: 13,
        fontWeight: FontWeight.w700,
        height: 1.45,
        color: _ink,
        fontFeatures: _noLigatures,
      );

  TextStyle get timer => const TextStyle(
        fontFamily: _mono,
        fontSize: 20,
        fontWeight: FontWeight.w700,
        height: 1.20,
        color: _ink,
        fontFeatures: _noLigatures,
      );

  TextStyle get meta => const TextStyle(
        fontFamily: _mono,
        fontSize: 12,
        fontWeight: FontWeight.w500,
        height: 1.40,
        color: _muted,
        fontFeatures: _noLigatures,
      );

  TextStyle get microLabel => const TextStyle(
        fontFamily: _sans,
        fontSize: 11,
        fontWeight: FontWeight.w600,
        height: 1.20,
        letterSpacing: 1.2,
        color: _muted,
      );

  TextStyle get microChip => const TextStyle(
        fontFamily: _mono,
        fontSize: 11,
        fontWeight: FontWeight.w700,
        height: 1.20,
        letterSpacing: 1.00,
        color: _muted,
        fontFeatures: _noLigatures,
      );

  double get microScaleCeiling => 1.3;

  Curve get curve => const Cubic(0.32, 0.72, 0.0, 1.0);

  Duration get micro => const Duration(milliseconds: 160);
  Duration get press => const Duration(milliseconds: 120);
  Duration get standard => const Duration(milliseconds: 280);
  Duration get reveal => const Duration(milliseconds: 420);
  Duration get page => const Duration(milliseconds: 320);

  double get pressScale => 0.97;

  @override
  Tokens copyWith() => const Tokens();

  @override
  Tokens lerp(ThemeExtension<Tokens>? other, double t) =>
      other is Tokens ? other : this;
}

Duration motion(BuildContext context, Duration wanted) =>
    MediaQuery.disableAnimationsOf(context)
        ? const Duration(milliseconds: 1)
        : wanted;
