# Field Note

A voice executive-function layer for field workers. **v1 niche:** individual
industrial B2B field-sales reps (truck/trailer, heavy equipment, tire, HVAC).

> Talk through your visit. It catches the follow-ups so you never lose a deal to a
> dropped ball, checks you covered what you meant to, and remembers everything so
> you (and, if you want, your manager) can find it later.

Built with **Flutter**, Android-first. Speech recognition runs on-device via
**sherpa-onnx** with a streaming NeMo fast-conformer model. Coverage checking runs
on-device via **Gemma 4 E2B**: one check reads the whole entry so far, checks off the
topics it covers and quotes the words that prove each one. One-time model download at
setup, then it works with no network at all.

## Run it

```bash
flutter devices
flutter run --release
```

First launch shows setup: welcome, name, microphone, then "Download the AI now, on
Wi-Fi?". The speech model and Gemma 4 E2B (about 2.6 GB) download in the background;
Record shows "Getting ready… NN%" until they are in. After that, fully offline.

## Dev builds

| Define | What it does |
|---|---|
| `FN_DEV=true` | opens the old dev screen (Set up, Record, Replay a saved note) instead of the app |
| `FN_LAB=true` | the dev screen, then feeds fixed transcripts to the engine |
| `FN_MAC_REPLAYS=<n>` | the Mac replay run below |
| `FN_FEED_WAV=<file>` | Record streams `<files>/<file>` (a copy of a saved clip) in place of the mic, for emulators whose mic hears nothing. Pause does nothing in this mode |

## Mac test build (dev only, never shipped)

`macos/` exists only to replay saved clips on a Mac before a phone is plugged in.
It proves transcript and topic picks, not phone speed.

```bash
flutter build macos --debug --dart-define=FN_MAC_REPLAYS=3
```

With `FN_MAC_REPLAYS` set, the app runs Set up, copy-imports `last-entry.wav` as a
saved note (once per distinct file), replays that note that many times, writes
`fieldr.log`, and quits. Its files live in
`~/Library/Containers/com.fieldnote.fieldNoteCapture/Data/Library/Application Support/com.fieldnote.fieldNoteCapture/`.
Put a copy of `gemma-4-E2B-it.litertlm` and a copy of the clip (as `last-entry.wav`)
there first. The Mac build never downloads the AI model.

## iPhone smoke test (simulator on this Mac)

`integration_test/iphone_smoke_test.dart` drives the app itself: splash, setup
(welcome, name, microphone, "Download now"), New Note on the default list, Recording,
Finish note, then Summary. Recording hears a copy of a saved clip through
`FN_FEED_WAV`, not the mic. The test only reads that copy. It never opens your saved
recordings.

```bash
SIM="fieldr step3 iPhone 17"
APP=com.fieldnote.fieldNoteCapture
xcrun simctl boot "$SIM"
flutter build ios --simulator --debug
xcrun simctl install "$SIM" build/ios/iphonesimulator/Runner.app
xcrun simctl privacy "$SIM" grant microphone "$APP"
FILES="$(xcrun simctl get_app_container "$SIM" "$APP" data)/Library/Application Support"
mkdir -p "$FILES"
cp "<a saved clip>.wav" "$FILES/smoke-clip.wav"
flutter test integration_test/iphone_smoke_test.dart -d "$SIM" \
  --dart-define=FN_FEED_WAV=smoke-clip.wav --no-uninstall
```

- `xcrun simctl boot` runs the simulator without a window. Run `open -a Simulator`
  to watch it.
- `cp` makes a copy. Use any 16 kHz mono WAV the app saved, such as a note's
  `audio.wav` from the Mac test build's folder above. The copy goes in the app's files
  folder on the simulator, named `smoke-clip.wav`.
- The microphone is granted up front because the test can't tap the system prompt.
- `--no-uninstall` is required. Without it `flutter test` uninstalls the app when the
  test ends, which deletes every note, the clip copy and the AI model on that
  simulator.
- The first run downloads the speech model and Gemma 4 E2B, so the test allows up to
  45 minutes for "Tap to start".
- Setup shows only on the app's first launch on that simulator. Later runs start at
  the tabs and run the rest of the test.

## Where things are

```
lib/
├── main.dart                   startup: log, old-recording import, services, app
├── screens/                    splash and setup, the 4 tabs, New Note, Recording,
│                               Summary, transcript, Entries, lists, topic by voice
├── widgets/parts.dart          the design's shared parts (rows, buttons, sheets)
├── app_services.dart           what every screen reads (store, speech, engine, player)
├── recording_session.dart      one note being recorded: checks, pause, calls, save
├── recording_control.dart      the lock-screen and notification Stop control
├── cloud_backup.dart           keeps notes out of phone cloud backups
├── note_book.dart              lists, topics, note details, edits, undo log (database)
├── note_book_schema.dart       the step 3 tables (database version 2)
├── note_models.dart            lists, topics, pulled items, topic results, lines
├── note_writers.dart           summary and title writer seam; topic-by-voice writer
├── note_playback.dart          plays a note's audio from any moment
├── transcript_edits.dart       a fixed line re-checks the topics and items it proved
├── topic_voice.dart            say a topic, get a name and meaning
├── model_readiness.dart        background download and "Getting ready" percent
├── feed_transcriber.dart       dev only: a saved clip copy in place of the mic
├── entry_screen.dart           dev screen: record, live checkmarks, Replay a saved note
├── coverage_engine.dart        what a check returns and how it is applied
├── engines/reread_engine.dart  each check re-reads the whole entry in a fresh chat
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
├── design_tokens.dart          the design's colors, type and spacing
├── app_theme.dart              the app theme built from the tokens
├── design_parts.dart           the dev screen's parts
└── diag_log.dart               on-device log
```

## Saved notes

Every recording is kept as its own note. Nothing is overwritten.

```
<files>/notes/<note-id>/audio.wav        16 kHz, 16-bit, mono WAV, written once
                        sentences.json   recognizer sentences with their times
                        words.json       each word with when it was spoken
                        followup-<n>.wav each follow-up recorded from Summary, plus
                                         its own -sentences.json and -words.json
```

- Deleting a note in the app hides it from Entries. Its folder and audio stay on disk.
- Notes, the database and the log are kept out of Google auto-backup and iCloud
  backup. `CloudBackup.setAllowed` lets them in; no screen calls it yet.
- `<files>` is the app's external files folder on Android (reachable with
  `adb pull`) and Application Support on iOS and macOS.
- The database (`fieldr.db`, in Application Support) lists the notes and each file's
  size and SHA-256. It never holds audio.
- On start, an old `last-entry.wav` (and `last-entry.json`) is **copied** into a note
  named "Imported recording", then checked by size and hash. The originals stay
  where they are. The same file is never imported twice.
- Replay lists the saved notes and replays the one you pick.

## Status

The capture loop works: streaming transcription, live coverage checkmarks with proof
quotes, and an end-of-entry report of what got missed. Every recording is saved as a
note, and Entries searches what was said. The AI-written summary and follow-up
extraction are not built yet.

## Licence

Not yet chosen — the repo has no LICENSE file, which means all rights reserved until
one is added.

- [Gemma 4 E2B](https://huggingface.co/google/gemma-4-E2B-it) is Apache 2.0.
- The speech model is downloaded from the
  `csukuangfj/sherpa-onnx-nemo-streaming-fast-conformer-transducer-en-480ms-int8`
  repo, which states no licence. Its licence must be confirmed before any release.
