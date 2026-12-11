# fieldr

On-device voice capture, live topic tracking, and follow-up extraction for field sales reps. Built with Flutter, `sherpa-onnx` streaming ASR, and `Gemma 4 E2B` running locally via LiteRT-LM.

Talk through a customer visit in the truck. As you speak, `fieldr` ticks off your talking points with verbatim proof quotes, pulls follow-up tasks onto Your Day, drafts your texts and emails, and builds Visit Prep for the next time you stop by. After a one-time model download on Wi-Fi, everything runs offline on the phone with zero cloud calls.

<table>
  <tr>
    <td align="center" width="20%">
      <img src="docs/screenshots/recording.png" alt="Live recording screen" width="180" /><br />
      <sub><b>Live recording</b></sub>
    </td>
    <td align="center" width="20%">
      <img src="docs/screenshots/summary.png" alt="Visit summary screen" width="180" /><br />
      <sub><b>Visit summary</b></sub>
    </td>
    <td align="center" width="20%">
      <img src="docs/screenshots/your-day.png" alt="Your Day screen" width="180" /><br />
      <sub><b>Your day</b></sub>
    </td>
    <td align="center" width="20%">
      <img src="docs/screenshots/message-draft.png" alt="Pre-drafted follow-up message" width="180" /><br />
      <sub><b>Follow-up draft</b></sub>
    </td>
    <td align="center" width="20%">
      <img src="docs/screenshots/visit-prep.png" alt="Visit Prep screen" width="180" /><br />
      <sub><b>Visit prep</b></sub>
    </td>
  </tr>
</table>

## System Architecture

```mermaid
flowchart TD
  Mic["Mic PCM stream (lib/mic_stream.dart)<br/>16 kHz mono normalization"] --> ASR["Streaming ASR (lib/sherpa_transcriber.dart)<br/>sherpa-onnx NeMo FastConformer int8"]
  ASR --> Timeline["Spoken timeline<br/>word-level millisecond timestamps"]
  ASR -->|onSentence endpoint| Session["RecordingSession (lib/recording_session.dart)<br/>coalescing + filler skip"]
  Session --> Gate["JudgeGate (lib/judge_gate.dart)<br/>single-session mobile GPU serializer"]

  Gate --> TopicPass["Pass 1: Live topic check (Gemma 4 E2B)<br/>fresh-context re-read of uncovered items"]
  TopicPass --> QuoteGuard["Deterministic quote & overlap guards<br/>Quotes.verbatimFrom + timestamp snap"]
  QuoteGuard --> UI["Immediate live UI checkmarks"]

  Session --> CueGate{"0ms task-intent gate<br/>LiveTasks.hasTaskCue"}
  CueGate -->|cue matched| Gate
  Gate --> TaskPass["Pass 2: Live task extraction (Gemma 4 E2B)<br/>dedupe + in-place task refinement"]
  TaskPass --> CalendarCheck["Deterministic calendar & entity guards<br/>TaskCalendar weekday check + Directory match"]

  Session -->|on Finish| Polish["Post-recording pipeline (lib/note_writers.dart)<br/>ASR transcript polish + summary + company match"]
  Polish --> Store["Local SQLite v7 + immutable WAV archive<br/>SHA-256 verified, offline-first"]
  Store --> Prep["Your Day, Visit Prep, Drafts, Morning Brief"]
```

## AI Engineering Highlights

### 1. Dual-Model On-Device Pipeline (100% Offline)
- **Streaming speech recognition:** `sherpa-onnx` running an int8 streaming NeMo FastConformer Transducer (`480ms` chunking) with custom endpointing tuned for natural field speech pauses (`lib/sherpa_transcriber.dart`).
- **On-device LLM inference:** `Gemma 4 E2B` running locally on mobile GPU via `flutter_edge_ai_litertlm` (`lib/judge_model.dart`, `lib/model_config.dart`).
- **Platform audio hardening:** Android devices can open the mic in stereo or ramp up aggressive AGC/AEC that clips opening syllables. `lib/mic_stream.dart` normalizes any input stream to 16 kHz mono PCM, disables `echoCancel`/`noiseSuppress`, and starts mic capture in parallel with session setup so early words are never dropped.

