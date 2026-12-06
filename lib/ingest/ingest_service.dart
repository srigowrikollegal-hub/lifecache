import 'dart:isolate';

import 'package:device_calendar/device_calendar.dart';
import 'package:photo_manager/photo_manager.dart';

import '../data/database.dart';
import '../engine/evidence.dart';
import '../engine/fact_engine.dart';
import '../engine/life_event.dart';
import '../engine/media_origin.dart';

/// Result of one scan, shown to the user.
class ScanResult {
  final int newPhotos;
  final int newCalendar;
  final bool photoPermission;
  final bool calendarPermission;
  final bool photoLimited; // Android "selected photos only": new photos are invisible
  const ScanResult(this.newPhotos, this.newCalendar, this.photoPermission, this.calendarPermission, this.photoLimited);
}

/// Reads photos and calendar entries from the phone into the database.
/// Incremental: items already in the database are skipped.
class IngestService {
  IngestService(this.db);
  final AppDatabase db;
  final _calendar = DeviceCalendarPlugin();

  static const _photoPermission = PermissionRequestOption(
    androidPermission: AndroidPermission(type: RequestType.image, mediaLocation: true),
  );

  /// Ask for photo (with location) and calendar access.
  /// Returns (photos readable, calendar readable, only some photos allowed).
  Future<(bool, bool, bool)> requestPermissions() async {
    final photo = await PhotoManager.requestPermissionExtend(requestOption: _photoPermission);
    final cal = await _calendar.requestPermissions();
    return (photo.hasAccess, cal.isSuccess && (cal.data ?? false), photo == PermissionState.limited);
  }

  /// Scan the last [days] days. Only looks at items newer than the last scan
  /// (minus a 1-day safety margin for photos that sync late).
  /// If photo access was ever partial, old photos may have been hidden, so the
  /// whole window is read again until one scan with full access has finished.
  /// [onAccess] reports partial access straight away, before the slow work.
  Future<ScanResult> scan(
      {int days = 30, void Function(String)? onProgress, void Function(bool limited)? onAccess}) async {
    final (photoOk, calOk, limited) = await requestPermissions();
    onAccess?.call(limited);
    final fullLastTime = await db.getSetting('photo_access') == 'full';
    final now = DateTime.now();
    var from = now.subtract(Duration(days: days));
    final last = await db.getSetting('last_scan_ms');
    if (last != null && fullLastTime && !limited) {
      final lastScan = DateTime.fromMillisecondsSinceEpoch(int.parse(last)).subtract(const Duration(days: 1));
      if (lastScan.isAfter(from)) from = lastScan;
    }

    final known = await db.knownSourceKeys();
    var photos = 0, calendar = 0;
    if (photoOk) await _dropReceivedOnce();
    if (photoOk) photos = await _scanPhotos(from, now, known, onProgress);
    if (calOk) calendar = await _scanCalendar(from, now, known);
    await db.setSetting('last_scan_ms', now.millisecondsSinceEpoch.toString());
    await db.setSetting('photo_access', !photoOk ? 'none' : (limited ? 'limited' : 'full'));
    return ScanResult(photos, calendar, photoOk, calOk, limited);
  }

  /// How many received pictures the last scan skipped (shown to the user).
  int skippedReceived = 0;

  /// Once: remove received pictures that older versions added to the database,
  /// and fill in the app name of older screenshots.
  Future<void> _dropReceivedOnce() async {
    if ((await db.getSetting('origin_filter')) == '2') return; // v2 also fills in screenshot app names
    for (final (id, key) in await db.photoKeys()) {
      final asset = await AssetEntity.fromId(key);
      if (asset == null) continue;
      if (isReceivedMedia(asset.relativePath ?? '')) {
        await db.deleteEvidence(id);
      } else {
        final app = appFromScreenshotName(asset.title ?? '');
        if (app.isNotEmpty) await db.setApp(id, app);
      }
    }
    await db.setSetting('origin_filter', '2');
  }

