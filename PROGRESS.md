# LifeCache progress log

Autonomous build session, 4 Dec 2026. Every decision I made on my own is listed here.

## Status at a glance (end of session, 4 Dec 2026)

| Step | State | Checked with |
|---|---|---|
| 1. App, permissions, git | Done | ran on phone earlier |
| 2. Fact engine + tests | Done | `flutter test`: 46 tests pass (engine, verifier, metrics, sky colours) |
| 3. SQLite, incremental ingestion, isolate | Done | analyze + `flutter build apk --debug` |
| 4. Timeline, cards, drawer, Why panel | Done | analyze + build |
| 5. AI layer (flutter_gemma, ML Kit, verifier) | Done in code | analyze + build; verifier unit-tested; **models never run on a phone yet** |
| 6. Sunset scroll, Pour fill, Reduce Motion | Done | analyze + build |
| 7. Evaluation + Benchmark screens | Done | analyze + build; metrics unit-tested |
| 8. Extras (voice notes) | **Not done** | blocked: see Problems |
| Session 2 extras E1-E8 (your list of 9, voice skipped) | Done in code | analyze clean, `flutter test`: **68 tests pass**, debug APK builds; **none tested on the phone yet** |
| E9. README | Done | `README.md` |

**Your phone was not connected during this session, so nothing after step 1 has run on the phone.** Every step compiles into a debug APK, and the pure-Dart parts are unit tested. Plugin behaviour (permissions, photo reading, model download, Gemma inference) is untested on a real device.

## What is left
1. Run it on the phone and fix what breaks (see "Phone testing" below). Most likely problem spots: model download, loading Gemma 4 E2B on the GPU, ML Kit on HEIC photos.
2. Fill in real numbers: run Benchmark (N = 10, 25, 50) and do Evaluation marks on real days. Tune the two guessed thresholds with your marks: verifier similarity 0.5 (`lib/engine/claim_verifier.dart`) and clustering caption similarity 0.35 (`lib/engine/clustering.dart`).
3. Decide on the Flutter upgrade (unblocks flutter_gemma 1.x / flutter_edge_ai and the speech extra).
4. ~~README~~ done (`README.md`). Keep its package/model tables in sync if anything changes.
5. Optional: unit tests for `describeEvidence`/`buildPrompt`; a widget test (needs a fake database).

## Step log

### Step 1: App + permissions + git (done earlier, commit 12b4c80)
- Flutter app `lifecache`, org `com.srigowri`, Android only (you only test on Android).
- Permissions in `android/app/src/main/AndroidManifest.xml`: READ_MEDIA_IMAGES, READ_EXTERNAL_STORAGE (Android 12 and older), READ_MEDIA_VISUAL_USER_SELECTED (Android 14 partial access), ACCESS_MEDIA_LOCATION (GPS inside photos), READ_CALENDAR (read only).
- Phone was not connected at the start of this session, so I used analyze/test/build only.

### Step 2: Fact engine (done, 43 unit tests pass)
- `lib/engine/` is pure Dart (no Flutter imports), so it runs in a background isolate and in `flutter test`.
- Files: `evidence.dart`, `geo.dart` (haversine, cosine), `clustering.dart` (ST-DBSCAN), `dempster_shafer.dart`, `contradictions.dart`, `gaps.dart`, `life_event.dart` (events + Why data), `fact_engine.dart` (runs it all), `claim_verifier.dart`, `date_parser.dart`.
- `flutter test` was blocked by Smart App Control in the earlier session, but it ran fine this time (no workaround used).

### Step 3: Systems (done)
- `lib/data/database.dart`: one SQLite file with tables `evidence` (indexed on time), `events` (indexed on start), `verifier_results`, `eval_marks`, `benchmark_runs`, `settings`.
- `lib/ingest/ingest_service.dart`: reads photos (photo_manager, with GPS via `latlngAsync`) and calendar entries (device_calendar) for the last 30 days.
- Incremental: each item's id is stored as `source_key` (UNIQUE), so known items are skipped. After the first scan, only items newer than the last scan (minus 1 day for late-synced photos) are read.
- The fact engine runs in a background isolate (`Isolate.run`) after every scan.