### 2. Mobile GPU Scheduling and Live Latency
- **Single-session GPU serialization (`lib/judge_gate.dart`):** On-device mobile GPUs thrash or OOM under concurrent LLM sessions. Every inference call in the app (live topic checks, live task extraction, post-note polish/summary, draft writing, and idle-time memory extraction) routes through `JudgeGate`.
- **Sentence-boundary coalescing (`lib/recording_session.dart`):** Early prototypes polled on partial transcripts every 250ms, saturating the GPU with redundant prompts. Moving live checks to ASR `onSentence` endpoints with coalescing and filler-only filtering keeps live ticks snappy (~1.5 to 2.5s after speaking on Pixel 9 Pro).
- **Decoupled two-stage checks with a 0ms task gate (`lib/live_tasks.dart`):** Running a large task-extraction prompt on every sentence starved topic checkmarks and produced past-tense false positives. Splitting Pass 1 (topics-only, emitted to the UI immediately) from Pass 2 (gated behind a 0ms regex cue check `LiveTasks.hasTaskCue`, plus a safety-net pass on Finish) cuts live latency and prevents recap sentences from turning into bogus tasks.

### 3. Deterministic Grounding Over Prompt-Only Trust
Small 2B on-device models are fast and private, but unreliable if treated as unconstrained text generators. `fieldr` pairs compact prompts with deterministic verification layers:
- **Verbatim proof-quote grounding (`lib/coverage_engine.dart`, `lib/spoken_timeline.dart`):** Every checked topic, extracted task, and remembered client fact must resolve to a verbatim quote span in the transcript. `Quotes.verbatimFrom` falls back to normalized token-span matching (handling spoken number words, contractions, and skipped fillers) and snaps each hit to its exact audio millisecond for instant tap-to-play verification.
- **Deterministic guards instead of an LLM veto (`lib/engines/reread_engine.dart`):** A second skeptical `YES/NO` LLM verification pass caused small-model false rejections on valid hits and doubled latency. Replacing it with 0ms deterministic quote quality and overlap guards (`isUsableQuote`, `dropCollidingQuotes`) eliminated false vetoes while keeping precision high.
- **In-place live task refinement (`lib/live_tasks.dart`, `lib/tasks.dart`):** When a rep mentions a follow-up in one sentence and adds the day or time in the next, `LiveTasks` refines the existing in-recording task instead of creating duplicates, with anchored positional pipe parsing (`TaskLines`) to handle minor small-model formatting slips without accepting unlabelled noise.
- **Calendar, company, and transcript guards (`lib/task_calendar.dart`, `lib/note_writers.dart`):** Verifies LLM-selected dates against real calendar weekdays (flagging `"Check the day"` on mismatches), filters generic words like `"trucking"` out of company shortlists so unrelated businesses are never false-matched, and runs a post-Finish transcript polish pass (`polishLines`) before title, summary, and company resolution.

### 4. Real-Audio Evaluation Harness
Prompt tweaks on small local models are easy to overfit against toy strings. `fieldr` includes an automated replay harness (`lib/dev_auto_notes.dart`, `lib/feed_transcriber.dart`) that feeds real recorded 16 kHz WAV clips through the live streaming ASR and Gemma 4 E2B pipeline on Mac Metal GPU or iOS Simulator:
- Emits structured telemetry logs per run: speech-to-tick latency (`FNSPEECHLAG`), extracted task accuracy and timing (`FNTASK`), calendar bucket routing (`FNDAY`), transcript polish diffs (`FNPOLISH`), Visit Prep output (`FNPREP`), and AI message/order drafts (`FNPAGE`).
- Pairs with 437 automated unit and widget tests across `test/` covering engines, quote matching, SQLite stores, calendar sync, backups, screens, and deterministic retina screenshot rendering (`test/design_shots_test.dart`).

