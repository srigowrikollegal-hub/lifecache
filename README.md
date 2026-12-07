# LifeCache: evidence-grounded event reconstruction

SNH'26 hackathon, App Development track, problem **SNH-AD-05**. Solo entry. Flutter app for Android.

**AI writes, maths checks.** LifeCache rebuilds what happened at a past event from the data already on your
phone (photos, screenshots, calendar). An on-device AI reads and explains that data, and a deterministic
engine decides what is actually proven. Every claim is labelled **PROVEN**, **GUESSED** or **CONTRADICTED**,
and you can see the evidence behind each label.

## The problem

People often can't reliably reconstruct what happened at a past event: when they arrived, who was there,
what came first. AI "recall" tools make this worse in a quiet way. They mix facts with fluent guesses, and
research on AI and memory shows that confident AI-generated details can plant false memories. Someone who
relies on their memory (a student before an exam, a person with early memory problems, a caregiver) needs
to know which parts are backed by evidence and which are guesses.

## What LifeCache does

- **Timeline of events** built from photo time + GPS, screenshot text and calendar entries.
- **Plans are not proof**: a photo counts for a calendar entry only if its content mentions it, not just because it was taken then.
- **Status on every event**, decided by maths, never by the AI:
  - PROVEN (solid card): Dempster-Shafer belief of 70% or more.
  - GUESSED (dashed card): not enough evidence. Inferred "Travel" gaps are always GUESSED.
  - CONTRADICTED (red card + reason): impossible speed between places, or two events overlapping in time
    more than 1 km apart.
- **Why panel**: each source's mass, every combination step, belief and plausibility, contradiction
  reasons, user-feedback adjustments, and the verifier's verdict on every AI sentence about the event.
- **Ask**: "What happened at my presentation yesterday?" The on-device LLM must cite evidence IDs like
  [E12] in every sentence. A claim verifier then checks each sentence: citations exist, times/days/names
  appear in the cited evidence, and the meaning (embedding similarity) matches. Uncited sentences are
  removed and weak ones are shown as GUESSED. Answers can be shown in **English, Hindi or Kannada**: they are
  verified in English first, and a translation that changes an evidence ID or a number is rejected.
  Before the AI starts, the **fact engine answers instantly** (no AI): the asked day's events with their status,
  belief and evidence IDs. The AI answer then streams in word by word (90 s limit; background photo descriptions
  pause so the question goes first).
- **Fix-it feedback**: CONTRADICTED events ask "Which is right?". Your answer becomes "Confirmed by you"
  evidence (mass 0.95). "This is wrong" lowers that source type's mass for you, and the Why panel shows it.
- **Burst de-duplication**: ten near-identical shots of one moment count as one piece of evidence. "Near-identical"
  is decided by a 64-bit perceptual hash (dHash, Krawetz): at most 10 of 64 bits may differ.
- **Received pictures are not evidence**: images in chat-app and download folders (WhatsApp, Telegram, Download...)
  are skipped, because their date is when you received them, not when anything happened to you.
- **Adaptive event boundaries (PhotoTOC)**: on top of ST-DBSCAN, an event is also split where the pause is much
  longer than the local rhythm of photos (log-gap test from Platt et al., Microsoft Research 2002), unless GPS shows
  you stayed in the same place.
- **Scene reader**: fixed keyword rules turn object labels and screenshot text into scenes (meal, work, workout,
  travel, payment, people, outdoors), so events are named instantly ("Lunch", "Evening workout") and each card says
  what was seen. A food photo during a "Lunch" plan proves the plan even without shared words.
- **Self-screenshots ignored**: screenshots of LifeCache itself never count as evidence.
- **Day strip**: the whole day on one 24-hour line, coloured by status; tap a block to jump to the event.
- **Smarter photo names**: screenshot/slide names use the headline (largest-font line), vague ML Kit labels are
  dropped, and the vision model describes one representative photo per event.
