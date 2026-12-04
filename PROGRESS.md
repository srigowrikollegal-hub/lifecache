# LifeCache progress log

Autonomous build session, 4 Dec 2026. Every decision I made on my own is listed here.

## Status at a glance
(Filled in at the end of the session.)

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

## Decisions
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

## Problems I could not solve

## Packages and models used (for README disclosure)