### 5. Local-First Privacy and Field UX
- **Immutable note archive:** Every recording is stored as its own folder (`audio.wav`, `sentences.json`, `words.json`, and follow-up clips) indexed in SQLite (`fieldr.db`, schema v7) with file sizes and SHA-256 checksums (`lib/entry_archive.dart`, `lib/note_book.dart`).
- **Verified offline backups:** Full `.tar` export/restore checks every file's SHA-256 hash, deduplicates by audio hash, and never overwrites existing notes (`lib/backup.dart`). Notes stay excluded from Google/iCloud auto-backup unless explicitly enabled (`lib/cloud_backup.dart`).
- **Practical daily workflow:** Two-way native phone calendar sync for app-created visits (`lib/calendar_sync.dart`), straight-line `"Nearest first"` route reordering (`lib/nearest_order.dart`), Morning Brief with `"Leave by"` drive-time math (`lib/briefs.dart`), and one-tap handoff to Dialer, Messages, Mail, and Maps (`lib/hand_off.dart`).

## Stack

- **App:** Flutter (Android-first, with iOS simulator and macOS dev-eval support)
- **Speech-to-Text:** `sherpa_onnx` (NeMo FastConformer Transducer EN 480ms int8)
- **On-Device LLM:** `Gemma 4 E2B` via `flutter_edge_ai` + `flutter_edge_ai_litertlm`
- **Storage:** `sqflite` (SQLite v7) + immutable WAV/JSON file archive
- **Audio & Device:** `record`, `just_audio`, `flutter_contacts`, `geolocator`, `geocoding`, `flutter_local_notifications`

## Running the App

```bash
flutter devices
flutter run --release
```

On first launch, setup walks through profile/sign-off, work hours and starting address, permissions, a one-time Wi-Fi download of the speech model and Gemma 4 E2B (~2.6 GB), contact sync, and visit calendar selection. After the download finishes, the app runs completely offline.

## Testing and Real-Audio Evaluation

Run the automated test suite and static analysis:

```bash
flutter analyze
flutter test
```

### Real-Audio Mac Metal GPU Eval Harness

`macos/` is a dev-only harness for replaying saved 16 kHz mono WAV recordings through the live ASR + Gemma 4 E2B stack on a Mac before installing on a phone:

```bash
# Replay a batch of saved WAV clips through Recording -> Summary -> Tasks
flutter build macos --debug \
  --dart-define=FN_AUTO_NOTES=clip1.wav,clip2.wav \
  --dart-define=FN_DB_FILE=eval-run.db
```

Place `gemma-4-E2B-it.litertlm` and your test `.wav` copies in:
`~/Library/Containers/com.fieldnote.fieldNoteCapture/Data/Library/Application Support/com.fieldnote.fieldNoteCapture/`

### Dev Build Defines

| Define | What it does |
|---|---|
| `FN_DEV=true` | Opens the dev screen (Set up, Record, Replay a saved note) instead of the main app |
| `FN_LAB=true` | Feeds fixed transcripts directly to the coverage engine |
| `FN_MAC_REPLAYS=<n>` | Replays `last-entry.wav` `n` times on macOS, writes `fieldr.log`, and quits |
| `FN_DB_FILE=<name>.db` | Isolates a test run in its own SQLite database |
| `FN_FEED_WAV=<file>` | Streams a saved WAV copy in place of the microphone |
| `FN_AUTO_NOTES=<a.wav,b.wav>` | Skips setup, records one note per clip through the real Recording and Summary screens, and logs `FNDAY`/`FNTASK`/`FNPOLISH` |
| `FN_AUTO_PREP=true` | With `FN_AUTO_NOTES`, opens Visit Prep after the last note, logs `FNPREP`, and captures screenshots |
| `FN_AUTO_PAGES=true` | With `FN_AUTO_NOTES`, opens each generated call/message/order task page and logs AI drafts (`FNPAGE`) |
| `FN_CALENDAR=<name>` | Auto-selects the named phone calendar in test runs that skip setup |
| `FN_REP_NAME=<name>` | Sets the rep sign-off name used in drafted messages |
| `FN_WRONG_WEEKDAY=true` | Shifts AI-named weekdays by one day to verify the `"Check the day"` guard |
| `FN_NO_LOOKUP=true` | Disables online address lookup during offline dev runs |

