import 'package:flutter/material.dart';

const Color _slate50 = Color(0xFFF8FAFC);
const Color _slate100 = Color(0xFFF1F5F9);
const Color _slate300 = Color(0xFFCBD5E1);
const Color _slate400 = Color(0xFF94A3B8);
const Color _slate500 = Color(0xFF64748B);
const Color _slate600 = Color(0xFF475569);
const Color _slate800 = Color(0xFF1E293B);
const Color _slate900 = Color(0xFF0F172A);
const Color _slate950 = Color(0xFF020617);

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

  Color get ground => _slate100;
  Color get well => _slate50;
  Color get tray => _slate100;
  Color get surface => const Color(0xFFFFFFFF);
  Color get band => _slate50;
  Color get chip => const Color(0xFFFFFFFF);
  Color get wash => _slate900.withValues(alpha: 0.04);
  Color get scrim => _slate950.withValues(alpha: 0.45);
  Color get snackbarFill => _slate800;
  Color get snackbarInk => _slate100;

  Color get ink => _slate900;
  Color get ink2 => _slate600;
  Color get muted => _slate500;
  Color get faint => _slate400;

  Color get line => _slate900.withValues(alpha: 0.08);
  Color get lineStrong => _slate900.withValues(alpha: 0.12);
  Color get edgeInk => _slate900.withValues(alpha: 0.07);

  Color get accent => const Color(0xFF0D9488);
  Color get accentText => const Color(0xFF0F766E);
  Color get accentInk => const Color(0xFFFFFFFF);
  Color get accentWash => accent.withValues(alpha: 0.10);

  StatusFamily get affirmative => StatusFamily(
        dark: const Color(0xFF0F766E),
        light: const Color(0xFF5EEAD4),
        wash: accent.withValues(alpha: 0.10),
      );

  StatusFamily get neutral => StatusFamily(
        dark: _slate500,
        light: _slate300,
        wash: _slate900.withValues(alpha: 0.04),
      );

  StatusFamily get caution => StatusFamily(
        dark: const Color(0xFFB45309),
        light: const Color(0xFFFCD34D),
        wash: const Color(0xFFD97706).withValues(alpha: 0.10),
      );

  StatusFamily get destructive => StatusFamily(
        dark: const Color(0xFFE11D48),
        light: const Color(0xFFFDA4AF),
        wash: const Color(0xFFE11D48).withValues(alpha: 0.10),
      );

  double get rimAlpha => 0.90;
  double get rimAlphaOnAccent => 0.35;

  BoxShadow get _edgeShadow => BoxShadow(
        color: edgeInk,
        offset: Offset.zero,
        blurRadius: 0,
        spreadRadius: 1,
      );

  BoxShadow get _contactShadow => BoxShadow(
        color: _slate900.withValues(alpha: 0.08),
        offset: const Offset(0, 1),
        blurRadius: 2,
      );

  BoxShadow get _keyShadow => BoxShadow(
        color: _slate900.withValues(alpha: 0.14),
        offset: const Offset(0, 4),
        blurRadius: 10,
        spreadRadius: -4,
      );

  BoxShadow get _ambientShadow => BoxShadow(
        color: _slate900.withValues(alpha: 0.20),
        offset: const Offset(0, 16),
        blurRadius: 32,
        spreadRadius: -14,
      );

  List<BoxShadow> get e0 => const [];

  List<BoxShadow> get e1 => [
        BoxShadow(
          color: edgeInk,
          offset: const Offset(0, 1),
          blurRadius: 1,
        ),
      ];

  List<BoxShadow> get e2 => [_edgeShadow, _contactShadow];

  List<BoxShadow> get e3 => [_edgeShadow, _contactShadow, _keyShadow];

  List<BoxShadow> get e4 =>
      [_edgeShadow, _contactShadow, _keyShadow, _ambientShadow];

  Color get wellLipInk => _slate900.withValues(alpha: 0.07);
  Color get wellRingInk => _slate900.withValues(alpha: 0.05);
  double get wellLipHeight => 4;

  Color get dotFieldInk => _slate300;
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
        letterSpacing: -0.95,
        color: _slate900,
      );

  TextStyle get title => const TextStyle(
        fontFamily: _sans,
        fontSize: 24,
        fontWeight: FontWeight.w700,
        height: 1.15,
        letterSpacing: -0.60,
        color: _slate900,
      );

  TextStyle get heading => const TextStyle(
        fontFamily: _sans,
        fontSize: 19,
        fontWeight: FontWeight.w700,
        height: 1.25,
        letterSpacing: -0.30,
        color: _slate900,
      );

  TextStyle get identity => const TextStyle(
        fontFamily: _mono,
        fontSize: 17,
        fontWeight: FontWeight.w700,
        height: 1.30,
        letterSpacing: -0.10,
        color: _slate900,
        fontFeatures: _noLigatures,
      );

  TextStyle get body => const TextStyle(
        fontFamily: _sans,
        fontSize: 16,
        fontWeight: FontWeight.w400,
        height: 1.50,
        letterSpacing: 0,
        color: _slate600,
      );

  TextStyle get bodyStrong => const TextStyle(
        fontFamily: _sans,
        fontSize: 16,
        fontWeight: FontWeight.w600,
        height: 1.50,
        letterSpacing: 0,
        color: _slate900,
      );

  TextStyle get secondary => const TextStyle(
        fontFamily: _sans,
        fontSize: 14,
        fontWeight: FontWeight.w400,
        height: 1.45,
        letterSpacing: 0,
        color: _slate600,
      );

  TextStyle get data => const TextStyle(
        fontFamily: _mono,
        fontSize: 14,
        fontWeight: FontWeight.w500,
        height: 1.50,
        letterSpacing: 0,
        color: _slate600,
        fontFeatures: _noLigatures,
      );

  TextStyle get dataStrong => const TextStyle(
        fontFamily: _mono,
        fontSize: 14,
        fontWeight: FontWeight.w700,
        height: 1.50,
        letterSpacing: 0,
        color: _slate900,
        fontFeatures: _noLigatures,
      );

  TextStyle get caption => const TextStyle(
        fontFamily: _sans,
        fontSize: 13,
        fontWeight: FontWeight.w400,
        height: 1.40,
        letterSpacing: 0,
        color: _slate500,
      );

  TextStyle get meta => const TextStyle(
        fontFamily: _mono,
        fontSize: 12,
        fontWeight: FontWeight.w500,
        height: 1.40,
        letterSpacing: 0,
        color: _slate500,
        fontFeatures: _noLigatures,
      );

  TextStyle get microLabel => const TextStyle(
        fontFamily: _sans,
        fontSize: 11,
        fontWeight: FontWeight.w700,
        height: 1.20,
        letterSpacing: 1.65,
        color: _slate500,
      );

  TextStyle get microChip => const TextStyle(
        fontFamily: _mono,
        fontSize: 11,
        fontWeight: FontWeight.w700,
        height: 1.20,
        letterSpacing: 1.00,
        color: _slate600,
        fontFeatures: _noLigatures,
      );

  double get microScaleCeiling => 1.3;

  Curve get curve => const Cubic(0.32, 0.72, 0.0, 1.0);

  Duration get micro => const Duration(milliseconds: 160);
  Duration get press => const Duration(milliseconds: 120);
  Duration get standard => const Duration(milliseconds: 280);
  Duration get reveal => const Duration(milliseconds: 420);
  Duration get page => const Duration(milliseconds: 320);

  double get pressScale => 0.985;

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
