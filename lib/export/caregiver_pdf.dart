import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../engine/evidence.dart';
import '../engine/life_event.dart';

// Caregiver PDF: one day's PROVEN events only. Built on the phone.
// It is only shared when the user taps Share (see caregiver_screen.dart).

/// The events that go into the PDF: PROVEN, not travel, touching [day], in time order.
List<LifeEvent> caregiverEvents(List<LifeEvent> events, DateTime day) {
  final start = DateTime(day.year, day.month, day.day);
  final end = start.add(const Duration(days: 1));
  return events
      .where((e) =>
          e.status == ClaimStatus.proven && !e.isTravel && e.start.isBefore(end) && !e.end.isBefore(start))
      .toList()
    ..sort((a, b) => a.start.compareTo(b.start));
}

/// The built-in PDF font only has Latin letters. Other characters (e.g. Hindi
/// or Kannada calendar titles) become "?" instead of empty boxes.
String pdfSafe(String s) => String.fromCharCodes(s.runes.map((r) => r < 256 ? r : 0x3F));

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String _hm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
String _date(DateTime t) => '${t.day} ${_months[t.month - 1]} ${t.year}';

/// What kinds of evidence back an event, e.g. "2 Photo with GPS, 1 Calendar (planned)".
String evidenceSummary(LifeEvent e) {
  final counts = <String, int>{};
  for (final i in e.items) {
    counts[sourceLabel(i.source)] = (counts[sourceLabel(i.source)] ?? 0) + 1;
  }
  return counts.entries.map((c) => '${c.value} ${c.key}').join(', ');
}

/// Build the PDF bytes. No photos and no GPS coordinates are included.
Future<Uint8List> buildCaregiverPdf(List<LifeEvent> events, DateTime day, {DateTime? now}) {
  final rows = caregiverEvents(events, day);
  final doc = pw.Document(title: 'LifeCache ${_date(day)}', creator: 'LifeCache');
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(36),
    build: (context) => [
      pw.Text('What happened on ${_date(day)}', style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold)),
      pw.SizedBox(height: 6),
      pw.Text('Only PROVEN events are listed: the phone\'s own evidence gives a belief of 70% or more. '
          'Guessed and contradicted events are left out. No photos or locations are included.'),
      pw.SizedBox(height: 16),
      if (rows.isEmpty)
        pw.Text('No proven events on this day.')
      else
        pw.TableHelper.fromTextArray(
          headers: ['Time', 'What', 'Belief', 'Evidence'],
          data: [
            for (final e in rows)
              [
                '${_hm(e.start)}-${_hm(e.end)}',
                pdfSafe(e.title),
                '${(e.why.belief * 100).round()}%',
                pdfSafe(evidenceSummary(e)),
              ],
          ],
          columnWidths: {
            0: const pw.FixedColumnWidth(80),
            1: const pw.FlexColumnWidth(3),
            2: const pw.FixedColumnWidth(50),
            3: const pw.FlexColumnWidth(2),
          },
          headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
          cellAlignment: pw.Alignment.centerLeft,
        ),
      pw.SizedBox(height: 20),
      pw.Text('Made on the phone by LifeCache on ${_date(now ?? DateTime.now())} at ${_hm(now ?? DateTime.now())}. '
          'Not a medical record.',
          style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
    ],
  ));
  return doc.save();
}