### iPhone Simulator Smoke Test

`integration_test/iphone_smoke_test.dart` drives setup, recording (via `FN_FEED_WAV`), and summary end-to-end on the iOS Simulator:

```bash
SIM="fieldr step3 iPhone 17"
APP=com.fieldnote.fieldNoteCapture
xcrun simctl boot "$SIM"
flutter build ios --simulator --debug
xcrun simctl install "$SIM" build/ios/iphonesimulator/Runner.app
for p in microphone contacts calendar location; do
  xcrun simctl privacy "$SIM" grant $p "$APP"
done
FILES="$(xcrun simctl get_app_container "$SIM" "$APP" data)/Library/Application Support"
mkdir -p "$FILES"
cp "<a saved clip>.wav" "$FILES/smoke-clip.wav"
flutter test integration_test/iphone_smoke_test.dart -d "$SIM" \
  --dart-define=FN_FEED_WAV=smoke-clip.wav --no-uninstall
```

## Project Layout

```text
lib/
├── main.dart                     Startup, services wiring, and app entry
├── judge_gate.dart               Single-session mobile GPU serializer across all LLM jobs
├── judge_model.dart              On-device Gemma 4 E2B loader (LiteRT-LM)
├── engines/reread_engine.dart    Fresh-context topic coverage, live tasks, deterministic guards
├── coverage_engine.dart          Check results and Quotes.verbatimFrom proof-quote matching
├── live_tasks.dart               0ms task-intent gate, live PulledSoFar dedupe and refinement
├── tasks.dart                    Task models, TaskLines parser, and buckets
├── task_calendar.dart            Date resolution and deterministic weekday verification
├── task_drafts.dart              On-device email, text, call, and order form drafting
├── note_writers.dart             Post-Finish transcript polish, title/summary, company guard
├── remember_writers.dart         Idle-time extraction of client facts and visit tips
├── recording_session.dart        Live recording loop, sentence coalescing, pause/save
├── sherpa_transcriber.dart       Streaming NeMo FastConformer ASR wrapper
├── mic_stream.dart               16 kHz mono PCM normalization across devices
├── spoken_timeline.dart          Word-level millisecond timestamp index
├── entry_archive.dart            Immutable per-note audio and JSON folders
├── note_book.dart                Lists, notes, transcript edits, and SQLite access
├── directory*.dart               Contacts, business spotting, CSV import, push diff
├── calendar_sync.dart            Two-way native calendar sync for app-created visits
├── briefs.dart / visit_prep.dart Morning Brief, End of Day, and Visit Prep assembly
├── backup.dart / backup_tar.dart SHA-256 verified offline .tar backup and restore
├── design_tokens.dart            Color, typography (Figtree + GoogleSansCode), spacing tokens
└── screens/                      All app screens (Today, Record, Summary, Visit Prep, Briefs, Directory)
```

## Saved Notes Storage

Every recording is persisted once and never overwritten:

```text
<files>/notes/<note-id>/audio.wav        16 kHz, 16-bit, mono WAV
                        sentences.json   Recognizer sentences with timestamps
                        words.json       Per-word start/end timestamps
                        followup-<n>.wav Follow-up clips recorded from Summary
```

`<files>` maps to external app files on Android (`adb pull`) and `Application Support` on iOS/macOS.

## License and Models

No project license has been chosen yet (all rights reserved until a `LICENSE` file is added).

- [Gemma 4 E2B](https://huggingface.co/google/gemma-4-E2B-it): Apache 2.0
- Speech model: downloaded from `csukuangfj/sherpa-onnx-nemo-streaming-fast-conformer-transducer-en-480ms-int8` (verify model license before public distribution)
