import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_edge_ai/flutter_edge_ai.dart';
import 'package:flutter_edge_ai_litertlm/flutter_edge_ai_litertlm.dart';

import 'design_tokens.dart';
import 'diag_log.dart';
import 'entry_archive.dart';
import 'entry_screen.dart';
import 'people.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await DiagLog.init();
  await _importLastEntry();
  await _seedDevDirectory();
  await FlutterEdgeAi.initialize(
    inferenceEngines: const [LiteRtLmEngine()],
  );
  runApp(const FieldNoteApp());
}

Future<void> _importLastEntry() async {
  try {
    final archive = await EntryArchive.forApp();
    final result = await archive.importLastEntry();
    DiagLog.line('FNIMPORT ${result.outcome.name} note=${result.noteId}');
  } catch (e) {
    DiagLog.line('FNIMPORT failed: $e');
  }
}

Future<void> _seedDevDirectory() async {
  try {
    final archive = await EntryArchive.forApp();
    final file = File('${archive.root.path}/dev-directory.json');
    if (!file.existsSync()) return;
    final people = [
      for (final json in jsonDecode(file.readAsStringSync()) as List)
        Person.fromJson(json as Map<String, dynamic>),
    ];
    final added = await archive.tasks.seedPeople(people);
    DiagLog.line('FNPEOPLE dev seed added=$added of ${people.length}');
  } catch (e) {
    DiagLog.line('FNPEOPLE dev seed failed: $e');
  }
}

class FieldNoteApp extends StatelessWidget {
  const FieldNoteApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'fieldr beta',
      debugShowCheckedModeBanner: false,
      theme: _theme(const Tokens()),
      home: const EntryScreen(),
    );
  }
}

ThemeData _theme(Tokens t) {
  final fieldBorder = OutlineInputBorder(
    borderRadius: BorderRadius.circular(t.rSm),
    borderSide: BorderSide(color: t.line, width: t.hairline),
  );
  return ThemeData(
    useMaterial3: true,
    fontFamily: 'Figtree',
    extensions: [t],
    scaffoldBackgroundColor: t.ground,
    canvasColor: t.ground,
    dividerColor: t.line,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    colorScheme: ColorScheme.light(
      primary: t.accentText,
      onPrimary: t.accentInk,
      secondary: t.accent,
      onSecondary: t.accentInk,
      surface: t.surface,
      onSurface: t.ink,
      error: t.destructive.dark,
      onError: t.accentInk,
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
      backgroundColor: t.ground,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: t.heading,
      iconTheme: IconThemeData(color: t.ink2, size: 18),
    ),
    iconTheme: IconThemeData(color: t.ink2, size: 18),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: t.accent,
      linearTrackColor: t.wash,
      circularTrackColor: t.wash,
      strokeWidth: 2.5,
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: t.accentText,
      selectionColor: t.accentWash,
      selectionHandleColor: t.accentText,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: t.surface,
      isDense: true,
      constraints: BoxConstraints(minHeight: t.tapTarget),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: fieldBorder,
      enabledBorder: fieldBorder,
      disabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(t.rSm),
        borderSide: BorderSide(color: t.line, width: t.hairline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(t.rSm),
        borderSide: BorderSide(color: t.accent, width: t.hairline),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(t.rSm),
        borderSide: BorderSide(color: t.destructive.dark, width: t.hairline),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(t.rSm),
        borderSide: BorderSide(color: t.destructive.dark, width: t.hairline),
      ),
      hintStyle: t.body.copyWith(color: t.faint),
      helperStyle: t.caption,
      errorStyle: t.caption.copyWith(color: t.destructive.dark),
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

PageRoute<T> patchRoute<T>(Tokens t, WidgetBuilder builder) {
  return PageRouteBuilder<T>(
    transitionDuration: t.page,
    reverseTransitionDuration: t.page,
    pageBuilder: (context, animation, secondary) => builder(context),
    transitionsBuilder: (context, animation, _, child) {
      final eased = CurvedAnimation(parent: animation, curve: t.curve);
      return FadeTransition(
        opacity: eased,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.04),
            end: Offset.zero,
          ).animate(eased),
          child: child,
        ),
      );
    },
  );
}
