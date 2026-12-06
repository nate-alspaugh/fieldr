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

First launch shows the welcome, then six setup steps:

1. Your name and sign-off (the sign-off starts as your first name).
2. Work email (only its domain is kept, to spot teammates), where your day starts
   (typed, or "Use where I am now"; a typed street address gets its map position from
   the phone's address lookup), and work hours.
3. One screen that asks for the microphone, contacts, calendar, location and
   notifications together. Each one that is off shows what stops working, with
   Try again, or Open settings once the phone stops asking.
4. "Download now on Wi-Fi?". The speech model and Gemma 4 E2B (about 2.6 GB) download
   in the background; Record shows "Getting ready… NN%" until they are in. After
   that, fully offline.
5. Contact sync (the Directory's sync flow; "Skip for now" leaves it for later).
6. The calendar for visits.

Tap the avatar on Your Day for Settings: profile, calendar, contacts (add from or push
to the phone's contacts, retry contact access), briefs (on or off, Morning Brief and End
of Day times), phone access (each permission's state, with the same Try again or Open
settings), backup and phone cloud backup.

## Dev builds

| Define | What it does |
|---|---|
| `FN_DEV=true` | opens the old dev screen (Set up, Record, Replay a saved note) instead of the app |
| `FN_LAB=true` | the dev screen, then feeds fixed transcripts to the engine |
| `FN_MAC_REPLAYS=<n>` | the Mac replay run below |
| `FN_FEED_WAV=<file>` | Record streams `<files>/<file>` (a copy of a saved clip) in place of the mic, for emulators whose mic hears nothing. Pause does nothing in this mode |
| `FN_AUTO_NOTES=<a.wav,b.wav>` | skips setup, then records one note per listed clip copy in `<files>` on the default list through the real Recording and Summary screens, waits for the summary, and holds it `FN_AUTO_HOLD_SECONDS` (default 15). Logs the day and section each of the note's tasks landed on (`FNDAY`). Quits after the last one on a Mac |
| `FN_CALENDAR=<name>` | on start, if no calendar is chosen yet and calendar access is already granted, picks the phone calendar with that name for visits. For test runs that skip setup |
| `FN_AUTO_PREP=true` | with `FN_AUTO_NOTES`: after the last note, waits for the worth-remembering job, opens Visit Prep for the newest open visit, logs what it shows (`FNPREP`) and saves `prep-shot.png` (top) and `prep-shot-end.png` (scrolled to the end) in `<files>` |
| `FN_AUTO_PAGES=true` | with `FN_AUTO_NOTES`: after each note, opens the page of each of its call, message and order tasks, waits for the AI draft, and logs it (`FNPAGE`) |
| `FN_REP_NAME=<name>` | with `FN_AUTO_NOTES`: sets the rep's name that drafts are signed with |
| `FN_WRONG_WEEKDAY=true` | with `FN_AUTO_NOTES`: shifts the weekday of every day the AI names by one, to show the app's weekday check flag it ("Check the day") |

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
A `dev-directory.json` in the app folder seeds an empty Directory once, through the
same business spotting as a contact sync. A `dev-phone-contacts.json` there stands in
for the phone's contacts (read and pushed to), so a Mac run never touches the Mac's
own Contacts. `--dart-define=FN_NO_LOOKUP=true` turns off the online address lookup.
Its files live in
`~/Library/Containers/com.fieldnote.fieldNoteCapture/Data/Library/Application Support/com.fieldnote.fieldNoteCapture/`.
Put a copy of `gemma-4-E2B-it.litertlm` and a copy of the clip (as `last-entry.wav`)
there first. The Mac build never downloads the AI model.

## iPhone smoke test (simulator on this Mac)

`integration_test/iphone_smoke_test.dart` drives the app itself: splash, setup
(welcome, name, work, "Allow all", "Download now", "Skip for now" on contacts,
"Finish setup"), New Note on the default list, Recording,
Finish note, then Summary. Recording hears a copy of a saved clip through
`FN_FEED_WAV`, not the mic. The test only reads that copy. It never opens your saved
recordings.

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

- `xcrun simctl boot` runs the simulator without a window. Run `open -a Simulator`
  to watch it.
- `cp` makes a copy. Use any 16 kHz mono WAV the app saved, such as a note's
  `audio.wav` from the Mac test build's folder above. The copy goes in the app's files
  folder on the simulator, named `smoke-clip.wav`.
- The microphone, contacts, calendar and location are granted up front because the
  test can't tap the system prompts. `simctl` can't grant notifications, so answer
  that one prompt on the simulator screen (`open -a Simulator`) when setup asks.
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
├── screens/                    splash, setup, Settings, the 4 tabs, Your Day, Add to Your
│                               Day, Pick a Day, Nearest first, calendar choice,
│                               task pages, Visit Prep, Morning Brief, End of Day,
│                               New Note, Recording, Summary, transcript, Entries,
│                               lists, topic by voice, Directory, sync and CSV
│                               import, client and contact, backup and restore
├── widgets/parts.dart          the design's shared parts (rows, buttons, sheets)
├── app_services.dart           what every screen reads (store, speech, engine, player)
├── profile.dart                name, sign-off, work domain, start, work hours
├── phone_access.dart           the five phone permissions and their states
├── recording_session.dart      one note being recorded: checks, pause, calls, save
├── recording_control.dart      the lock-screen and notification Stop control
├── cloud_backup.dart           keeps notes out of phone cloud backups
├── backups.dart                Back up to Files and Restore: saving to and picking from Files
├── backup.dart                 makes the backup file and checks every file in it;
│                               restore adds only what is missing
├── backup_tar.dart             reads and writes the backup's tar file
├── note_book.dart              lists, topics, note details, edits, undo log (database)
├── note_book_schema.dart       the step 3 tables
├── note_models.dart            lists, topics, pulled items, topic results, lines
├── note_writers.dart           summary and title writer; topic-by-voice writer
├── live_tasks.dart             tasks during a note: when to ask, Pulled so far, save
├── judge_gate.dart             one AI turn at a time across checks and writers
├── dev_auto_notes.dart         dev only: replays clip copies through the screens,
│                               then opens each task page (FN_AUTO_PAGES)
├── note_playback.dart          plays a note's audio from any moment
├── transcript_edits.dart       a fixed line re-checks the topics and items it proved
├── topic_voice.dart            say a topic, get a name and meaning
├── model_readiness.dart        background download and "Getting ready" percent
├── feed_transcriber.dart       dev only: a saved clip copy in place of the mic
├── entry_screen.dart           dev screen: record, live checkmarks, Replay a saved note
├── coverage_engine.dart        what a check returns and how it is applied
├── engines/reread_engine.dart  each check re-reads the whole entry in a fresh chat;
│                               topics, tasks after a sentence end, running summary
├── tasks.dart                  task kinds, buckets, the AI's task lines, Pulled so far
├── task_calendar.dart          the calendar the AI picks days from, weekday check
├── people.dart                 people, their phone-contact card and the name shortlist
├── directory.dart              businesses, map positions, miles, visit counts
├── directory_store.dart        people, businesses and note links in the database
├── directory_rules.dart        business spotting, push diff, CSV columns, Pinned
├── directory_book.dart         contacts in and out, places, someone new, companies
├── phone_contacts.dart         the phone's contacts (and the dev stand-in file)
├── places.dart                 online address lookup first, then GPS or a pin
├── remembered.dart             facts worth remembering, client tips, brief times
├── remember_writers.dart       worth remembering: an idle-time job after each note that
│                               keeps facts with the note and words they came from; tips
├── visit_prep.dart             Visit Prep: last time, open tasks, tips, worth remembering
├── call_reminders.dart         "Cover on this call" reminders from other notes
├── briefs.dart                 Morning Brief and End of Day content rules, leave-by,
│                               driving miles, when a brief shows on open
├── brief_desk.dart             loads both briefs and hands the next week to the phone
├── local_brief_notices.dart    the phone's scheduled notifications for the briefs
├── clients.dart, client_notes.dart  which business a task or note belongs to
├── remembered_store.dart       facts, tips, brief times and seen briefs in the database
├── task_store.dart             tasks and their source notes in the database
├── task_drafts.dart            task-page drafts: prompts, tone rewrites, order
│                               fields kept only when said, word-by-word writing
├── hand_off.dart               opens the dialer, Messages, Mail or Maps
├── your_day.dart               a day's sections (Up next, Later, Anytime, Done,
│                               Overdue), row wording, getting-started steps
├── visit_calendar.dart         phone calendars, events and their times, links
├── calendar_store.dart         the chosen calendar and the visit-to-event links
├── calendar_sync.dart          two-way sync of app-made visits with the phone
├── phone_calendar.dart         the phone's calendar (Android and iPhone)
├── nearest_order.dart          Nearest first: order, new times, miles saved
├── visit_places.dart           a visit's business, address and map position
├── whereabouts.dart            where the phone is, for miles and Nearest first
├── say_a_task.dart             "Hold and say it": one sentence through the task check
├── engine_choice.dart          which engine the app runs
├── judge_model.dart            loads Gemma 4 E2B on the device
├── lab.dart                    dev mode: feeds fixed transcripts (FN_LAB)
├── entry_archive.dart          saved notes: database rows + one folder per note
├── app_paths.dart              where files live on each platform
├── transcriber.dart            the speech seam
├── sherpa_transcriber.dart     mic -> PCM -> streaming ASR
├── mic_stream.dart             keeps mic audio 16 kHz mono, whatever format the mic opens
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
  backup. The Phone cloud backup switch in Settings lets them in.
- `<files>` is the app's external files folder on Android (reachable with
  `adb pull`) and Application Support on iOS and macOS.
