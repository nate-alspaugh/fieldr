# Field Note — Architecture

A voice executive-function layer for field workers. **v1 niche:** individual
industrial B2B field-sales reps (truck/trailer, heavy equipment, tire, HVAC).

> Talk through your visit. It catches the follow-ups so you never lose a deal to a
> dropped ball, checks you covered what you meant to, and remembers everything so
> you (and, if you want, your manager) can find it later.

**v1 is the phone app only.** Fully on-device. One-time model download over wifi at
setup, then no network for the rest of its life. The web portals are v1.1 and need a
server, which v1 deliberately does not have.

Last checked: 2026-10-22 · working tree on `nate-alspaugh/tacoma-v1`

---

## The two nouns

Everything in this codebase is built around two words. Use them in code, UI, and
conversation.

| Noun | What it is | Where it lives |
|---|---|---|
| **Entry** | One recording. The rep talks through a visit they just finished, alone in the truck, push-to-record. | `lib/entry_screen.dart` |
| **Coverage checklist** | The list of things the rep *meant* to cover on that visit. Authored before the entry. | `lib/coverage_checklist.dart` |

The app's whole job is diffing those two: intent against what actually happened.

Not ambient recording. Not the customer conversation. A post-visit debrief by the rep.

---

## How an entry runs

```
 AUTHORING TIME (nobody is waiting)
┌──────────────────────────────────────────────────┐
│ CoverageChecklist                                │
│   id · name · items[]                            │
│     └─ ChecklistItem                             │
│          label      shown in the UI              │
│          criteria   what covering it sounds like  │
│          examples[] real phrasings a rep uses     │
└───────────────────────┬──────────────────────────┘
                        │  ChecklistSource
         ┌──────────────┼──────────────┐
    BuiltIn(now)   Json(v1 user)  Portal(v1.1)
                        │
 ENTRY TIME ────────────┼─────────────────────────────────────────
                        ▼
┌────────┐  PCM16   ┌──────────────────┐  text   ┌──────────────────┐
│  mic   │ ───────► │ sherpa-onnx      │ ──────► │ EmbeddingGemma 2 │
│ record │ 16kHz    │ streaming        │         │ text-270m        │
│ mono   │          │ zipformer        │         │ cosine vs each   │
└────────┘          │ + endpointing    │         │ item's anchors   │
                    └──────────────────┘         └────────┬─────────┘
                                                          │ ≥ threshold
                                                          ▼
                                                   ✓  ✓  ☐  live ticks
                                                          │
                                                          ▼
                                           ┌──────────────────────────┐
                                           │ END OF ENTRY             │
                                           │ "You never covered       │
                                           │  Locked a next-visit     │
                                           │  date"                   │
                                           └──────────────────────────┘
```

The live ticks are satisfying. **The miss report is the product.** A checkmark
appearing is pleasant; a missed follow-up is what loses a deal, and a miss is only
knowable once the rep stops talking.

---

## Layers

| Layer | Files | Swappable? |
|---|---|---|
| Checklist data | `coverage_checklist.dart`, `checklist_source.dart` | source is a seam |
| Speech → text | `transcriber.dart`, `sherpa_transcriber.dart` | yes, `Transcriber` |
| Text → coverage | `coverage_matcher.dart` | yes, `CoverageMatcher` |
| Model delivery | `model_store.dart`, `model_config.dart` | — |
| UI | `entry_screen.dart` | — |
| Wiring, logs | `main.dart`, `diag_log.dart` | — |

### The two seams that matter

`Transcriber` (`lib/transcriber.dart:3`) exposes a transcript, a listening flag, and
init/start/stop. Nothing downstream knows which engine produced the words. That seam
is why replacing ML Kit with sherpa-onnx was an addition, not a rewrite.

`CoverageMatcher` (`lib/coverage_matcher.dart:9`) takes a transcript plus a checklist
and returns `index → evidence snippet` for everything covered. An LLM matcher can sit
beside the embedding one without the screen knowing.

Both seams currently speak `String`. If a future matcher wants to score audio
directly — EmbeddingGemma 2's 740m bundle puts audio and text in one vector space —
these signatures are what would need to change first. Noted deliberately so the text
assumption is a decision, not an accident.

---

## Speech recognition

`SherpaTranscriber` (`lib/sherpa_transcriber.dart:12`).

`record` streams 16 kHz mono PCM16 with echo cancellation and noise suppression on
(`lib/sherpa_transcriber.dart:91-96`). Each chunk is converted to normalised floats and
fed to a streaming Zipformer transducer; the decode loop runs while the recognizer is
ready, and on an endpoint the hypothesis is committed and the stream reset
(`lib/sherpa_transcriber.dart:126-142`).

Why this engine:

