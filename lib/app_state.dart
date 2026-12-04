import 'package:flutter/foundation.dart';

import 'data/database.dart';
import 'engine/life_event.dart';
import 'ingest/ingest_service.dart';

/// The app's shared state. Screens listen to it with ListenableBuilder.
/// One global instance keeps things simple: `appState`.
class AppState extends ChangeNotifier {
  late AppDatabase db;
  late IngestService ingest;

  List<LifeEvent> events = [];
  DateTime selectedDay = _dayOf(DateTime.now());
  bool busy = false; // a scan or AI job is running
  String status = ''; // short message shown while busy
  bool reduceMotion = false;
  bool ready = false;

  static DateTime _dayOf(DateTime t) => DateTime(t.year, t.month, t.day);

  Future<void> init() async {
    db = await AppDatabase.open();
    ingest = IngestService(db);
    reduceMotion = (await db.getSetting('reduce_motion')) == '1';
    events = await db.loadEvents();
    // Open on the most recent day that has events.
    if (events.isNotEmpty) selectedDay = _dayOf(events.last.start);
    ready = true;
    notifyListeners();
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
      final result = await ingest.scan(onProgress: setStatus);
      setStatus('Building timeline...');
      events = await ingest.rebuildEvents();
      if (events.isNotEmpty && dayEvents.isEmpty) selectedDay = _dayOf(events.last.start);
      return result;
    } finally {
      busy = false;
      setStatus('');
    }
  }

  /// Recompute events from what is in the database (e.g. after AI captions).
  Future<void> rebuild() async {
    events = await ingest.rebuildEvents();
    notifyListeners();
  }

  Future<void> setReduceMotion(bool on) async {
    reduceMotion = on;
    await db.setSetting('reduce_motion', on ? '1' : '0');
    notifyListeners();
  }
}

final appState = AppState();
