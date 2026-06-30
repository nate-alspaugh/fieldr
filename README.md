# Field Note

A voice executive-function layer for field workers. **v1 niche:** individual
industrial B2B field-sales reps (truck/trailer, heavy equipment, tire, HVAC).

> Talk through your visit. It catches the follow-ups so you never lose a deal to a
> dropped ball, checks you covered what you meant to, and remembers everything so
> you (and, if you want, your manager) can find it later.

Built with **Flutter** (Android-first, cross-platform) and **Gemma 4 E2B** running
**on-device** via `flutter_gemma` + LiteRT-LM — audio in, coverage + follow-ups out,
nothing leaves the phone.

## Status: SPIKE

The repo currently holds a **de-risk spike**, not v1. It exists to answer three
questions before any real architecture is built. See **[SPIKE.md](SPIKE.md)** to run
it, and **[field-note-design.md](field-note-design.md)** for the full product/strategy
design doc (the source of truth).

All spike code is quarantined under `lib/spike/` and is disposable. v1 begins only
after the spike clears the bar.
