import 'package:flutter/foundation.dart';
import 'package:local_auth/local_auth.dart';

import 'ai/ai_service.dart';
import 'ai/ask_service.dart';
import 'ai/perception.dart';
import 'data/database.dart';
import 'engine/life_event.dart';
import 'engine/photo_reading.dart';
import 'engine/translation_check.dart';
import 'ingest/ingest_service.dart';
import 'notify/notification_service.dart';

/// The app's shared state. Screens listen to it with ListenableBuilder.
/// One global instance keeps things simple: `appState`.
class AppState extends ChangeNotifier {
  late AppDatabase db;
  late IngestService ingest;
  late AiService ai;
  late PerceptionService perception;
  late AskService asker;

  bool setupDone = false; // false until the user has seen the model setup screen
  bool _stopRequested = false;

  List<LifeEvent> events = [];
  DateTime selectedDay = _dayOf(DateTime.now());
  bool busy = false; // a scan or AI job is running
  String status = ''; // short message shown while busy
  double? progress; // 0..1 while the AI reads photos, null otherwise
  bool seenGuide = true; // false until the welcome guide has been shown once
  bool reduceMotion = false;
  bool ready = false;
  AnswerLanguage answerLanguage = AnswerLanguage.english; // language of Ask answers
  bool photoLimited = false; // Android only lets us see the photos you picked
  bool nightlyEnabled = false; // 9 pm "Today: X proven..." notification
  final notifications = NotificationService();
  bool lockEnabled = false; // fingerprint lock turned on in the menu
  bool locked = false; // true until the user unlocks
  String lockError = '';
  final _auth = LocalAuthentication();

  static DateTime _dayOf(DateTime t) => DateTime(t.year, t.month, t.day);

  Future<void> init() async {
    db = await AppDatabase.open();
    ingest = IngestService(db);
    ai = AiService(db);
    try {
      await ai.init();
    } catch (e) {
      ai.lastError = 'AI could not start: $e';
    }
    perception = PerceptionService(db, ai);
    asker = AskService(db, ai);
    setupDone = (await db.getSetting('setup_done')) == '1';
    reduceMotion = (await db.getSetting('reduce_motion')) == '1';
    seenGuide = (await db.getSetting('seen_guide')) == '1';
    // The photo reader improved (headlines, cleaner labels, look hash, text confidence): read old photos again once.
    if ((await db.getSetting('reading_version')) != '4') {
      await db.resetPhotoReading();
      await db.setSetting('reading_version', '4');
    }
    lockEnabled = (await db.getSetting('lock')) == '1';
    final lang = await db.getSetting('answer_language');
    answerLanguage = AnswerLanguage.values.where((l) => l.name == lang).firstOrNull ?? AnswerLanguage.english;
    locked = lockEnabled;
    events = await db.loadEvents();
    nightlyEnabled = (await db.getSetting('nightly')) == '1';
    photoLimited = (await db.getSetting('photo_access')) == 'limited';
    try {
      await notifications.init();
      if (nightlyEnabled) await notifications.scheduleTonight(events);
    } catch (e) {
      debugPrint('Notifications unavailable: $e');
    }
    // Open on today, or the last day before today that has events (not a future plan).
    selectedDay = _latestPastDay();
    ready = true;
    notifyListeners();
    // Look for new photos and read them straight away, no button needed.
    if (setupDone && !locked) _autoScan();
  }

  /// Scan + AI in the background when the app opens. Errors show on the home screen.
  bool _autoScanned = false; // only once per app start

  Future<void> _autoScan() async {
    if (_autoScanned) return;
    _autoScanned = true;
    try {
      await scan();
    } catch (e) {
      ai.lastError = 'Scan failed: $e';
      notifyListeners();
    }
  }

  Future<void> markGuideSeen() async {
    seenGuide = true;
    await db.setSetting('seen_guide', '1');
    notifyListeners();
  }

  /// Today if it has events, else the most recent earlier day with events.
  DateTime _latestPastDay() {
    final today = _dayOf(DateTime.now());
    final past = days.where((d) => !d.isAfter(today)).toList();
    return past.isEmpty ? today : past.last;
  }

  /// Events that touch the selected day.
  List<LifeEvent> get dayEvents {
    final start = selectedDay, end = selectedDay.add(const Duration(days: 1));
    return events.where((e) => e.start.isBefore(end) && !e.end.isBefore(start)).toList();
  }

  /// Share of the day's real (non-travel) events that are PROVEN: fills the glass.
  double get provenShare {
    final real = dayEvents.where((e) => !e.isTravel).toList();
    if (real.isEmpty) return 0;
    return real.where((e) => e.status == ClaimStatus.proven).length / real.length;
  }

  /// All days that have at least one event, oldest first.
  List<DateTime> get days => {for (final e in events) _dayOf(e.start)}.toList()..sort();

  void selectDay(DateTime d) {
    selectedDay = _dayOf(d);
    notifyListeners();
  }

  /// Move to the previous/next day that has events.
  void stepDay(int direction) {
    final list = days;
    if (list.isEmpty) return;
    final later = list.where((d) => direction > 0 ? d.isAfter(selectedDay) : d.isBefore(selectedDay)).toList();
    if (later.isEmpty) return;
    selectDay(direction > 0 ? later.first : later.last);
  }

  void setStatus(String s) {
    status = s;
    notifyListeners();
  }

