# Field Note

A voice executive-function layer for field workers. **v1 niche:** individual
industrial B2B field-sales reps (truck/trailer, heavy equipment, tire, HVAC).

> Talk through your visit. It catches the follow-ups so you never lose a deal to a
> dropped ball, checks you covered what you meant to, and remembers everything so
> you (and, if you want, your manager) can find it later.

Built with **Flutter**, Android-first. Speech recognition runs on-device via
**sherpa-onnx** with a streaming NeMo fast-conformer model. Coverage checking runs
on-device via **Gemma 4 E2B**: one check reads the whole entry so far, checks off the
topics it covers and quotes the words that prove each one. The first check after each
sentence ends also pulls new tasks from that sentence, in the same prompt. One-time
model download at setup, then it works with no network at all.

## Run it

```bash
flutter devices
flutter run --release
```

First launch downloads the speech model and the Gemma 4 E2B model (about 2.6 GB) over
wifi. After that, fully offline.

## Mac test build (dev only, never shipped)

`macos/` exists only to replay saved clips on a Mac before a phone is plugged in.
It proves transcript and topic picks, not phone speed.

```bash
flutter build macos --debug --dart-define=FN_MAC_REPLAYS=3
```

With `FN_MAC_REPLAYS` set, the app runs Set up, copy-imports `last-entry.wav` as a
saved note (once per distinct file), replays that note that many times, writes
`fieldr.log`, and quits. `--dart-define=FN_DB_FILE=<name>.db` gives a test session its
own database (notes, tasks, people), so earlier sessions' tasks are not offered to the AI.
A `dev-directory.json` in the app folder seeds the people list once, until the
Directory exists. Its files live in
`~/Library/Containers/com.fieldnote.fieldNoteCapture/Data/Library/Application Support/com.fieldnote.fieldNoteCapture/`.
Put a copy of `gemma-4-E2B-it.litertlm` and a copy of the clip (as `last-entry.wav`)
there first. The Mac build never downloads the AI model.

## Where things are

```
lib/
├── main.dart                   startup: log, old-recording import, AI engine
├── entry_screen.dart           record, live checkmarks, Stop, Replay a saved note
├── coverage_engine.dart        what a check returns and how it is applied
├── engines/reread_engine.dart  each check re-reads the whole entry in a fresh chat;
│                               topics, tasks after a sentence end, running summary
├── tasks.dart                  task kinds, buckets, the AI's task lines, Pulled so far
├── task_calendar.dart          the calendar the AI picks days from, weekday check
├── people.dart                 people and the name shortlist
├── task_store.dart             tasks, their source notes and people in the database
├── engine_choice.dart          which engine the app runs
├── judge_model.dart            loads Gemma 4 E2B on the device
├── lab.dart                    dev mode: feeds fixed transcripts (FN_LAB)
├── entry_archive.dart          saved notes: database rows + one folder per note
├── app_paths.dart              where files live on each platform
├── transcriber.dart            the speech seam
├── sherpa_transcriber.dart     mic -> PCM -> streaming ASR
├── spoken_timeline.dart        when each word was spoken
├── coverage_checklist.dart     checklist data, JSON both ways
├── checklist_source.dart       the built-in checklist
├── checklist_store.dart        the edited checklist on disk
├── model_store.dart            download once, offline after
├── model_config.dart           model URLs and tuning knobs
├── wav.dart, pcm16_decoder.dart  audio bytes
├── design_tokens.dart, design_parts.dart  the look
└── diag_log.dart               on-device log
```

## Saved notes

Every recording is kept as its own note. Nothing is overwritten.

```
<files>/notes/<note-id>/audio.wav        16 kHz, 16-bit, mono WAV, written once
                        sentences.json   recognizer sentences with their times
                        words.json       each word with when it was spoken
```

- `<files>` is the app's external files folder on Android (reachable with
  `adb pull`) and Application Support on iOS and macOS.
- The database (`fieldr.db`, in Application Support) lists the notes and each file's
  size and SHA-256. It never holds audio. It also holds tasks, which note each task
  was said in (with the exact words and when), and people.
- On start, an old `last-entry.wav` (and `last-entry.json`) is **copied** into a note
  named "Imported recording", then checked by size and hash. The originals stay
  where they are. The same file is never imported twice.
- Replay lists the saved notes and replays the one you pick.

## Status

The capture loop works: streaming transcription, live coverage checkmarks with proof
quotes, live tasks with proof quotes ("Pulled so far"), and an end-of-entry report of
what got missed. Every recording is saved as a note, with its tasks. Search is not
built yet.

## Licence

Not yet chosen — the repo has no LICENSE file, which means all rights reserved until
one is added.

- [Gemma 4 E2B](https://huggingface.co/google/gemma-4-E2B-it) is Apache 2.0.
- The speech model is downloaded from the
  `csukuangfj/sherpa-onnx-nemo-streaming-fast-conformer-transducer-en-480ms-int8`
  repo, which states no licence. Its licence must be confirmed before any release.
