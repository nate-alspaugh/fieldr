import 'package:flutter/material.dart';

import 'design_tokens.dart';

ThemeData fieldrTheme([Tokens t = const Tokens()]) {
  final fieldBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(t.rLg),
    borderSide: BorderSide.none,
  );
  return ThemeData(
    useMaterial3: true,
    fontFamily: 'Figtree',
    extensions: [t],
    scaffoldBackgroundColor: t.bg,
    canvasColor: t.bg,
    dividerColor: t.line,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    colorScheme: ColorScheme.light(
      primary: t.ink,
      onPrimary: t.onInk,
      secondary: t.accent,
      onSecondary: t.onInk,
      surface: t.bg,
      onSurface: t.ink,
      error: t.live,
      onError: t.onInk,
      outline: t.muted,
      outlineVariant: t.line,
      scrim: t.scrim,
    ),
    dividerTheme: DividerThemeData(
      color: t.line,
      thickness: t.hairline,
      space: t.hairline,
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: t.bg,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: t.heading,
      iconTheme: IconThemeData(color: t.ink, size: 20),
    ),
    iconTheme: IconThemeData(color: t.ink, size: 20),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: t.ink,
      linearTrackColor: t.surface,
      circularTrackColor: t.surface,
      strokeWidth: 2.5,
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: t.ink,
      selectionColor: t.accentSoft,
      selectionHandleColor: t.ink,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: t.surface,
      isDense: true,
      constraints: BoxConstraints(minHeight: t.tapTarget),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: fieldBorder,
      enabledBorder: fieldBorder,
      disabledBorder: fieldBorder,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(t.rLg),
        borderSide: BorderSide(color: t.ink, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(t.rLg),
        borderSide: BorderSide(color: t.live, width: 1.5),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(t.rLg),
        borderSide: BorderSide(color: t.live, width: 1.5),
      ),
      hintStyle: t.body.copyWith(color: t.muted),
      helperStyle: t.caption,
      errorStyle: t.caption.copyWith(color: t.live),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: t.snackbarFill,
      contentTextStyle: t.secondary.copyWith(color: t.snackbarInk),
      actionTextColor: t.affirmative.light,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(t.rMd),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: t.bg,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(t.rXl),
      ),
      titleTextStyle: t.sectionTitle,
      contentTextStyle: t.secondary,
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: t.ink,
        textStyle: t.bodyStrong,
      ),
    ),
    textTheme: TextTheme(
      displayLarge: t.display,
      displayMedium: t.display,
      displaySmall: t.title,
      headlineLarge: t.title,
      headlineMedium: t.title,
      headlineSmall: t.heading,
      titleLarge: t.heading,
      titleMedium: t.bodyStrong,
      titleSmall: t.secondary,
      bodyLarge: t.body,
      bodyMedium: t.secondary,
      bodySmall: t.caption,
      labelLarge: t.bodyStrong,
      labelMedium: t.meta,
      labelSmall: t.microLabel,
    ),
  );
}

PageRoute<T> fieldrRoute<T>(WidgetBuilder builder, {bool fullscreen = false}) =>
    MaterialPageRoute<T>(builder: builder, fullscreenDialog: fullscreen);