- **Streaming, not windowed.** Transducer models emit words as frames arrive. Offline
  models (Whisper, Moonshine, Parakeet) need a fixed 5 s or 30 s clip, which puts a
  floor under tick latency.
- **Bundleable and ours.** 45 MB of ONNX files from Hugging Face. No Google service,
  no device gating, no AICore.
- **Word timestamps.** `OnlineRecognizerResult` carries `tokens` and `timestamps`,
  which the matcher does not use yet but should: windowing by utterance instead of by
  character count would sharpen the match.

**Replaced:** ML Kit GenAI speech recognition. Its model ships through the Android OS
rather than the APK, so it could not work on a phone that had never been online — and
its good ("Advanced") mode is limited to Pixel 10 and 11. Removing it let `minSdk`
drop from 31 to 26 (`android/app/build.gradle.kts`, line 19), since API 31 was ML Kit's
floor, not ours.

---

## Coverage matching

`EmbeddingCoverageMatcher` (`lib/coverage_matcher.dart:23`).

Each checklist item is embedded once as several anchors — its `criteria` plus every
entry in `examples[]` — with `TaskType.retrievalDocument`
(`lib/coverage_matcher.dart:83-86`). Every pass embeds a trailing window of the live
transcript with `TaskType.retrievalQuery` (`lib/coverage_matcher.dart:108-112`) and
takes the best cosine against any of that item's anchors
(`lib/coverage_matcher.dart:120-124`).

Multiple anchors per item is the point. A rep says "worked out the money side," not
"raised financing options." One formal phrasing is a weak target; several colloquial
ones are a much better one.

Scores are **sticky** — each item keeps its running maximum, so a point stays covered
once it crosses the bar. Cosine cannot invent similarity to something never said, so
pre-emptive checkmarks are structurally impossible.

**Tuning knobs**, both in `lib/model_config.dart`:
- `coverageThreshold = 0.6` (line 33) — the cosine bar
- `coverageWindowChars = 220` (line 35) — how much trailing transcript each pass embeds

The matcher also runs a calibration mode (`lib/coverage_matcher.dart:34`) that scores
every item every pass and never latches a tick, for reading the raw score curve.

### The threshold is not yet calibrated

0.6 was tuned against Gecko 110M. EmbeddingGemma 2 produces vectors in a **different
embedding space**, so that number carries no meaning here. The number to tune on is
not raw cosine but the *gap* between a covered item's score and the best uncovered
item's — that gap is what makes a threshold reliable. Watch the `FNEMBED` lines
(`lib/coverage_matcher.dart:135`).

---

## Models and offline behaviour

| Model | Size | Source |
|---|---|---|
| sherpa streaming zipformer en 20M (int8 encoder + joiner, fp32 decoder, tokens) | 45.21 MB | `model_config.dart:15` |
| EmbeddingGemma 2 text-270m `.litertlm` | 165 MB | `model_config.dart:7` |
| **setup download** | **210.21 MB** | once, over wifi |
| engine weight cache, written on first load | 71 MB | app cache dir |

`ModelStore.ensure` (`lib/model_store.dart:31`) downloads to the app support
directory, writes to a `.part` file and renames on success, and skips anything already
present. Re-running after a failed download resumes from nothing rather than from a
corrupt file.

EmbeddingGemma 2 is a single `.litertlm` that carries its own tokenizer, so
`flutter_edge_ai_embeddings` is not a dependency. `LiteRtEmbeddingBackend` is
registered with `requireWeightCache: true` (`lib/main.dart:13`) so a failed weight
cache fails loudly instead of silently costing ~290 MB of extra memory.

