import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../app_state.dart';
import '../export/caregiver_pdf.dart';
import 'format.dart';

/// Shows what the caregiver PDF will contain. Nothing leaves the phone until
/// the user taps Share and picks an app.
class CaregiverScreen extends StatefulWidget {
  const CaregiverScreen({super.key});

  @override
  State<CaregiverScreen> createState() => _CaregiverScreenState();
}

class _CaregiverScreenState extends State<CaregiverScreen> {
  bool _working = false;

  Future<void> _share() async {
    setState(() => _working = true);
    try {
      final day = appState.selectedDay;
      final bytes = await buildCaregiverPdf(appState.events, day);
      // Written to the app's private cache folder, then handed to the share sheet.
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/lifecache_${day.year}-${day.month}-${day.day}.pdf');
      await file.writeAsBytes(bytes);
      await SharePlus.instance.share(ShareParams(files: [XFile(file.path)], subject: 'LifeCache: ${fmtDay(day)}'));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not make the PDF: $e')));
    }
    if (mounted) setState(() => _working = false);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final rows = caregiverEvents(appState.events, appState.selectedDay);
    return Scaffold(
      appBar: AppBar(title: const Text('Caregiver PDF')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(fmtDay(appState.selectedDay), style: t.titleLarge),
          const SizedBox(height: 4),
          const Text('Only PROVEN events go in the PDF. No photos or locations. '
              'Nothing is sent until you tap Share and choose an app.'),
          const SizedBox(height: 16),
          if (rows.isEmpty) const Text('No proven events on this day. Pick another day on the timeline.'),
          for (final e in rows)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Text(fmtTime(e.start)),
              title: Text(e.title),
              subtitle: Text('Belief ${pct(e.why.belief)} · ${evidenceSummary(e)}'),
            ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: rows.isEmpty || _working ? null : _share,
            icon: const Icon(Icons.share),
            label: Text(_working ? 'Making PDF…' : 'Share PDF'),
          ),
        ],
      ),
    );
  }
}
