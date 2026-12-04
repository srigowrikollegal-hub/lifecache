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