  /// Read new photos and calendar entries, then rebuild events.
  Future<ScanResult?> scan() async {
    if (busy) return null;
    busy = true;
    setStatus('Asking for permission...');
    try {
      final result = await ingest.scan(onProgress: setStatus, onAccess: (limited) => photoLimited = limited);
      setStatus('Building timeline...');
      events = await ingest.rebuildEvents();
      _updateNightly();
      if (events.isNotEmpty && dayEvents.isEmpty) selectedDay = _latestPastDay();
      // Then read the new photos with on-device AI (can be stopped).
      await _perceive();
      return result;
    } finally {
      busy = false;
      setStatus('');
    }
  }

  /// Run OCR, labels, captions and embeddings on items that need them.
  Future<void> runAi() async {
    if (busy) return;
    busy = true;
    try {
      await _perceive();
    } finally {
      busy = false;
      setStatus('');
    }
  }

  Future<void> _perceive() async {
    _stopRequested = false;
    try {
      final n = await perception.run(
        shouldStop: () => _stopRequested,
        onProgress: setStatus,
        onCount: (done, total) => progress = total == 0 ? null : done / total,
        captionTargets: () async => pickCaptionTargets(events), // one photo per event
        // Show results early: newest photos are read first.
        onBatch: () async {
          events = await ingest.rebuildEvents();
          notifyListeners();
        },
      );
      if (n > 0 || ai.hasEmbedder) {
        setStatus('Updating timeline...');
        events = await ingest.rebuildEvents(); // captions + embeddings improve clusters and titles
        _updateNightly();
      }
    } catch (e) {
      ai.lastError = 'AI step failed: $e';
      debugPrint(ai.lastError);
    } finally {
      progress = null;
    }
  }

  /// Answer a question. Background photo captions pause and the caption being
  /// written is stopped, so the user's question gets the model straight away.
  Future<AskResult> ask(String question, {void Function(String soFar)? onText}) async {
    ai.userWaiting = true;
    await ai.interrupt();
    try {
      return await asker.ask(question, language: answerLanguage, onText: onText);
    } finally {
      ai.userWaiting = false; // captions carry on where they paused
    }
  }

  /// Ask the running AI job to stop after the current photo.
  void stopAi() => _stopRequested = true;

  Future<void> finishSetup() async {
    setupDone = true;
    await db.setSetting('setup_done', '1');
    notifyListeners();
    _autoScan(); // first scan starts right after setup
  }

  /// Recompute events from what is in the database (e.g. after AI captions).
  Future<void> rebuild() async {
    events = await ingest.rebuildEvents();
    _updateNightly();
    notifyListeners();
  }

  /// Show the phone's fingerprint / face / PIN dialog. True if it passed.
  Future<bool> _checkUser(String reason) async {
    try {
      if (!await _auth.isDeviceSupported()) {
        lockError = 'This phone has no screen lock set up.';
        return false;
      }
      return await _auth.authenticate(localizedReason: reason);
    } catch (e) {
      lockError = 'Unlock failed: $e';
      return false;
    }
  }

  Future<void> unlock() async {
    lockError = '';
    if (await _checkUser('Unlock LifeCache')) locked = false;
    notifyListeners();
    if (!locked && setupDone) _autoScan(); // first unlock after opening the app
  }

  /// Lock again when the app goes to the background (only if the lock is on).
  void relock() {
    if (lockEnabled && !locked) {
      locked = true;
      notifyListeners();
    }
  }

  /// Turn the lock on or off. Needs a successful fingerprint check either way.
  Future<void> setLock(bool on) async {
    lockError = '';
    if (!await _checkUser(on ? 'Turn on app lock' : 'Turn off app lock')) {
      notifyListeners();
      return;
    }
    lockEnabled = on;
    await db.setSetting('lock', on ? '1' : '0');
    notifyListeners();
  }

  /// "Forget this event": delete its evidence, embeddings, AI sentences and
  /// rows, then rebuild the timeline. A later scan will not add them back.
  Future<void> forget(LifeEvent e) async {
    await db.forgetEvent(e.key, e.evidenceIds);
    await rebuild();
  }

  /// "Which is right?" answer: [right] gets USER_CONFIRMED evidence (mass 0.95).
  Future<void> confirm(LifeEvent right, LifeEvent wrong) async {
    await db.confirmEvent(right, wrong);
    await rebuild();
  }

  /// "This is wrong": lowers the mass of this event's source types for you.
  Future<void> setWrong(LifeEvent e, bool wrong) async {
    await db.setWrongReport(e, wrong);
    await rebuild();
  }

  Future<void> setAnswerLanguage(AnswerLanguage l) async {
    answerLanguage = l;
    await db.setSetting('answer_language', l.name);
    notifyListeners();
  }

  /// Refresh tonight's summary with the newest counts (if the user turned it on).
  void _updateNightly() {
    if (nightlyEnabled) notifications.scheduleTonight(events).catchError((Object e) => debugPrint('$e'));
  }

  /// Turn the nightly summary on (asks for notification permission) or off.
  /// Returns a message for the user.
  Future<String> setNightly(bool on) async {
    if (on && !await notifications.requestPermission()) {
      return 'Notifications are blocked. Allow them in Android settings to get the nightly summary.';
    }
    nightlyEnabled = on;
    await db.setSetting('nightly', on ? '1' : '0');
    if (on) {
      await notifications.scheduleTonight(events);
    } else {
      await notifications.cancel();
    }
    notifyListeners();
    return on ? 'Nightly summary on: you will get it at 9 pm.' : 'Nightly summary off';
  }

  Future<void> setReduceMotion(bool on) async {
    reduceMotion = on;
    await db.setSetting('reduce_motion', on ? '1' : '0');
    notifyListeners();
  }
}

final appState = AppState();
