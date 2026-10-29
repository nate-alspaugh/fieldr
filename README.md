# Field Note

A voice executive-function layer for field workers. **v1 niche:** individual
industrial B2B field-sales reps (truck/trailer, heavy equipment, tire, HVAC).

> Talk through your visit. It catches the follow-ups so you never lose a deal to a
> dropped ball, checks you covered what you meant to, and remembers everything so
> you (and, if you want, your manager) can find it later.

Built with **Flutter**, Android-first. Speech recognition runs on-device via
**sherpa-onnx** streaming Zipformer; coverage matching runs on-device via
**EmbeddingGemma 2**. One-time model download at setup, then it works with no network
at all.

## Run it

```bash
flutter devices
flutter run --release
```

First launch pulls ~210 MB of models over wifi. After that, fully offline.

## Mac test build (dev only, never shipped)

`macos/` exists only to replay saved clips on a Mac before a phone is plugged in.
It proves transcript and topic picks, not phone speed.

```bash
flutter build macos --debug --dart-define=FN_MAC_REPLAYS=3
```

With `FN_MAC_REPLAYS` set, the app runs Set up, replays `last-entry.wav` that many
times, writes `fieldr.log`, and quits. Its files live in
`~/Library/Containers/com.fieldnote.fieldNoteCapture/Data/Library/Application Support/com.fieldnote.fieldNoteCapture/`.
Put a copy of `gemma-4-E2B-it.litertlm` and a copy of the clip (as `last-entry.wav`)
there first. The Mac build never downloads the AI model.

## Where things are

```
lib/
├── coverage_checklist.dart   entry + checklist data, JSON both ways
├── checklist_source.dart     where a checklist comes from
├── transcriber.dart          the speech seam
├── sherpa_transcriber.dart   mic -> PCM -> streaming ASR
├── coverage_matcher.dart     transcript -> covered items
├── model_store.dart          download once, offline after
├── model_config.dart         model URLs and tuning knobs
├── entry_screen.dart         live ticks + the miss report
├── main.dart                 engine registration
└── diag_log.dart             on-device log
```

## Status

The capture loop works: streaming transcription, live coverage ticks, and an
end-of-entry report of what got missed. Follow-up extraction, persistence, and search
are not built yet.

## Licence

Not yet chosen — the repo has no LICENSE file, which means all rights reserved until
one is added. The on-device models are Apache 2.0, and EmbeddingGemma 2 deployments
must also follow Google's
[Gemma Prohibited Use Policy](https://ai.google.dev/gemma/prohibited_use_policy).
