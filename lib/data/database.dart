import 'dart:convert';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../engine/claim_verifier.dart';
import '../engine/evidence.dart';
import '../engine/feedback.dart';
import '../engine/life_event.dart';

/// All on-device storage. One SQLite file, nothing leaves the phone.
class AppDatabase {
  AppDatabase._(this.db);
  final Database db;

  static AppDatabase? _instance;

  /// Open (or create) the database once and reuse it.
  static Future<AppDatabase> open() async {
    if (_instance != null) return _instance!;
    final path = p.join(await getDatabasesPath(), 'lifecache.db');
    final db = await openDatabase(path, version: 1, onCreate: _create, onOpen: _addExtraTables);
    return _instance = AppDatabase._(db);
  }

  /// Tables added after version 1. "IF NOT EXISTS" makes this safe on every open.
  static Future<void> _addExtraTables(Database db) async {
    // dhash column was added later: add it to older databases once.
    final cols = await db.rawQuery('PRAGMA table_info(evidence)');
    if (!cols.any((c) => c['name'] == 'dhash')) await db.execute('ALTER TABLE evidence ADD COLUMN dhash INTEGER');
    if (!cols.any((c) => c['name'] == 'app')) {
      await db.execute("ALTER TABLE evidence ADD COLUMN app TEXT NOT NULL DEFAULT ''");
    }
    // Source keys the user asked us to forget, so a later scan never re-adds them.
    // Only the photo/calendar key is kept, no content.
    await db.execute('CREATE TABLE IF NOT EXISTS forgotten(source_key TEXT PRIMARY KEY, created INTEGER NOT NULL)');
    // "This is wrong" reports: one row per event, with the source types it used.
    // Memory practice quiz results.
    await db.execute('CREATE TABLE IF NOT EXISTS quiz_scores(id INTEGER PRIMARY KEY AUTOINCREMENT, created INTEGER NOT NULL, score INTEGER NOT NULL, total INTEGER NOT NULL)');
    await db.execute('CREATE TABLE IF NOT EXISTS wrong_reports(event_key TEXT PRIMARY KEY, sources TEXT NOT NULL, created INTEGER NOT NULL)');
  }

  static Future<void> _create(Database db, int version) async {
    // Evidence: one row per photo / screenshot / calendar entry.
    await db.execute('''
      CREATE TABLE evidence(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        source_key TEXT UNIQUE NOT NULL,   -- photo asset id or calendar event id
        source TEXT NOT NULL,
        time INTEGER NOT NULL,             -- milliseconds since 1970
        end_time INTEGER,
        lat REAL, lng REAL,
        text TEXT NOT NULL DEFAULT '',
        labels TEXT NOT NULL DEFAULT '[]', -- JSON list
        caption TEXT NOT NULL DEFAULT '',
        embedding BLOB,                    -- float32 vector
        reliability REAL NOT NULL,
        perceived INTEGER NOT NULL DEFAULT 0, -- 0 nothing, 1 OCR + labels, 2 also AI caption
        is_sample INTEGER NOT NULL DEFAULT 0,
        dhash INTEGER,                     -- 64-bit look fingerprint, for near-duplicates
        app TEXT NOT NULL DEFAULT ''       -- app a screenshot was taken in
      )''');
    await db.execute('CREATE INDEX idx_evidence_time ON evidence(time)');

    // Events: the engine's output, saved so the timeline opens instantly.
    await db.execute('''
      CREATE TABLE events(
        key TEXT PRIMARY KEY,
        start INTEGER NOT NULL,
        end_time INTEGER NOT NULL,
        title TEXT NOT NULL,
        status TEXT NOT NULL,
        is_travel INTEGER NOT NULL,
        lat REAL, lng REAL,
        evidence_ids TEXT NOT NULL,        -- JSON list of evidence ids
        why TEXT NOT NULL                  -- JSON Why-panel data
      )''');
    await db.execute('CREATE INDEX idx_events_start ON events(start)');

    // Verifier output for every Ask answer (used by the Evaluation screen).
    await db.execute('''
      CREATE TABLE verifier_results(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        created INTEGER NOT NULL,
        question TEXT NOT NULL,
        sentence TEXT NOT NULL,
        result TEXT NOT NULL               -- JSON SentenceCheck
      )''');

    // The user's correct / incorrect marks.
    await db.execute('''
      CREATE TABLE eval_marks(
        target_type TEXT NOT NULL,         -- 'event' or 'sentence'
        target_key TEXT NOT NULL,
        shown_status TEXT NOT NULL,        -- what the app said (proven/guessed/...)
        correct INTEGER NOT NULL,          -- 1 correct, 0 incorrect
        created INTEGER NOT NULL,
        PRIMARY KEY(target_type, target_key)
      )''');

    // Benchmark runs: real measured timings.
    await db.execute('''
      CREATE TABLE benchmark_runs(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        created INTEGER NOT NULL,
        stage TEXT NOT NULL,
        items INTEGER NOT NULL,
        total_ms INTEGER NOT NULL
      )''');

    await db.execute('CREATE TABLE settings(key TEXT PRIMARY KEY, value TEXT NOT NULL)');
  }

