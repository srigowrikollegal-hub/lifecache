# LifeCache: Evidence-Grounded Event Reconstruction
SNH'26 hackathon, App Development track, problem SNH-AD-05. Solo entry. Deadline 6 Dec 2026.
All code must be written during the build phase (1-6 Dec). No reused old projects.
Judging: Technical 25%, Innovation 20%, Impact 20%, UX 15%, Scalability 10%, Demo 10%.

## Me
- Flutter beginner-intermediate. I must explain every part in an interview: keep code simple, readable, with short plain-English comments.
- Windows 11 laptop (Smart App Control ON: if a tool is blocked, tell me the exact error, don't work around it).
- Test on my real Android phone over USB. No emulator.

## Problem
People can't reliably reconstruct what happened at a past event. AI recall tools mix facts with guesses, and research shows AI can plant false memories. LifeCache rebuilds an event timeline from on-device data with on-device AI, and labels every claim PROVEN / GUESSED / CONTRADICTED with its evidence.
Core idea: "AI writes, maths checks." AI understands and explains; a deterministic engine decides what is proven.

## AI layer (all on-device, flutter_gemma family + ML Kit)
1. Perception: ML Kit text recognition (exact text from screenshots) + ML Kit image labeling. A small on-device vision-language model (Gemma via flutter_gemma; pick the size my phone's RAM can run, smaller fallback if needed) writes a one-line caption per photo/screenshot.
2. Semantic memory: on-device embeddings (flutter_gemma_embeddings) for every evidence item, stored in an on-device vector store (flutter_gemma_rag_sqlite).
3. Ask: user asks "What happened at my presentation yesterday?" Parse dates, retrieve top evidence by embeddings + time filter (RAG), then the on-device LLM writes an answer where every sentence must cite evidence IDs like [E12].
4. Claim verifier (key innovation): split the answer into sentences. A sentence is kept as PROVEN only if it cites existing IDs, its times/places/names appear in the cited evidence, and its embedding similarity to the cited evidence is above a threshold. Otherwise it is shown as GUESSED, or removed if it cites nothing. Store verifier results for evaluation.
5. Optional if time: on-device speech-to-text (flutter_gemma_speech) for voice notes as evidence.
Model download happens once on first launch with a progress screen, then fully offline.

## Fact engine (pure Dart in lib/engine, unit tests in test/)
1. EvidenceItem {id, source, time, lat?, lng?, text, labels, caption, embedding, reliability}.
2. Clustering: ST-DBSCAN over time (eps 30 min) + distance (eps 200 m), plus caption-embedding similarity to split unrelated items. Calendar entries attach by time overlap.
3. Confidence: Dempster-Shafer per event over {happened, notHappened}, rest to unknown.
   Masses: GPS photo 0.8, photo without GPS 0.6, screenshot OCR 0.5, calendar 0.3 (planned only).
   Output belief and plausibility. PROVEN if belief >= 0.7, else GUESSED.
4. Contradictions with a stated reason: speed check (haversine distance / time gap > 120 km/h) and overlap check (two events overlapping in time at places > 1 km apart).
5. Gap inference: gap > 45 min between events at different places inserts a "Travel" event, always GUESSED.
6. Why panel data: each source's mass, combination steps, final belief/plausibility, contradiction reasons, verifier result per sentence.

## Systems
- Ingestion via photo_manager (time + GPS) and device_calendar. Run ingestion, AI and engine in a background isolate; incremental (only new items).
- SQLite (sqflite) for evidence and events, indexed on time.
- Benchmark screen: real measured time per stage (OCR, caption, embedding, engine) for N items.
- Evaluation screen: I mark events and answer sentences correct/incorrect; app shows precision and verifier catch rate.

## UI (clean, minimal; only 2 effects)
- Sunset scroll: timeline sky follows the time of the event on screen (dawn, noon, sunset, night).
- Pour fill: header glass with gentle waves; fill level = share of the day's events that are PROVEN.
- Cards: PROVEN solid, GUESSED dashed + chip, CONTRADICTED red border + reason. Tap opens evidence drawer + Why panel.
- Ask screen: answer with colour-coded sentences and tappable evidence chips.
- Reduce Motion toggle turns effects off.

## Rules
- Fully on-device after the one-time model download. No personal data leaves the phone.
- Never fabricate numbers. Any dev seed data must be labelled SAMPLE and never used in reported results.
- Keep a list of every package and model used (for README disclosure). Git commit after each working step.

## Working style (save tokens)
- One task at a time. When done, stop and summarise in 5 lines max.
- Don't explain code unless I ask. Edit files in place; never reprint whole files.
- Use `flutter analyze` and `flutter test` to check. Run on the phone only when I ask.
