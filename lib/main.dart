import 'package:flutter/material.dart';
import 'package:flutter_gemma/flutter_gemma.dart';
import 'package:flutter_gemma_embeddings/flutter_gemma_embeddings.dart';
import 'package:flutter_gemma_litertlm/flutter_gemma_litertlm.dart';

import 'diag_log.dart';
import 'eager_listener_screen.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Field Note — EAGER LISTENER architecture.
//
// The app listens continuously via the device's on-device speech recognizer,
// surfaces a live cumulative transcript, and scores that transcript against the
// outline with on-device sentence embeddings (cosine similarity) to tick points
// as they get covered. No fixed-time audio chunking, no audio handed to a model,
// no TTS — a silent observer.
//
//   [mic] → streaming ASR → cumulative transcript → embedding match → checkmarks
//
// Two flutter_gemma backends are registered before any call: the LiteRT-LM engine
// (for the optional Gemma text judge / backstop) and the LiteRT embedding backend
// (the live coverage fast-path). Backends are fully opt-in — register here or the
// first embedder call throws "add the engine package".
// ─────────────────────────────────────────────────────────────────────────────

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Open the on-device diagnostic log first, so init/embedder events are captured.
  await DiagLog.init();
  await FlutterGemma.initialize(
    inferenceEngines: const [LiteRtLmEngine()],
    embeddingBackends: [LiteRtEmbeddingBackend()],
  );
  runApp(const FieldNoteApp());
}

class FieldNoteApp extends StatelessWidget {
  const FieldNoteApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Field Note',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true),
      home: const EagerListenerScreen(),
    );
  }
}