### Step 4: Basic UI (done)
- `lib/ui/home_screen.dart`: day header (prev/next day, "X of Y events proven"), timeline of event cards, Scan button, empty state.
- `lib/ui/event_card.dart`: PROVEN solid border, GUESSED dashed border + chip, CONTRADICTED thick red border + reason.
- `lib/ui/event_sheet.dart`: tap a card for the evidence drawer (thumbnail, source, mass, caption, labels, OCR text) and `lib/ui/why_panel.dart` (belief/plausibility bar, each source's mass, each combination step, contradictions, travel note).
- State: one `AppState` ChangeNotifier (`lib/app_state.dart`) used with ListenableBuilder. No extra state package.

### Step 5: AI layer (code done, builds; NOT yet tested on the phone)
- **Package versions**: flutter_gemma **0.16.5**, google_mlkit_text_recognition 0.16.0, google_mlkit_image_labeling 0.15.0. Newer flutter_gemma (1.11.4) needs Flutter 3.44+, and your laptop has Flutter 3.41.9. I did NOT upgrade Flutter on my own.
- **flutter_gemma is discontinued** on pub.dev. Its author moved it to `flutter_edge_ai`. 0.16.5 still installs and builds, so I used it as you asked. Switching to flutter_edge_ai later would need a Flutter upgrade and API changes. Your call.
- **Models** (all from the flutter_gemma 0.16.5 example catalog):
  - Main LLM: **Gemma 4 E2B** (`.litertlm`, 2.4 GB, understands images, public, no token). Picked for the A55's 8 GB RAM.
  - Smaller fallback: **Gemma 3 1B** (`.task`, 0.5 GB, text only). It is gated on HuggingFace, so it needs a token at build time (see "Phone testing").
  - Embeddings: **Gecko 110M** (256-token input, 768-dim, 114 MB, public).
  - The setup screen reads phone RAM from `/proc/meminfo` and recommends E2B if RAM >= ~6 GB, else Gemma 3 1B.
- **First launch**: a setup screen shows sizes and downloads only when you tap the button (so it never starts a 2.5 GB download on mobile data by itself). "Skip for now" keeps the timeline working without AI. Menu > "AI models" reopens it.
- **Perception** (`lib/ai/perception.dart`): ML Kit OCR + labels (threshold 0.6, top 5) for every photo, then a Gemma caption (max 40 per run, because each takes seconds), then a Gecko embedding. Runs after each scan, and from Menu > "Run AI on new photos". Has a Stop button. Items remember their level (0 none, 1 OCR+labels, 2 caption), so later runs only do what's missing.
- **Ask** (`lib/ai/ask_service.dart`, `lib/ui/ask_screen.dart`): parse the date, take that day's evidence, rank by embedding similarity (keyword overlap if no embedder), keep the top 12 (6 for the small model), prompt the LLM to cite [E#] on every sentence, then run the verifier. Every verifier result is saved for the Evaluation screen. Measured times (retrieval/generation/verification) are shown under the answer.
- **Vector store**: I did NOT use flutter_gemma's built-in vector store (in 0.16 it is qdrant-edge, not sqlite). Embeddings live in our own SQLite `evidence.embedding` column, and search is a plain cosine loop after the date filter. Reason: one database, easy to explain, and a day has at most a few hundred items, so it's fast enough.
- **Android**: added INTERNET (for the one-time download only), ACCESS_NETWORK_STATE, FOREGROUND_SERVICE, WAKE_LOCK (the large download runs as a foreground service), OpenCL native libs (GPU), minSdk 24, arm64-v8a only.

### Step 6: Sunset scroll, Pour fill, Reduce Motion
- `lib/ui/effects/sunset_sky.dart`: sky gradient from 8 keyframes (night, dawn, morning, noon, afternoon, sunset, dusk, night) plus a sun/moon on an arc. The hour comes from the event card at the top of the timeline. Cards have a fixed height (128 px), so scroll offset / 128 = card index, and the hour blends smoothly between that card and the next.
- `lib/ui/effects/pour_glass.dart`: tumbler-shaped glass in the header. Water level = PROVEN share of the day's real (non-travel) events. The level pours over 1.2 s when it changes, with a slow sine-wave surface (one wave per 3 s).
- Reduce Motion (menu, saved in settings): no sky (plain background), still water, no pour animation.

### Step 7: Evaluation and Benchmark screens
- `lib/engine/metrics.dart` (pure Dart, unit tested): precision of PROVEN events, how often GUESSED events were right, how often CONTRADICTED events were really wrong, precision of PROVEN sentences, and verifier catch rate = wrong sentences that the verifier did NOT mark PROVEN / all wrong sentences. Every number shows its n ("67% (2/3)"), and shows "no data yet" when n = 0.
- `lib/ui/evaluation_screen.dart`: two tabs (Events, Answer sentences), each row with ✓ / ✗ (tap again to clear). Marks are saved in `eval_marks` along with the status the app showed at that moment.
- `lib/ui/benchmark_screen.dart`: choose N = 10/25/50 newest photos, then time OCR, labels, captions (optional, slow), embeddings and the fact engine with Stopwatch on the phone. Saved in `benchmark_runs`. Only real measurements, nothing estimated.

### Extras (session 2, your list of 9; voice skipped, Flutter not upgraded)
- **E1. Why panel shows verifier results.** The event drawer now lists every stored AI sentence that cited any of the event's evidence, with its status (PROVEN / GUESSED / REMOVED), similarity, cited IDs, the question asked, and the verifier's reasons (`VerifierSection` in `lib/ui/why_panel.dart`).
- **E2. Burst de-duplication.** Inside an event, shots of the same source taken within 60 s of the burst's first shot (and within 50 m if both have GPS, and caption-embedding cosine >= 0.9 if both have embeddings) count once in Dempster-Shafer. Duplicates stay visible as evidence; the Why panel says "E2, E3 counted once with E1". Calendar and user-confirmed items are never merged. `lib/engine/burst.dart`, 5 new unit tests (51 total pass). Also added the `userConfirmed` source (mass 0.95) for E4.
- **E3. Privacy.** (a) *Fingerprint lock*: menu > Fingerprint lock (needs a passing fingerprint/PIN check to turn on or off). When on, a lock screen covers every page at launch and whenever the app is hidden; it uses the phone's own biometric dialog via `local_auth` (`lib/ui/lock_screen.dart`). MainActivity is now a `FlutterFragmentActivity` and the manifest has `USE_BIOMETRIC`. (b) *Forget this event*: button at the bottom of the event drawer, with a confirm dialog. In one transaction it deletes the event's evidence rows (their OCR text, captions and embeddings live in those rows), the event row, every stored AI sentence citing that evidence, and evaluation marks on them (`AppDatabase.forgetEvent`). Only the photo/calendar source keys are kept in a new `forgotten` table, so the next scan skips them. Photos and calendar entries on the phone are never touched. New tables are added with `CREATE TABLE IF NOT EXISTS` on open, so existing installs keep their data. Not done: the launch theme is not AppCompat; local_auth says that can crash on Android 8 and below only (your phone is Android 17). Analyze clean, 51 tests pass, debug APK builds. Not tested on the phone yet.
- **E4. Fix-it feedback.** (a) A CONTRADICTED event's drawer asks **Which is right?** with one button per side. Your answer is stored as a new evidence row of source `userConfirmed` ("Confirmed by you", mass 0.95), linked to the event by its smallest evidence id (`user_confirm_<id>`), so it always lands in the right event and does not change the event key. The engine then marks only the other side CONTRADICTED ("You said the other event is right") and the confirmed side shows "Resolved: ...". Answering the other way later replaces the old answer. If the linked evidence is forgotten, the confirmation is ignored. (b) **This is wrong** (and Undo) on any event stores one row per event in a `wrong_reports` table with the source types it used. On every rebuild, each source type's mass = default − 0.05 × (events you marked wrong that used it), never below 0.1. The Why panel note shows e.g. "Your feedback: Photo (no GPS) mass lowered 0.60 → 0.50 (2 events marked wrong)". Code: `lib/engine/feedback.dart`, `fact_engine.dart`, `AppDatabase.confirmEvent / setWrongReport`, `_FixIt` in `event_sheet.dart`. Decision: confirmations are not OCR'd or embedded (they would split clusters). 5 new tests (56 total pass).
- **E5. Answers in English, Hindi or Kannada.** Ask screen has a language switch (saved as a setting). Decision: the answer is still *generated and verified in English*, because the date parser, the verifier's time/name checks and the Gecko embedder are English-only. Then each kept sentence is translated by the same on-device LLM, and a deterministic check (`lib/engine/translation_check.dart`) rejects any translation that changes an [E#] citation or any number/time (Devanagari and Kannada digits are normalised). Rejected translations show the English with the reason. The status chip is always the verifier's verdict on the English sentence, and the verified English is shown under each translation. A question typed in Hindi/Kannada is first translated to English by the LLM (shown as "Question in English"). Translation time is measured and shown. Limits: names in translations can't be checked by the code; Gemma 3 1B (fallback model) may translate poorly, and Gemma 4 E2B is the better choice. Not tested on the phone. 4 new tests (60 total pass).
- **E6. Memory practice quiz.** Menu > Memory practice. Up to 5 multiple-choice questions built by plain code (no AI) from PROVEN, non-travel events with a real title ("3 photos" style titles are skipped): "When did X happen?" (real start time vs ±1-2 h), "Which came first?" (two events the same day), "What happened at HH:MM?" (titles of other proven events as wrong options). GUESSED/CONTRADICTED events never appear, not even as wrong options. After each answer it shows the proving evidence IDs. Scores are saved in a new `quiz_scores` table and listed as history. `lib/engine/quiz.dart`, `lib/ui/quiz_screen.dart`, 4 new tests (64 total pass).
- **E7. Nightly summary notification.** Menu > Nightly summary (9 pm), off by default; turning it on asks for Android's notification permission. A local notification "Today: X proven, Y guessed, Z contradicted" is scheduled for 21:00. It counts real (non-travel) events and is re-scheduled with fresh counts after every scan / AI run / rebuild and at app start. Honest limit: the counts are as of the last time the app updated the timeline that day (no background job re-scans at night); if 21:00 has passed, nothing is scheduled until the next day's open/scan. Uses inexact scheduling, so no exact-alarm permission is needed (it may arrive a few minutes late). Android setup: POST_NOTIFICATIONS, RECEIVE_BOOT_COMPLETED, the plugin's two receivers, core library desugaring (desugar_jdk_libs 2.1.4). `lib/notify/notification_service.dart`, `lib/engine/daily_summary.dart`, 2 new tests (66 total pass), debug APK builds.
- **E8. Caregiver PDF.** Menu > Caregiver PDF (this day) opens a preview of exactly what will be in the PDF: the selected day's PROVEN, non-travel events with time, title, belief % and evidence types. No photos and no GPS coordinates. The PDF is only built and handed to Android's share sheet when you tap **Share PDF** (file goes to the app's private cache folder first). `lib/export/caregiver_pdf.dart`, `lib/ui/caregiver_screen.dart`. Limit: the PDF's built-in font is Latin-only, so Hindi/Kannada titles show as "?" (shaping Indic scripts in PDFs needs a font + shaping engine; future work). Package note: `pdf` is pinned to 3.11.3 because 3.12 pulls `image` 4.11, which fails to compile with the `archive` version allowed here, and 3.13 needs a newer Dart (no Flutter upgrade). 2 new tests (68 total pass), debug APK builds.
- **E9. README.** `README.md`: problem, what the app does, architecture diagram, build steps, every package and model with versions, AI tools used (Claude Code as coding assistant; the app itself only uses on-device AI), honesty rules, known limits, and the roadmap (smartwatch data, messages and email with consent, iOS, encrypted backup, caregiver dashboard, memory-clinic pilot).

## Decisions
- **Perception now runs in two passes (phone testing, 5 Dec).** On the A55, Android closed the backgrounded app for memory before the first Gemma caption finished, and nothing had been saved, so 0 photos were ever read. Now ML Kit text + labels are saved photo by photo first; captions come afterwards. One failing photo no longer aborts the run. Cards without a caption are named "Photos of <two most common labels>".
- **Calendar entries now need a content match, not just time overlap (phone testing, 5 Dec; changes the CLAUDE.md rule).** Found on the phone: a calendar reminder took three unrelated photos from its time slot and showed 99% PROVEN. Now a photo/screenshot counts for a plan only if its OCR text, labels or caption share a word with the plan's title (general words like "meeting", "plan" ignored; `lib/engine/plan_match.dart`). Otherwise the plan stays GUESSED (0.3), the photos form their own event, and the Why panel says why. Limits: before the AI has read a photo it cannot match; synonyms and non-English titles don't match (errs towards GUESSED). A semantic-similarity match was not added because its threshold has not been measured.
- Also fixed there: after one calendar entry joined a photo group, an overlapping second entry could no longer see that group.
- **Partial photo access** ("selected photos only") made new photos invisible. The home screen now warns and links to Settings, and the next full-access scan re-reads all 30 days.
- The timeline now refreshes every 5 photos while the AI reads, instead of only at the end.
- **Plugins stay on the main isolate; only the engine runs in a background isolate.** photo_manager, device_calendar, ML Kit and flutter_gemma do their heavy work in native threads already, and several need the app's Activity (permission dialogs). Running them from a background isolate is risky and I could not test it on your phone. The pure-Dart engine (the CPU-heavy Dart part) runs in `Isolate.run`. If judges ask: "native work is off the UI thread, Dart maths is in a background isolate".
- **WRITE_CALENDAR permission added**: the device_calendar plugin refuses to read unless both READ and WRITE are granted. LifeCache never writes to the calendar. Android shows a single "Calendar" permission dialog for both.
- **All-day calendar entries are skipped** (birthdays, holidays have no real time and would attach to random photos).
- **Screenshots** are detected by folder or file name containing "screenshot".
- **GPS 0,0** is treated as "no GPS".
- **Scan window**: last 30 days, so the first scan stays fast.
- **ST-DBSCAN with minPts = 1**: a single photo is still an event, so there is no "noise" class. Clusters = groups joined by neighbour links.
- **Items without GPS** join a cluster by time only (we can't judge distance). If BOTH items have embeddings, cosine similarity must be >= 0.35 to be neighbours (splits unrelated things at the same time and place). 0.35 is a starting guess: tune it with the Evaluation screen.
- **Calendar** entries attach to the cluster with the most time overlap. If none overlap, the calendar entry becomes its own event (belief 0.3, so GUESSED: "planned, no proof").
- **Event time span** comes from real evidence (photos/screenshots), not from the calendar plan.
- **DS**: every item puts its mass on "happened"; nothing currently puts mass on "notHappened", so plausibility is 1 for real events. The combination code supports both sides (tested with conflict). Known limitation: many near-identical photos (a burst) are treated as independent and push belief up fast.
- **Contradictions**: speed check only between events next to each other in time, and ignores jumps under 1 km (normal GPS error). Overlap check needs both events to have GPS. Both events in a pair get the reason.
- **Travel**: inserted when the gap is > 45 min AND both events have GPS AND they are > 200 m apart. Always GUESSED with belief 0.
- **Claim verifier lives in `lib/engine`** (not the AI folder) because it is deterministic maths; the AI only supplies an `Embedder` function. This makes it unit-testable without a model.
- **Verifier rules** (in order): no citation = removed; unknown ID = GUESSED; times (±20 min), weekdays and capitalised names must appear in the cited evidence; cosine similarity with cited evidence >= 0.5; no embedding model = GUESSED ("meaning check not run"). Name check skips the first word of a sentence (it's always capitalised), so a name at the very start is not checked: known limitation.
- **Date parser** reads day/month the Indian way (2/12 = 2 December). A date without a year that is in the future means last year.

- **Download permissions**: added FOREGROUND_SERVICE_DATA_SYNC + RUN_USER_INITIATED_JOBS and the `dataSync` foreground-service type, as background_downloader's docs require on Android 14+, so the 2.4 GB download is not killed after 9 minutes.
- **HuggingFace token**: never in code or git. Put it in `config.json` (copy `config.json.example`; `config.json` is in `.gitignore`) and run with `--dart-define-from-file=config.json`. Only Gemma 3 1B needs it.
- **No SAMPLE data was created.** The app only shows your real phone data. The Evaluation screen still filters out any item flagged `is_sample`, in case you add demo data later.
- **Review fixes at the end**: screens with long jobs (Ask, Setup, Benchmark, Evaluation) no longer crash if you leave them mid-job. Perception no longer re-saves items that gained nothing (which was clearing their embeddings).

## Problems I could not solve
1. **Flutter 3.41.9 is too old for the newest AI packages.** flutter_gemma 1.11.4 and flutter_gemma_speech both need Dart 3.12 / Flutter 3.44+. I used flutter_gemma 0.16.5 and skipped speech (step 8). Fix: `flutter upgrade`. I did not do it on my own because it changes your toolchain and Smart App Control may block the new binaries.
2. **flutter_gemma is discontinued** (successor: flutter_edge_ai, same author). It works today, but judges may ask about it.
3. **Not run on the phone** (it was not connected). See "Phone testing".
4. **Background isolate**: only the fact engine runs in a background isolate. Plugin calls (photos, calendar, ML Kit, Gemma) run from the main isolate (their heavy work is native). See Decisions.
5. **Build-time downloads**: flutter_gemma's build step downloads its native libraries (LiteRT-LM, qdrant-edge) from the package author's GitHub releases and checks their checksums. That is build-time code, not user data, but list it in the README.
6. Gradle auto-installed **Android SDK Platform 34** during the first build (a plugin needed it).

## Phone testing: exactly what to do
1. Plug in the Galaxy A55 by USB, unlock it, and accept "Allow USB debugging" if asked. Check it shows up:
   `flutter devices` (look for **SM A556E**).
2. Run: `flutter run -d RZCY81HPXQP`
   (Only if you want the Gemma 3 1B fallback: create `config.json` from `config.json.example` with your HuggingFace token, accept the Gemma license on huggingface.co/litert-community/Gemma3-1B-IT, and run `flutter run -d RZCY81HPXQP --dart-define-from-file=config.json`.)
3. **First screen, "On-device AI"**: connect to Wi-Fi. Check that "Phone memory" shows about 7.x GB and that Gemma 4 E2B is "(recommended)". Tap **Download 2.4 GB + 114 MB**. Watch both progress bars. (Or tap "Skip for now" to test the timeline first.)
4. **Home**: tap **Scan my phone**. Allow Photos (choose full access, and allow photo *location* if asked) and Calendar.
5. Wait for "Reading photos with AI: x / y" and "Building semantic memory". **Stop AI** works at any time. Captions are capped at 40 per run; Menu > "Run AI on new photos" does more.
6. Check the timeline: use the < > arrows to change day. Cards: solid = PROVEN, dashed = GUESSED, red = CONTRADICTED. Tap a card to see the evidence drawer and Why panel (masses, combination steps, belief bar).
7. Scroll the timeline: the sky should change with the event times. The glass level in the header = proven share. Menu > **Reduce motion** should turn both effects off.
8. Tap **Ask**: try "What happened yesterday?". Check the coloured sentences, the tappable [E#] chips, the reasons, and the measured times.
9. Menu > **Evaluation**: mark some events and answer sentences ✓/✗ and check that the numbers update.
10. Menu > **Benchmark**: run N = 10 (captions off), then with captions on. These are the real numbers for your slides.
11. If something crashes, copy the red error lines from the `flutter run` terminal (they don't include your photos) and send them to me. Things to watch: a GPU load error (the app retries on CPU automatically; the error shows under the header), the download stopping after ~9 minutes, and "Scan failed".
12. Extras: menu > **Nightly summary** on (allow notifications) before 9 pm, wait for the 9 pm note. Menu > **Caregiver PDF** on a day with proven events > Share PDF > pick Files or Gmail to check it. Menu > **Memory practice**: play a quiz. Ask in हिंदी / ಕನ್ನಡ. On a red card, answer **Which is right?**. Menu > **Fingerprint lock** on, press Home, reopen: the lock screen should ask for your fingerprint. Open an event > **Forget this event** > Forget: the card disappears and does not come back after a re-scan.

## Packages and models used (for README disclosure)
Packages (pub.dev):
- local_auth 3.0.2: fingerprint / phone-PIN app lock (E3)
- flutter_local_notifications 18.0.1, timezone 0.9.4: nightly local notification (E7). 18.x is the newest that resolves with this project's other packages.
- desugar_jdk_libs 2.1.4 (Android Gradle, needed by notifications)
- pdf 3.11.3 (pinned), share_plus 13.3.1, path_provider 2.1.6: caregiver PDF export and share sheet (E8)
- sqflite 2.4.2+1, path 1.9.1: local SQLite database
- photo_manager 3.12.0: read photos, time and GPS
- device_calendar 4.3.3: read calendar entries
- flutter_gemma 0.16.5 (discontinued; successor flutter_edge_ai): on-device LLM + embeddings. It pulls in background_downloader 9.5.9 (model download) and LiteRT-LM / qdrant-edge native libraries at build time.
- google_mlkit_text_recognition 0.16.0: on-device OCR (Latin script)
- google_mlkit_image_labeling 0.15.0: on-device image labels
- cupertino_icons, flutter_lints, flutter_test (Flutter defaults)

Models (downloaded once from HuggingFace, then used offline):
- Gemma 4 E2B IT, `litert-community/gemma-4-E2B-it-litert-lm/gemma-4-E2B-it.litertlm` (2.4 GB, vision): main LLM, captions + answers
- Gemma 3 1B IT, `litert-community/Gemma3-1B-IT/gemma3-1b-it-int4.task` (0.5 GB, text only, gated): fallback LLM
- Gecko 110M en, `litert-community/Gecko-110m-en/Gecko_256_quant.tflite` + `sentencepiece.model` (114 MB): embeddings
- ML Kit text recognition and image labeling base models (bundled by the ML Kit packages)

- 6 Dec, phone feedback "no guide, cards just say photos, no image scanning": the AI had read 0 of 616 photos
  because reading only started after tapping refresh. Now: scan + AI start automatically when the app opens;
  a progress card says what the AI is doing; ML Kit reads a 1280 px copy (faster, less memory); every card shows
  previews of its photos and what it is built from; photo-only events are named from text read in them, then
  labels; a 4-page welcome guide shows once and from the "?" button. Verified on phone: 34 photos read in the first minute.

- 6 Dec, feedback "UI plain, photos mislabelled": (1) screenshot names used the first OCR words, which were the
  status bar; now the headline (largest-font line with 2+ words) comes first. (2) ML Kit labels: confidence >= 0.7,
  vague ones (Font, Pattern, Rectangle...) dropped, max 3. (3) Gemma now describes one photo per event (middle
  photo, newest events first) instead of the 40 newest photos. Old photos are re-read once (reading_version 2).
  Rules in lib/engine/photo_reading.dart with tests. UI: "evidence journal" look: time rail with status dots,
  photo collage per card, tilted stamp "PROVEN 82%", serif titles, monospace times/IDs, warm paper theme.
  Not yet checked on the phone.
- 6 Dec, accuracy pass (researched online first): received pictures (WhatsApp/Telegram/Download...) skipped and
  removed once from older scans; PhotoTOC adaptive split (K=log 17, d=10, min gap 15 min, not if GPS shows same
  place) on top of ST-DBSCAN, so this changes CLAUDE.md's pure 30 min eps rule; dHash look-hash for bursts
  (<= 10 of 64 bits); Brier + ECE calibration on the Evaluation screen. 85 tests pass, APK builds.
  Not yet checked on the phone. PhotoTOC constants are from memory of the paper; not re-verified in the PDF.
- 6 Dec phone check: received-picture filter dropped 348 of 616 pictures (268 own photos left); all 268 read
  (OCR + labels + dHash) in a few minutes; "Project demo" became PROVEN from a photo mentioning "demo". Fixed:
  app opened on a future day (calendar plans) -> now today or the latest past day; stamp covered card text;
  OCR noise in titles ("B0c?dest") -> titles stop at the first garbled word. Gemma captions: model loaded, first
  caption still running after several minutes (slow on this phone).
- 6 Dec: scene reader (lib/engine/scenes.dart): fixed keyword rules turn ML Kit labels and text into scenes
  (meal, work, exercise, travel, payment, people, outdoors); a label = 2 points, a text word = 1, need >= 2. Events
  are named by scene + time of day ("Lunch", "Evening workout") right after photo reading, no Gemma wait. Plans now
  also match by scene (food photo during "Lunch"); work words are checked last ("Zumba class" = workout).
  Screenshots of LifeCache itself are never evidence (seen on the phone: one "proved" a flight plan).
  Dashboard: 24 h day strip (tap to jump), scene icon + "seen: ..." reasons + AI caption line on cards.
  DEMO.md: at-home demo day plan. 91 tests pass. Not yet installed on the phone (USB dropped).
- 6 Dec phone: Gemma had written 0 captions ever. Logcat showed the GPU (OpenCL) path looping on
  "SOCL: Valid mapped region entry not found". Now CPU backend first, GPU fallback, and a 2-minute limit per caption
  (stops captioning for that run). Calendar-only card text no longer squeezed by the stamp.
- 6 Dec phone: a dark Settings screenshot got the OCR title "Enabl ifiew attributjnspection". Fixes: headline
  lines need ML Kit line confidence >= 0.85; screenshots are named after their app from the Samsung file name
  ("Screenshot_..._Settings.jpg" -> "Settings screenshot"), backfilled once for older rows; app names feed the
  scene reader (Swiggy = meal, Uber = travel, GPay = payment). Photos re-read once (reading_version 4). 94 tests.
- 7 Dec: user reported Ask "hangs" on "what happened today". Causes: background Gemma captions (~60 s each on CPU)
  held the model, and the answer only appeared at the end. Fixes: AI jobs run one at a time in a queue; a question
  stops the caption being written and pauses captions until it is answered; the AI answer streams word by word with
  a seconds counter and a 90 s limit (partial answer still verified); prompt trimmed (8 items, 120 chars).
  New instant "Fact engine" answer (lib/engine/instant_answer.dart): the asked day's events with status, belief and
  evidence IDs, no AI, shown immediately. Example-question chips. 98 tests pass.
- 7 Dec UI: brighter design. Gradient hero header (greeting, day, proof glass, 3 status counters, day strip),
  coloured quick-action tiles (Ask, Memory quiz, Caregiver PDF, Evaluate, Benchmark), gradient Ask button,
  scene-coloured card icons, colourful guide pages. Not yet checked on the phone (USB not connected).
- 8 Dec: user asked for a welcome dashboard (app opened straight on the timeline). New WelcomeScreen is the start
  screen: gradient, tagline, proof glass with the proven share across all days, totals of photos, screenshots and
  plans (computed from the real timeline), three key points, buttons "Open my timeline", "Ask about a day",
  "How it works". DEMO.md has a short past-day version. Not yet on the phone (not connected).