  Future<int> _scanPhotos(DateTime from, DateTime to, Set<String> known, void Function(String)? onProgress) async {
    final filter = FilterOptionGroup(
      createTimeCond: DateTimeCond(min: from, max: to),
      orders: const [OrderOption(type: OrderOptionType.createDate, asc: false)],
    );
    final total = await PhotoManager.getAssetCount(filterOption: filter, type: RequestType.image);
    var added = 0;
    skippedReceived = 0;
    const page = 100;
    for (var start = 0; start < total; start += page) {
      final assets = await PhotoManager.getAssetListRange(
          start: start, end: (start + page).clamp(0, total), filterOption: filter, type: RequestType.image);
      for (final a in assets) {
        if (known.contains(a.id)) continue;
        // Pictures sent to you (WhatsApp, downloads...) don't show what YOU did.
        if (isReceivedMedia(a.relativePath ?? '')) {
          skippedReceived++;
          continue;
        }
        // On Android 10+ GPS must be read separately (needs ACCESS_MEDIA_LOCATION).
        final ll = await a.latlngAsync();
        double? lat = ll?.latitude, lng = ll?.longitude;
        if (lat == 0 && lng == 0) lat = lng = null; // 0,0 means "no GPS"
        final path = (a.relativePath ?? '').toLowerCase();
        final title = (a.title ?? '').toLowerCase();
        final isScreenshot = path.contains('screenshot') || title.startsWith('screenshot');
        final source = isScreenshot
            ? EvidenceSource.screenshot
            : (lat != null ? EvidenceSource.gpsPhoto : EvidenceSource.photo);
        final app = isScreenshot ? appFromScreenshotName(a.title ?? '') : '';
        if (await db.insertEvidence(
            sourceKey: a.id, source: source, time: a.createDateTime, lat: lat, lng: lng, app: app)) {
          added++;
        }
      }
      onProgress?.call('Reading photos: ${(start + assets.length).clamp(0, total)} / $total');
    }
    return added;
  }

  Future<int> _scanCalendar(DateTime from, DateTime to, Set<String> known) async {
    final cals = await _calendar.retrieveCalendars();
    if (!cals.isSuccess || cals.data == null) return 0;
    var added = 0;
    for (final cal in cals.data!) {
      if (cal.id == null) continue;
      final res = await _calendar.retrieveEvents(
          cal.id, RetrieveEventsParams(startDate: from, endDate: to.add(const Duration(days: 1))));
      for (final e in res.data ?? <Event>[]) {
        // Skip all-day entries (birthdays, holidays): they have no real time.
        if (e.start == null || e.end == null || (e.allDay ?? false)) continue;
        final key = 'cal_${cal.id}_${e.eventId}_${e.start!.millisecondsSinceEpoch}';
        if (known.contains(key)) continue;
        final details = [e.location ?? '', e.description ?? ''].where((s) => s.trim().isNotEmpty).join('. ');
        final ok = await db.insertEvidence(
          sourceKey: key,
          source: EvidenceSource.calendar,
          time: e.start!.toLocal(),
          endTime: e.end!.toLocal(),
          caption: e.title ?? 'Calendar entry',
          text: details.length > 300 ? details.substring(0, 300) : details,
        );
        if (ok) added++;
      }
    }
    return added;
  }

  /// Run the fact engine on all evidence in a background isolate, then save.
  Future<List<LifeEvent>> rebuildEvents() async {
    // Your "This is wrong" reports lower the mass of the source types involved.
    final settings = EngineSettings(wrongReports: await db.wrongReportCounts());
    final events = await runEngineInBackground(await db.allEvidence(), settings);
    await db.replaceEvents(events);
    return events;
  }
}

/// Run the fact engine in a background isolate. Isolate.run copies the
/// evidence to a new isolate, so the UI never freezes. (Top-level function so
/// nothing else, like the database, gets copied along.)
Future<List<LifeEvent>> runEngineInBackground(List<EvidenceItem> evidence,
        [EngineSettings settings = const EngineSettings()]) =>
    Isolate.run(() => buildEvents(evidence, settings));
