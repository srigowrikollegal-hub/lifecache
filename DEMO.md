# LifeCache demo: one real day at home (about 3 minutes of video)

Honesty rule: this is a real day that you plan on purpose. Say so in the video ("I planned this day to show
every feature"). Never edit photo times or locations. Keep faces and private messages out of shots.

## Morning setup (5 minutes)

1. Camera app > Settings > **Location tags ON** (photos get GPS).
2. In Google Calendar add these for today:
   - 08:30-09:00 **Breakfast**
   - 11:00-12:00 **Project demo**
   - 13:00-14:00 **Lunch with family**
   - 18:00-19:00 **Gym** (you will NOT go, on purpose)
3. LifeCache > menu > **Nightly summary (9 pm)** ON.
4. Keep LifeCache open on the charger for a while each time you add photos, so the AI reads them
   (photo reading is fast; the Gemma one-line descriptions take minutes each).

## During the day: what to shoot, and what it shows

| Time | Do this | What LifeCache shows |
|---|---|---|
| 08:40 | 1 photo of your breakfast plate | "Breakfast" PROVEN: a food photo during a meal plan (scene match, no words needed) |
| 11:10 | Open a slide that says **Project demo** on your laptop. Take **5 quick photos** of it | PROVEN; Why panel: "Burst: counted once" (dHash look-alike check) and "Linked because ... mention: demo" |
| 13:15 | 1 photo of lunch | "Lunch with family" PROVEN by a meal scene |
| 15:00 | Ask a friend to **WhatsApp** you any photo | After refresh: "1 received picture skipped (chats, downloads)": forwarded photos don't prove your day |
| 16:00 | Walk at least 300 m from home, wait so 45+ min passed since your last photo, take 2 photos of sky/trees | "Outdoors" event + an inferred **Travel** card (always GUESSED) + sunset sky as you scroll |
| 16:00 | At the SAME minute, a friend 1+ km away takes a photo with location ON and sends you the **original file** (Google Drive or USB). Move it into DCIM/Camera with the Files app | Both events **CONTRADICTED** with the reason ("x km apart at the same time"). Tap > "Which is right?" > pick yours: it turns PROVEN (mass 0.95) |
| 18:00 | Skip the gym. Take no photos | "Gym" GUESSED, dashed: "Only a calendar plan. No photo shows it happened." |
| any | Screenshot LifeCache itself | No new event: screenshots of the app are never evidence |
| 21:00 | Wait for the notification | "Today: X proven, Y guessed, Z contradicted" |

## Video order (about 3 minutes)

1. **Problem (15 s):** "AI memory tools mix facts and guesses. LifeCache labels every claim with its proof."
   Turn on **airplane mode** on camera: everything below runs offline.
2. **Dashboard (25 s):** day strip (tap a block, timeline jumps), glass fill = share proven, sunset sky scroll,
   stamps PROVEN / GUESSED / CONTRADICTED, photo collages, "seen: food, cup" under each name.
3. **Why panel (30 s):** open "Project demo": masses, Dempster-Shafer steps, belief/plausibility,
   burst note, "Linked because ... mention: demo".
4. **Plans are not proof (15 s):** "Gym" stays GUESSED.
5. **Contradiction (25 s):** red card, reason, "Which is right?", it resolves.
6. **Ask (35 s):** tap the "What did I do today?" chip. The teal **Fact engine** box answers instantly (no AI);
   the purple **AI** box writes word by word (about 30-90 s on the CPU: cut this wait in the edit, say so on screen),
   then turns into colour-coded sentences with [E#] chips. Tap a chip to see the photo.
   Switch to **Kannada** or **Hindi**: verified in English first.
   Before recording, leave the app open until the "AI is describing..." card is gone, so the AI is free.
7. **Accuracy and engineering (20 s):** Evaluation (mark 5 events: precision, catch rate, Brier/ECE calibration),
   Benchmark (real timings per stage).
8. **Care features (15 s):** memory quiz, caregiver PDF, fingerprint lock, "Forget this event".
9. **Close (10 s):** "AI writes, maths checks. Nothing leaves the phone."

## Before recording

- Run the Evaluation screen honestly: mark events you know are right or wrong. Never invent numbers.
- Open Benchmark and run it once so it shows real timings from your phone.
- Turn Reduce motion OFF so both effects show.

## Short version: a past day, no staging (about 3 minutes)

Use a real past day that already has several cards (pick it with < > in the header: most green counters wins).
No new photos are needed. Record the phone with Samsung's Screen recorder, airplane mode on.

1. **Welcome screen (20 s):** the problem line over the welcome dashboard (real totals, proof glass), then
   "Open my timeline".
2. **Dashboard (25 s):** the chosen day; counters, glass, day strip (tap a block), scroll for the sunset sky.
3. **Why panel (30 s):** open the best PROVEN card: photos, masses, Dempster-Shafer steps, belief/plausibility.
   Then a GUESSED calendar card: "Only a calendar plan. No photo shows it happened."
4. **Ask (35 s):** "What did I do on <that weekday>?": instant Fact engine box, then the AI box (cut the wait).
   Tap an [E#] chip. Switch to Kannada or Hindi.
5. **Contradictions (15 s):** there are none in this real data, so show it honestly: the laptop terminal running
   `flutter test` (speed and overlap contradiction tests pass), and the guide page that explains the red label.
6. **Accuracy (20 s):** Evaluation after marking real events honestly; Benchmark run once on the phone.
7. **Care and privacy (20 s):** Memory quiz, Caregiver PDF, fingerprint lock, "Forget this event", Reduce motion.
8. **Close (10 s).**
