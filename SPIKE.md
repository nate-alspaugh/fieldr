# The Spike

Goal: prove the riskiest bet in `field-note-design.md` **before** building v1 —
real-time, on-device audio understanding with Gemma 4 E2B. If this clears the bar,
v1 is local-first with real-time coverage. If it doesn't, we fall back to a cloud
audio path (the swappable interface is why that's a config change, not a rewrite).

Everything in `lib/spike/` is **throwaway glue**. The Flutter scaffold, `android/`,
and `pubspec.yaml` are keepers. Delete `lib/spike/` when the spike is done.

## The three questions

| # | Question | How this app answers it |
|---|----------|--------------------------|
| **0** | Does `flutter_gemma` load Gemma 4 E2B and **accept audio** on a real Android phone? | Tap **Load Gemma 4 E2B**, then **Record debrief** → if you get any result, audio works. |
| **1** | Is coverage + follow-up extraction **accurate** on real, noisy field audio? | Record 3 real debriefs; eyeball the green/orange/grey ticks + follow-ups + raw output. |
| **2** | Does an on-device pass feel **"right there"** (latency)? | The status line prints the pass time in ms. *(Mode 2, chunked — see below.)* |

## What I confirmed about the API (so you don't rediscover it)

- `flutter_gemma` **1.1.0** sends audio as a **discrete WAV blob** via
  `Message.withAudio(text:, audioBytes:)` — there is **no true streaming-audio API**.
  So "real-time" = **fast chunked passes**, not a token stream over live mic. This is
  exactly the design doc's "streaming vs chunked" open question, now answered: chunked.
- Gemma 4 E2B = `ModelType.gemma4`, **`.litertlm`** format (~2.4 GB), audio adapter
  required. Enable with `getActiveModel(supportAudio: true, preferredBackend: gpu)`.
- Audio works on **Android (full)**, **iOS device only** (Simulator is CPU-only, no
  audio), **desktop macOS/Windows/Linux** via FFI. **Not on web.**
- Native LiteRT-LM libs are fetched automatically by the package's Native-Assets hook
  at build time (already verified working on this Mac during `flutter test`).

## The model (already handled — no token needed)

The `litert-community/gemma-4-E2B-it-litert-lm` repo is **public, not gated** — no
Hugging Face token and no license click are required. The app loads the model two ways
(see `lib/spike/gemma_service.dart`):

1. **Preloaded over USB (default, instant):** the `gemma-4-E2B-it.litertlm` file
   (~2.59 GB) is pushed to the phone's app folder and loaded in place via `.fromFile()`.
   To redo it on a fresh device:
   ```bash
   # download once (public, no token):
   mkdir -p ~/models/gemma-4-E2B && curl -sL \
     https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/resolve/main/gemma-4-E2B-it.litertlm \
     -o ~/models/gemma-4-E2B/gemma-4-E2B-it.litertlm
   # install the app once so its folder exists, then push:
   flutter install
   ~/Library/Android/sdk/platform-tools/adb shell mkdir -p \
     /sdcard/Android/data/com.fieldnote.field_note_capture/files
   ~/Library/Android/sdk/platform-tools/adb push ~/models/gemma-4-E2B/gemma-4-E2B-it.litertlm \
     /sdcard/Android/data/com.fieldnote.field_note_capture/files/
   ```
2. **Token-free download (fallback):** if the local file is absent, the app downloads
   it from the public repo on first **Load** (progress shows in the UI), then caches it.

> Note: `main()` must call `FlutterGemma.initialize(inferenceEngines: [LiteRtLmEngine()])`
> before any plugin use — flutter_gemma 1.x registers no engine by default. Already wired.

## Run it

```bash
flutter devices    # confirm your Pixel shows up
flutter run        # no token, no flags needed — model is already on the device
```

Then: **Load Gemma 4 E2B** → (loads the preloaded file, near-instant) → **Record debrief**
→ talk through a visit hitting some of the 5 sample outline points → **Stop & analyze**.

> Tip for fast iteration: `flutter_gemma` also runs `.litertlm` audio on **macOS
> desktop** (`flutter create --platforms=macos .` then add the mic entitlement). Handy
> for testing accuracy without deploying to the phone each time — but **question 2
> (latency) must be measured on the actual Android phone**, not the Mac.

## Go / no-go bar (from field-note-design.md → Success Criteria)

- **Accuracy:** follow-up extraction ≈ ≥90% recall on follow-ups a rep agrees are
  real, low false-positive rate. Coverage ticks match reality on noisy audio.
- **Latency:** target a covered point reflecting within ~1.5s in chunked mode.
- **Outcome:**
  - Both pass → v1 is fully local with real-time coverage.
  - Accuracy passes, latency fails → ship **post-hoc** coverage first; bring real-time
    back later (or via a streaming cloud path).
  - Step 0 fails (can't load/accept audio) → reconsider the cloud audio path.

## Not in the spike (deliberately deferred to v1)

Swappable `ModelEngine` interface · local embeddings fast-path for instant ticks
(`flutter_gemma_embeddings`) · persistent storage / append-only coverage log ·
outline authoring UX · manager-share · CRM write-back · MCP · auth/payment.
Don't build these here.

## TODO — Mode 2 (the latency test)

`lib/spike/recorder_service.dart` currently implements **Mode 1** (record whole
debrief → one pass), which proves Step 0 + accuracy. For **Mode 2**, loop ~3s WAV
chunks (`SpikeConfig.chunkLength`) — stop/restart, or `AudioRecorder.startStream()`
for raw PCM — send each chunk, and time how fast a tick appears. Only build this
after Mode 1 confirms the audio path works.