Both models are Apache 2.0 and ungated on Hugging Face. EmbeddingGemma 2's model card
additionally requires deployments to follow Google's
[Gemma Prohibited Use Policy](https://ai.google.dev/gemma/prohibited_use_policy) — your
code licence does not cover the weights, and users inherit that policy.

**After setup there are no network calls.** Every URL in `lib/` is install-time.

### Platform reality

The embedder runs on **CPU**. For these `.litertlm` bundles the engine does not apply
`preferredBackend`, and the NPU path only covers Qualcomm and Intel targets — Google
publishes Tensor G5/G6 bundles, but the Flutter engine refuses non-Qualcomm,
non-Intel NPU bundles. So on a Pixel this is CPU, and asking for GPU is a no-op.

`libLiteRtLm.so` ships for arm64 only. 32-bit phones would get speech recognition but
no matcher. Every current Android phone is arm64; the app is effectively arm64.

---

## Monorepo layout

**Target:**

```
fieldr/
├─ architecture.md
├─ apps/
│  ├─ mobile/        Flutter — capture + all on-device AI      ← v1
│  ├─ web-rep/       React — rep portal, reads entries         ← v1.1
│  └─ web-manager/   React — manager view of extracts          ← v1.1
├─ packages/
│  └─ contracts/     shared data shapes (checklist, entry)
└─ server/           sync + auth                                ← v1.1
```

**Today:** the Flutter app is still at the repo root (`lib/`, `android/`, `ios/`,
`pubspec.yaml`). The move into `apps/mobile/` is mechanical but touches every path, so
it should happen before the repo grows, not after.

### Why Flutter for mobile, React for web

The original reason for Flutter over React Native is obsolete. The design doc rejected
RN because it would force "a Whisper-ASR + text-LLM two-stage pipeline instead of the
audio-native single pass" — and a two-stage pipeline is exactly what this app does.

The reasons that hold today:

- **Embedding models.** react-native-executorch publishes MiniLM-family and LFM2.5
  embedders; EmbeddingGemma is not among them. RN would mean a materially weaker
  matcher.
- **Streaming ASR.** The main RN option wraps Android's `SpeechRecognizer`, whose
  per-utterance restart seams this project already fought and escaped.
- **Gemma 4 does work in RN** — executorch added it — so the LLM half is not the
  problem. The embedder and the mic are.

The web apps only *read* what the phone produced, so they need no AI and share a data
contract with the phone, not code.

### What runs where

| Surface | AI on device? | Needs the server? |
|---|---|---|
| Mobile app | all of it | no |
| Rep web portal | none | yes |
| Manager portal | none | yes |

A server breaks "nothing leaves the phone." When the portals ship, that promise
becomes "your notes stay on your phone until you choose to share them," and
third-party customer data in a cloud needs an explicit data-handling statement.

---

## State of the build

### Working

- Streaming on-device speech recognition, no Google dependency
- Live coverage ticks against a checklist, EmbeddingGemma 2
- End-of-entry miss report
- Checklists that round-trip through JSON and load from an authored source
- Download-once, offline-after model delivery

### Not built

| Gap | Note |
|---|---|
| **Follow-up extraction** | `FollowUp` (`lib/coverage_checklist.dart:88`) is a data class nothing constructs. This is the pillar with proven demand. |
| **Persistence** | No database. Nothing survives closing the app. |
| **Searchable recall** | Needs persistence first. |
| **Checklist authoring UI** | The shape accepts authored checklists; there is no screen to write one. |
| `Coverage.unsure` | Declared (`lib/coverage_checklist.dart:3`), rendered in `entry_screen.dart`, never assigned. Nothing currently produces an uncertain verdict. |
| **Real signing key** | Release builds use debug keys (`android/app/build.gradle.kts`, line 29). Must be fixed before anyone installs, or they will have to uninstall later and lose data. |

### Never run on a phone

As of this writing the app has been built but not executed on a device. Unknown:
tick latency on real hardware, transcription quality on in-car audio, and the correct
threshold.

---

## Phases

**Phase 1 — calibrate.** Run on a Pixel. Read the score curve, set a real threshold,
confirm sherpa transcribes in-car audio acceptably.

**Phase 2 — follow-ups.** Gemma 4 E2B over the finished transcript. Its URL is already
in `lib/model_config.dart:30`. This is the headline feature.

**Phase 3 — save and search.** Local database, an entry list, search. Where
"remembers everything" becomes true.

**Phase 4 — authoring and degraded states.** A screen to write a checklist, and make
`Coverage.unsure` reachable.

**Parked:** "Your Day" — tasks with the LLM helping prioritise, strategise, and prep
for visits. A different product surface; needs Phase 2 and 3 first.

**v1.1:** server, rep portal, manager portal, auth.

---

## Open questions

- **Threshold and the score gap.** Unanswered until it runs on a phone.
- **In-car accuracy.** The 20M model is small. Larger streaming Zipformers exist in
  the same Hugging Face collection if it is not good enough.
- **Is the live tick worth its cost?** It is the single most expensive requirement in
  the project and drives every hard tradeoff here. If the end-of-entry miss report
  does the job alone, the engine choice stops mattering and v1 ships much sooner.
  Testable with three real debriefs.
- **Willingness to pay** — does coverage or follow-ups lead the pitch?
- **Manager-mode shape** — the minimum view that satisfies a manager's demand for
  visibility without integrating into the dealership CRM.

---

## Running it

```bash
flutter devices
flutter run --release
```

First launch downloads 210 MB over wifi. After that it works with no signal.

Diagnostics are written to the app support directory and echoed to the console:

```bash
adb exec-out run-as com.fieldnote.field_note_capture cat files/fieldnote.log
```

Prefixes: `FNMODEL` download, `FNASR` speech, `FNEMBED` matching, `FNMATCH` errors.
