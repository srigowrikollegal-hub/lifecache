// One piece of evidence: a photo, a screenshot or a calendar entry.
// Pure Dart (no Flutter imports) so it can run in a background isolate and in unit tests.

/// Where a piece of evidence came from.
enum EvidenceSource { gpsPhoto, photo, screenshot, calendar, voiceNote, userConfirmed }

/// How much each source type supports "this event happened" (Dempster-Shafer mass).
/// Values come from CLAUDE.md. Calendar is low because it only shows a plan.
const Map<EvidenceSource, double> defaultReliability = {
  EvidenceSource.gpsPhoto: 0.8,
  EvidenceSource.photo: 0.6,
  EvidenceSource.screenshot: 0.5,
  EvidenceSource.calendar: 0.3,
  EvidenceSource.voiceNote: 0.5,
  EvidenceSource.userConfirmed: 0.95, // you told the app "this one is right"
};

/// Short human label for a source, used in the UI and the Why panel.
String sourceLabel(EvidenceSource s) {
  switch (s) {
    case EvidenceSource.gpsPhoto:
      return 'Photo with GPS';
    case EvidenceSource.photo:
      return 'Photo (no GPS)';
    case EvidenceSource.screenshot:
      return 'Screenshot text';
    case EvidenceSource.calendar:
      return 'Calendar (planned)';
    case EvidenceSource.voiceNote:
      return 'Voice note';
    case EvidenceSource.userConfirmed:
      return 'Confirmed by you';
  }
}

class EvidenceItem {
  final int id; // database id, shown to users as "E12"
  final EvidenceSource source;
  final DateTime time; // when the photo was taken / calendar entry starts
  final DateTime? endTime; // only calendar entries have an end time
  final double? lat;
  final double? lng;
  final String text; // OCR text, or calendar title + location
  final List<String> labels; // ML Kit image labels
  final String caption; // one-line AI caption
  final List<double>? embedding; // semantic vector, null until computed
  final double reliability; // DS mass for "happened"
  final bool isSample; // true only for dev SAMPLE data, never used in results
  final String sourceKey; // photo asset id or calendar key, used to show the photo
  final int? dhash; // 64-bit "how it looks" fingerprint (photos only), null until read
  final String app; // app a screenshot was taken in, from its file name ('' if unknown)

  EvidenceItem({
    required this.id,
    required this.source,
    required this.time,
    this.endTime,
    this.lat,
    this.lng,
    this.text = '',
    this.labels = const [],
    this.caption = '',
    this.embedding,
    double? reliability,
    this.isSample = false,
    this.sourceKey = '',
    this.dhash,
    this.app = '',
  }) : reliability = reliability ?? defaultReliability[source]!;

  /// The ID users see and the AI must cite, e.g. "E12".
  String get label => 'E$id';

  bool get hasGps => lat != null && lng != null;

  /// End of this item in time. Photos are instants, so end = start.
  DateTime get end => endTime ?? time;

  /// All the words we know about this item, used for matching and embeddings.
  String get searchableText =>
      [caption, text, labels.join(', ')].where((s) => s.trim().isNotEmpty).join('. ');

  EvidenceItem copyWith({
    String? text,
    List<String>? labels,
    String? caption,
    List<double>? embedding,
    int? dhash,
  }) {
    return EvidenceItem(
      id: id,
      source: source,
      time: time,
      endTime: endTime,
      lat: lat,
      lng: lng,
      text: text ?? this.text,
      labels: labels ?? this.labels,
      caption: caption ?? this.caption,
      embedding: embedding ?? this.embedding,
      reliability: reliability,
      isSample: isSample,
      sourceKey: sourceKey,
      dhash: dhash ?? this.dhash,
      app: app,
    );
  }
}