- The database (`fieldr.db`, in Application Support, version 7) lists the notes and each file's
  size and SHA-256. It never holds audio. It also holds tasks, which note each task
  was said in (with the exact words and when), people and businesses. Each task has a day,
  a time or Anytime, a status (open, done, dismissed), how it got done (ticked, visit recorded, sent or
  called), notes, and for call, message and order tasks the saved draft, the order form
  and when the rep last opened Mail, Messages or the dialer.
  It also keeps facts worth remembering about a person or a business, each linked to
  the note and the words it came from, client tips with the notes they were written
  from, the brief times, and which brief was seen on which day.
- Visits the app puts in the phone's calendar are linked by event id. Only those
  events are read back: a move there moves the visit, a delete there takes the
  visit off Your Day (with Undo). Events the app did not make are never touched.
  A visit with no link yet takes an event the app made ("Added by fieldr" in its
  notes) with the same title and start, such as one from before a restore, instead of
  adding a second one.
- Back up to Files (Settings) puts every note file and the database in one `.tar`
  file, with each file's size and SHA-256. Restore from a backup checks them all,
  then adds only notes not already here (matched by their audio's hash). It never
  replaces or removes a file. A note whose id is already taken comes in as
  `<note-id>-restored-<n>`. It brings back lists, the Directory, tasks, facts and tips,
  but not the chosen calendar, visit-to-event links or seen briefs, which belong to
  the old phone.
- On start, an old `last-entry.wav` (and `last-entry.json`) is **copied** into a note
  named "Imported recording", then checked by size and hash. The originals stay
  where they are. The same file is never imported twice.
- Replay lists the saved notes and replays the one you pick.

## Status

The capture loop works: streaming transcription, live coverage checkmarks with proof
quotes, live tasks with proof quotes ("Pulled so far"), and an end-of-entry report of
what got missed. Every recording is saved as a note, with its tasks. Tasks land on
Your Day (the Today tab) on the day they were said for; the rep adds more by voice or
by hand, ticks them done, and plans any day ahead. Visits go into the calendar the
rep chose and follow moves made there; Nearest first reorders today's visits by
straight-line distance. Entries searches what was said.
Visit rows open Visit Prep: the last note's summary, open tasks, tips written from
the client's notes, and facts worth remembering, each linked to its note. The
Morning Brief and End of Day come as phone notifications at set times (7:30 AM and
5:30 PM by default) and on the first open in the morning or after 5 PM. "Leave by"
uses straight-line miles from the start place at 30 mph plus 10 minutes. Brief times live
under Settings (the avatar on Your Day).

## Licence

Not yet chosen — the repo has no LICENSE file, which means all rights reserved until
one is added.

- [Gemma 4 E2B](https://huggingface.co/google/gemma-4-E2B-it) is Apache 2.0.
- The speech model is downloaded from the
  `csukuangfj/sherpa-onnx-nemo-streaming-fast-conformer-transducer-en-480ms-int8`
  repo, which states no licence. Its licence must be confirmed before any release.
