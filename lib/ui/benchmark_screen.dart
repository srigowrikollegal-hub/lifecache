import 'dart:io';

import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';

import '../ai/perception.dart';
import '../app_state.dart';
import '../engine/evidence.dart';
import '../ingest/ingest_service.dart';

/// Measures real time per pipeline stage on the N most recent photos.
/// Nothing is estimated: every number is a Stopwatch reading from this phone.
class BenchmarkScreen extends StatefulWidget {
  const BenchmarkScreen({super.key});

  @override
  State<BenchmarkScreen> createState() => _BenchmarkScreenState();
}

class _BenchmarkScreenState extends State<BenchmarkScreen> {
  // Long jobs may finish after the user leaves this screen: ignore updates then.
  @override
  void setState(VoidCallback fn) {
    if (mounted) super.setState(fn);
  }

  int _n = 10;
  bool _captions = false;
  bool _running = false;
  String _status = '';
  final _results = <(String, int, int)>[]; // (stage, items, total ms)
  List<Map<String, Object?>> _history = [];

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  Future<void> _loadHistory() async {
    final h = await appState.db.benchmarkRuns();
    setState(() => _history = h);
  }

  Future<void> _record(String stage, int items, int ms) async {
    _results.add((stage, items, ms));
    await appState.db.saveBenchmark(stage, items, ms);
    setState(() {});
  }

  Future<void> _run() async {
    if (appState.busy) return;
    setState(() {
      _running = true;
      _results.clear();
    });
    final p = appState.perception;
    final ai = appState.ai;
    try {
      // The N newest photos/screenshots already in the database.
      final all = await appState.db.allEvidence();
      final photos = all.where((e) => e.source != EvidenceSource.calendar).toList().reversed.take(_n).toList();
      final files = <File>[];
      final assets = <AssetEntity>[];
      for (final e in photos) {
        final a = await AssetEntity.fromId(e.sourceKey);
        final f = await a?.file;
        if (a != null && f != null) {
          assets.add(a);
          files.add(f);
        }
      }
      if (files.isEmpty) {
        setState(() => _status = 'No photos found. Scan your phone first.');
        return;
      }
      final n = files.length;
      final sw = Stopwatch();

      setState(() => _status = 'OCR on $n photos...');
      sw.start();
      for (final f in files) {
        await p.readText(f);
      }
      await _record('OCR (ML Kit)', n, sw.elapsedMilliseconds);

      setState(() => _status = 'Labels on $n photos...');
      sw.reset();
      for (final f in files) {
        await p.readLabels(f);
      }
      await _record('Labels (ML Kit)', n, sw.elapsedMilliseconds);

      if (_captions && ai.canCaption) {
        setState(() => _status = 'Captions on $n photos (slow)...');
        sw.reset();
        for (final a in assets) {
          final bytes = await p.smallJpeg(a);
          if (bytes != null) await ai.caption(bytes);
        }
        await _record('Caption (${ai.llmChoice!.name})', n, sw.elapsedMilliseconds);
      }

      if (ai.hasEmbedder) {
        setState(() => _status = 'Embeddings on $n items...');
        sw.reset();
        for (final e in photos) {
          await ai.embedDocument(textForEmbedding(e));
        }
        await _record('Embedding (Gecko)', photos.length, sw.elapsedMilliseconds);
      }

      setState(() => _status = 'Fact engine on all ${all.length} items...');
      sw.reset();
      await runEngineInBackground(all);
      await _record('Fact engine (isolate)', all.length, sw.elapsedMilliseconds);
      setState(() => _status = 'Done.');
    } catch (e) {
      setState(() => _status = 'Benchmark failed: $e');
    } finally {
      setState(() => _running = false);
      await _loadHistory();
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Benchmark')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Runs each stage on the most recent photos and measures the real time on this phone.'),
          const SizedBox(height: 12),
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 10, label: Text('10')),
              ButtonSegment(value: 25, label: Text('25')),
              ButtonSegment(value: 50, label: Text('50')),
            ],
            selected: {_n},
            onSelectionChanged: _running ? null : (s) => setState(() => _n = s.first),
          ),
          SwitchListTile(
            title: const Text('Include AI captions'),
            subtitle: Text(appState.ai.canCaption ? 'Slow: several seconds per photo' : 'Needs a vision model'),
            value: _captions && appState.ai.canCaption,
            onChanged: _running || !appState.ai.canCaption ? null : (v) => setState(() => _captions = v),
          ),
          FilledButton(onPressed: _running ? null : _run, child: Text(_running ? 'Running...' : 'Run benchmark')),
          const SizedBox(height: 8),
          Text(_status),
          const SizedBox(height: 12),
          if (_results.isNotEmpty) Text('This run', style: t.titleMedium),
          for (final (stage, items, ms) in _results)
            ListTile(
              dense: true,
              title: Text(stage),
              subtitle: Text('$items items'),
              trailing: Text('$ms ms total · ${(ms / items).toStringAsFixed(1)} ms/item'),
            ),
          const SizedBox(height: 12),
          Text('Saved runs', style: t.titleMedium),
          for (final r in _history)
            ListTile(
              dense: true,
              title: Text('${r['stage']}'),
              subtitle: Text(DateTime.fromMillisecondsSinceEpoch(r['created'] as int).toString().substring(0, 16)),
              trailing: Text('${r['total_ms']} ms / ${r['items']} = '
                  '${((r['total_ms'] as int) / (r['items'] as int)).toStringAsFixed(1)} ms/item'),
            ),
        ],
      ),
    );
  }
}