  // ---------- evidence ----------

  /// Insert new evidence. Returns false if we already had it (incremental scan).
  Future<bool> insertEvidence({
    required String sourceKey,
    required EvidenceSource source,
    required DateTime time,
    DateTime? endTime,
    double? lat,
    double? lng,
    String text = '',
    String caption = '',
    String app = '',
  }) async {
    final id = await db.insert(
      'evidence',
      {
        'source_key': sourceKey,
        'source': source.name,
        'time': time.millisecondsSinceEpoch,
        'end_time': endTime?.millisecondsSinceEpoch,
        'lat': lat,
        'lng': lng,
        'text': text,
        'caption': caption,
        'app': app,
        'reliability': defaultReliability[source],
        // Calendar entries and your own confirmations need no image processing.
        'perceived': source == EvidenceSource.calendar || source == EvidenceSource.userConfirmed ? 2 : 0,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    return id != 0;
  }

  /// Keys the scan must skip: ones we already have, plus ones the user forgot.
  Future<Set<String>> knownSourceKeys() async {
    final rows = await db.query('evidence', columns: ['source_key']);
    final gone = await db.query('forgotten', columns: ['source_key']);
    return {for (final r in [...rows, ...gone]) r['source_key'] as String};
  }

  /// "Forget this event": deletes its evidence rows (with their embeddings),
  /// the event row, every stored AI sentence that cited this evidence, and
  /// evaluation marks on them. Remembers only the source keys so a re-scan skips them.
  Future<void> forgetEvent(String eventKey, List<int> evidenceIds) async {
    if (evidenceIds.isEmpty) return;
    final labels = {for (final id in evidenceIds) 'E$id'};
    final marks = List.filled(evidenceIds.length, '?').join(',');
    final now = DateTime.now().millisecondsSinceEpoch;

    // Verifier sentences that cite any of these items.
    final sentenceIds = [
      for (final (id, _, check) in await verifierResults())
        if (check.cited.any(labels.contains)) id,
    ];

    await db.transaction((txn) async {
      final keys = await txn.query('evidence', columns: ['source_key'], where: 'id IN ($marks)', whereArgs: evidenceIds);
      for (final k in keys) {
        await txn.insert('forgotten', {'source_key': k['source_key'], 'created': now},
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await txn.delete('evidence', where: 'id IN ($marks)', whereArgs: evidenceIds);
      await txn.delete('events', where: 'key = ?', whereArgs: [eventKey]);
      await txn.delete('wrong_reports', where: 'event_key = ?', whereArgs: [eventKey]);
      await txn.delete('eval_marks', where: 'target_type = ? AND target_key = ?', whereArgs: ['event', eventKey]);
      for (final id in sentenceIds) {
        await txn.delete('verifier_results', where: 'id = ?', whereArgs: [id]);
        await txn.delete('eval_marks', where: 'target_type = ? AND target_key = ?', whereArgs: ['sentence', '$id']);
      }
    });
  }

  /// Save AI perception results for one item. [level] 1 = OCR + labels, 2 = also caption.
  /// The old embedding is cleared because the text changed.
  Future<void> savePerception(int id,
          {required String text, required List<String> labels, required String caption, required int level, int? dhash}) =>
      db.update('evidence', {
        'text': text,
        'labels': jsonEncode(labels),
        'caption': caption,
        'perceived': level,
        'embedding': null,
        'dhash': ?dhash, // only written when we have one
      }, where: 'id = ?', whereArgs: [id]);

  /// Set the app name of a screenshot (backfill for older scans).
  Future<void> setApp(int id, String app) => db.update('evidence', {'app': app}, where: 'id = ?', whereArgs: [id]);

  /// Remove one evidence row (used for received pictures; events are rebuilt after).
  Future<void> deleteEvidence(int id) => db.delete('evidence', where: 'id = ?', whereArgs: [id]);

  /// Photo rows (id, asset key), used to drop received pictures from older scans.
  Future<List<(int, String)>> photoKeys() async {
    final rows = await db.query('evidence',
        columns: ['id', 'source_key'], where: "source IN ('photo', 'gpsPhoto', 'screenshot')");
    return [for (final r in rows) (r['id'] as int, r['source_key'] as String)];
  }

  /// Read all photos again with the improved reader (keeps AI captions).
  Future<void> resetPhotoReading() => db.update('evidence', {'perceived': 0, 'text': '', 'labels': '[]', 'embedding': null},
      where: "source NOT IN ('calendar', 'userConfirmed') AND caption = ''");

  Future<void> saveEmbedding(int id, List<double> vector) => db.update(
      'evidence', {'embedding': Float32List.fromList(vector).buffer.asUint8List()},
      where: 'id = ?', whereArgs: [id]);

  /// Items below perception [level], newest first. Each row: (id, source_key, current level).
  Future<List<(int, String, int)>> pendingPerception(int level, {int limit = 1000}) async {
    final rows = await db.query('evidence',
        columns: ['id', 'source_key', 'perceived'], where: 'perceived < ?', whereArgs: [level], orderBy: 'time DESC', limit: limit);
    return [for (final r in rows) (r['id'] as int, r['source_key'] as String, r['perceived'] as int)];
  }

  Future<EvidenceItem?> evidenceById(int id) async {
    final rows = await db.query('evidence', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : _toItem(rows.first);
  }

  /// Items with text but no embedding yet.
  Future<List<EvidenceItem>> pendingEmbedding() async {
    // Your confirmations are not embedded: they are not searched, only counted.
    final rows = await db.query('evidence',
        where: 'embedding IS NULL AND perceived >= 1 AND source != ?', whereArgs: [EvidenceSource.userConfirmed.name], orderBy: 'time DESC');
    return rows.map(_toItem).toList();
  }

  Future<List<EvidenceItem>> allEvidence() async =>
      (await db.query('evidence', orderBy: 'time')).map(_toItem).toList();

  Future<List<EvidenceItem>> evidenceBetween(DateTime from, DateTime to) async {
    final rows = await db.query('evidence',
        where: 'time >= ? AND time < ?', whereArgs: [from.millisecondsSinceEpoch, to.millisecondsSinceEpoch], orderBy: 'time');
    return rows.map(_toItem).toList();
  }

  Future<String?> sourceKeyOf(int id) async {
    final rows = await db.query('evidence', columns: ['source_key'], where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : rows.first['source_key'] as String;
  }

  Future<int> evidenceCount() async =>
      Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM evidence')) ?? 0;

  static EvidenceItem _toItem(Map<String, Object?> r) {
    final blob = r['embedding'] as Uint8List?;
    return EvidenceItem(
      id: r['id'] as int,
      source: EvidenceSource.values.byName(r['source'] as String),
      time: DateTime.fromMillisecondsSinceEpoch(r['time'] as int),
      endTime: r['end_time'] == null ? null : DateTime.fromMillisecondsSinceEpoch(r['end_time'] as int),
      lat: r['lat'] as double?,
      lng: r['lng'] as double?,
      text: r['text'] as String,
      labels: List<String>.from(jsonDecode(r['labels'] as String)),
      caption: r['caption'] as String,
      // Copy the bytes into a fresh, aligned buffer before viewing them as floats.
      embedding: blob == null ? null : Float32List.view(Uint8List.fromList(blob).buffer).toList(),
      reliability: (r['reliability'] as num).toDouble(),
      isSample: (r['is_sample'] as int) == 1,
      sourceKey: r['source_key'] as String,
      dhash: r['dhash'] as int?,
      app: r['app'] as String? ?? '',
    );
  }

  // ---------- events ----------

  /// Replace all saved events with a fresh engine result (one transaction).
  Future<void> replaceEvents(List<LifeEvent> events) async {
    await db.transaction((txn) async {
      await txn.delete('events');
      final batch = txn.batch();
      for (final e in events) {
        batch.insert('events', {
          'key': e.key,
          'start': e.start.millisecondsSinceEpoch,
          'end_time': e.end.millisecondsSinceEpoch,
          'title': e.title,
          'status': e.status.name,
          'is_travel': e.isTravel ? 1 : 0,
          'lat': e.lat,
          'lng': e.lng,
          'evidence_ids': jsonEncode(e.evidenceIds),
          'why': jsonEncode(e.why.toJson()),
        });
      }
      await batch.commit(noResult: true);
    });
  }

  /// Load saved events and re-attach their evidence items.
  Future<List<LifeEvent>> loadEvents() async {
    final items = {for (final e in await allEvidence()) e.id: e};
    final rows = await db.query('events', orderBy: 'start');
    return [
      for (final r in rows)
        LifeEvent(
          key: r['key'] as String,
          start: DateTime.fromMillisecondsSinceEpoch(r['start'] as int),
          end: DateTime.fromMillisecondsSinceEpoch(r['end_time'] as int),
          title: r['title'] as String,
          status: ClaimStatus.values.byName(r['status'] as String),
          isTravel: (r['is_travel'] as int) == 1,
          lat: r['lat'] as double?,
          lng: r['lng'] as double?,
          items: [
            for (final id in List<int>.from(jsonDecode(r['evidence_ids'] as String)))
              if (items[id] != null) items[id]!,
          ],
          why: WhyData.fromJson(jsonDecode(r['why'] as String)),
        ),
    ];
  }

  // ---------- verifier, evaluation, benchmark, settings ----------

  Future<void> saveVerifierResults(String question, List<SentenceCheck> checks) async {
    final batch = db.batch();
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final c in checks) {
      batch.insert('verifier_results',
          {'created': now, 'question': question, 'sentence': c.sentence, 'result': jsonEncode(c.toJson())});
    }
    await batch.commit(noResult: true);
  }

  /// All stored verifier results, newest first, with their row id.
  Future<List<(int, String, SentenceCheck)>> verifierResults() async {
    final rows = await db.query('verifier_results', orderBy: 'id DESC');
    return [
      for (final r in rows)
        (r['id'] as int, r['question'] as String, SentenceCheck.fromJson(jsonDecode(r['result'] as String))),
    ];
  }

  Future<void> setMark(String type, String key, String shownStatus, bool correct) => db.insert(
        'eval_marks',
        {
          'target_type': type,
          'target_key': key,
          'shown_status': shownStatus,
          'correct': correct ? 1 : 0,
          'created': DateTime.now().millisecondsSinceEpoch,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  Future<void> clearMark(String type, String key) =>
      db.delete('eval_marks', where: 'target_type = ? AND target_key = ?', whereArgs: [type, key]);

  /// Marks as (type, key) -> (shownStatus, correct).
  Future<Map<(String, String), (String, bool)>> marks() async {
    final rows = await db.query('eval_marks');
    return {
      for (final r in rows)
        (r['target_type'] as String, r['target_key'] as String): (r['shown_status'] as String, (r['correct'] as int) == 1),
    };
  }

  Future<void> saveBenchmark(String stage, int items, int totalMs) => db.insert('benchmark_runs', {
        'created': DateTime.now().millisecondsSinceEpoch,
        'stage': stage,
        'items': items,
        'total_ms': totalMs,
      });

  Future<List<Map<String, Object?>>> benchmarkRuns() => db.query('benchmark_runs', orderBy: 'id DESC', limit: 50);

  /// "Which is right?": store your answer as USER_CONFIRMED evidence for [right],
  /// and remove any earlier confirmation of the event you said is wrong.
  Future<void> confirmEvent(LifeEvent right, LifeEvent wrong) async {
    int anchor(LifeEvent e) =>
        e.items.where((i) => i.source != EvidenceSource.userConfirmed).map((i) => i.id).reduce((a, b) => a < b ? a : b);
    await db.delete('evidence', where: 'source_key = ?', whereArgs: [confirmKeyFor(anchor(wrong))]);
    await insertEvidence(
      sourceKey: confirmKeyFor(anchor(right)),
      source: EvidenceSource.userConfirmed,
      time: right.start,
      lat: right.lat,
      lng: right.lng,
      text: 'You said this event is right (not ${wrong.title} at ${wrong.start.hour}:${wrong.start.minute.toString().padLeft(2, '0')}).',
    );
  }

  /// "This is wrong" on/off for one event.
  Future<void> setWrongReport(LifeEvent e, bool wrong) async {
    if (!wrong) {
      await db.delete('wrong_reports', where: 'event_key = ?', whereArgs: [e.key]);
      return;
    }
    final sources = {for (final i in e.items) if (i.source != EvidenceSource.userConfirmed) i.source.name};
    await db.insert('wrong_reports',
        {'event_key': e.key, 'sources': sources.join(','), 'created': DateTime.now().millisecondsSinceEpoch},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<Set<String>> wrongEventKeys() async =>
      {for (final r in await db.query('wrong_reports', columns: ['event_key'])) r['event_key'] as String};

  /// How many events you marked wrong used each source type.
  Future<Map<EvidenceSource, int>> wrongReportCounts() async {
    final counts = <EvidenceSource, int>{};
    for (final r in await db.query('wrong_reports', columns: ['sources'])) {
      for (final name in (r['sources'] as String).split(',')) {
        final src = EvidenceSource.values.where((v) => v.name == name);
        if (src.isNotEmpty) counts[src.first] = (counts[src.first] ?? 0) + 1;
      }
    }
    return counts;
  }

  Future<void> saveQuizScore(int score, int total) => db.insert(
      'quiz_scores', {'created': DateTime.now().millisecondsSinceEpoch, 'score': score, 'total': total});

  /// Past quiz results, newest first: (when, score, total).
  Future<List<(DateTime, int, int)>> quizScores() async => [
        for (final r in await db.query('quiz_scores', orderBy: 'id DESC', limit: 30))
          (DateTime.fromMillisecondsSinceEpoch(r['created'] as int), r['score'] as int, r['total'] as int),
      ];

  Future<String?> getSetting(String key) async {
    final rows = await db.query('settings', where: 'key = ?', whereArgs: [key]);
    return rows.isEmpty ? null : rows.first['value'] as String;
  }

  Future<void> setSetting(String key, String value) =>
      db.insert('settings', {'key': key, 'value': value}, conflictAlgorithm: ConflictAlgorithm.replace);
}