- **Memory practice quiz** built only from PROVEN events, with score history.
- **Nightly notification** (optional): "Today: X proven, Y guessed, Z contradicted".
- **Caregiver PDF** of a day's PROVEN events (no photos, no locations). It is only shared when you tap Share.
- **Privacy**: fully on-device after a one-time model download. Optional fingerprint lock. "Forget this
  event" deletes its evidence rows, embeddings, AI sentences and marks, and stops a re-scan from adding them back.
- **Benchmark** screen (real measured time per stage) and **Evaluation** screen (you mark events and
  sentences correct/incorrect; the app shows precision, the verifier's catch rate, and calibration of the belief
  numbers: Brier score and expected calibration error, 0 = perfect).
- Two calm effects: **Sunset scroll** (the sky follows the time of the event on screen) and **Pour fill**
  (the header glass fills to the share of the day's events that are PROVEN). A Reduce Motion switch turns both off.

## Architecture

```
 Phone data                 Perception (on-device AI)            Fact engine (pure Dart, unit tested)
 ───────────                ─────────────────────────            ───────────────────────────────────
 photo_manager ──┐          ML Kit OCR (exact text)              ST-DBSCAN clustering (30 min, 200 m,
 (time, GPS)     │          ML Kit image labels                    + caption-embedding similarity)
 device_calendar ┼─► SQLite ─► Gemma caption (1 line/photo) ─► SQLite ─► burst de-dup
                 │  evidence   Gecko embeddings                       ─► Dempster-Shafer belief/plausibility
 your answers ───┘  (indexed                                         ─► contradictions (speed, overlap)
 (Confirmed by you)  on time)                                        ─► travel-gap inference
                                                                     ─► events + Why data ─► UI
 Ask: question ─► date parser ─► retrieval (embeddings + time filter, RAG) ─► Gemma answer with [E#]
               ─► claim verifier (citations, times, names, similarity) ─► PROVEN / GUESSED / removed
               ─► optional translation + ID/number check ─► coloured sentences with evidence chips
```

- `lib/engine/`: the deterministic core (evidence, clustering, Dempster-Shafer, contradictions, gaps,
  burst, feedback, claim verifier, date parser, metrics, quiz, translation check, daily summary). No Flutter
  imports, so it runs in a background isolate and in unit tests.
- `lib/ingest/`: incremental scan (only new items; forgotten items are skipped); the engine runs in `Isolate.run`.
- `lib/ai/`: model download/loading, perception, Ask (RAG + verifier).
- `lib/data/`: one SQLite file (sqflite) for evidence, events, verifier results, marks, benchmarks, settings.
- `lib/ui/`: screens; `lib/notify/`: local notification; `lib/export/`: caregiver PDF.
- `test/`: unit tests for the engine, verifier, metrics, quiz, translation check, summary and PDF.

## Build and run

Requirements: Flutter 3.41.x, an Android phone with an arm64 CPU (tested target: Samsung Galaxy A55, 8 GB RAM).

```
flutter pub get
flutter test
flutter run --dart-define-from-file=config.json
```

`config.json` (not committed; copy `config.json.example`) can hold a HuggingFace token. It is only needed for
the gated Gemma 3 1B fallback model. Gemma 4 E2B and Gecko download without a token.

## Packages used

| Package | Version | Used for |
|---|---|---|
| flutter_gemma | 0.16.5 | on-device LLM (Gemma) and embeddings (Gecko); pulls in background_downloader and LiteRT-LM native libraries |
| google_mlkit_text_recognition | 0.16.0 | on-device OCR (Latin script) |
| google_mlkit_image_labeling | 0.15.0 | on-device image labels |
| photo_manager | 3.12.0 | read photos with time and GPS |
| device_calendar | 4.3.3 | read calendar entries |
| sqflite, path | 2.4.2+1, 1.9.1 | local SQLite database |
| local_auth | 3.0.2 | fingerprint / phone-PIN app lock |
| flutter_local_notifications, timezone | 18.0.1, 0.9.4 | nightly local notification |
| pdf | 3.11.3 (pinned) | caregiver PDF |
| share_plus, path_provider | 13.3.1, 2.1.6 | share sheet for the PDF, temporary file |
| cupertino_icons, flutter_lints, flutter_test | Flutter defaults | icons, lints, tests |
| desugar_jdk_libs (Android Gradle) | 2.1.4 | Java library desugaring, needed by notifications |

## Models used

All models run on the phone. They are downloaded once from HuggingFace on first launch (with a progress
screen), then the app works offline.

| Model | File | Size | Role |
|---|---|---|---|
| Gemma 4 E2B IT (Google) | `litert-community/gemma-4-E2B-it-litert-lm` `.litertlm` | 2.4 GB | main LLM: photo captions (vision), answers, translations |
| Gemma 3 1B IT (Google) | `litert-community/Gemma3-1B-IT` `.task` int4 | 0.5 GB | text-only fallback LLM for phones with less RAM |
| Gecko 110M en (Google) | `litert-community/Gecko-110m-en` `Gecko_256_quant.tflite` + `sentencepiece.model` | 114 MB | text embeddings for retrieval and the verifier |
| ML Kit text recognition + image labeling base models | bundled by the ML Kit packages | n/a | OCR and labels |

## AI tools used to build this

- **Claude Code** (Anthropic; model Claude Opus 5.5) was used as a coding assistant during the build phase
  (1-6 Dec 2026): writing and refactoring Dart code and unit tests, running `flutter analyze` / `flutter test` /
  `flutter build apk`, and keeping the decision log in `PROGRESS.md`. Commits it helped write carry a
  `Co-Authored-By: Claude` line. I reviewed the code and must be able to explain every part.
- No cloud AI is used **by the app**. All AI inside LifeCache is on-device (Gemma, Gecko, ML Kit).

## Honesty rules

- No personal data leaves the phone. The internet is only used for the one-time model download.
- Numbers shown in the app (belief, timings, precision) are computed or measured on the device. Nothing is made up.
  Any development seed data must be labelled SAMPLE and is never used in reported results.

## Known limits

- The verifier and embeddings are English-only, so Hindi/Kannada answers are verified in English and then
  translated. Names inside translations can't be checked by code.
- The caregiver PDF font is Latin-only, so non-Latin titles appear as "?".
- The nightly summary uses the counts from the last time the app updated the timeline that day.
- Voice notes (speech-to-text) are not included: the speech package needs a newer Flutter than this project uses.

## Methods and references

- ST-DBSCAN spatio-temporal clustering (Birant & Kut, 2007), minPts = 1.
- PhotoTOC adaptive time-gap boundaries (Platt, Czerwinski & Field, MSR-TR-2002-17): K = log(17), window d = 10,
  plus a 15-minute minimum gap and a same-place guard (our additions).
- dHash perceptual hashing (N. Krawetz): 9 x 8 grayscale, 64 bits, Hamming distance <= 10 = same look.
- Dempster-Shafer evidence combination over {happened, notHappened}.
- Brier score and expected calibration error (5 bins) for the belief numbers.
- Claim verification: citation check, entity (time/day/name) presence check, embedding similarity.

## Future roadmap

1. **Smartwatch data**: heart rate, steps and workout sessions as extra evidence with their own masses.
2. **Messages and email, with explicit consent**: on-device reading of chosen threads only (e.g. "see you at
   5 at the cafe") as planned/claimed evidence, never uploaded.
3. **iOS** version (Photos, EventKit, Face ID).
4. **Encrypted backup**: user-held key, so a lost phone doesn't mean lost memories, and still nobody else can read them.
5. **Caregiver dashboard**: a consented, read-only view of PROVEN events for a family member or carer.
6. **Memory-clinic pilot**: work with a memory clinic to test whether evidence-labelled recall helps people
   with early memory problems more than plain AI summaries, measured with the Evaluation screen.
