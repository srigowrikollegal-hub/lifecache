import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';

import '../app_state.dart';
import '../engine/evidence.dart';
import '../engine/life_event.dart';
import 'format.dart';
import 'why_panel.dart';

/// Opens the evidence drawer for one event: evidence list + Why panel.
void showEventSheet(BuildContext context, LifeEvent event) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      maxChildSize: 0.95,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
        children: [
          Row(children: [
            Expanded(child: Text(event.title, style: Theme.of(context).textTheme.titleLarge)),
            StatusChip(event.status),
          ]),
          Text('${fmtDateTime(event.start)} - ${fmtTime(event.end)}'),
          if (event.hasGps)
            Text('Near ${event.lat!.toStringAsFixed(4)}, ${event.lng!.toStringAsFixed(4)}',
                style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 16),
          if (!event.isTravel) ...[
            _FixIt(event: event),
            const SizedBox(height: 16),
          ],
          WhyPanel(event: event),
          const SizedBox(height: 20),
          Text('Evidence (${event.items.length})', style: Theme.of(context).textTheme.titleMedium),
          if (event.items.isEmpty) const Text('None. This event was inferred from a gap.'),
          for (final item in event.items) EvidenceTile(item: item),
          if (!event.isTravel) ...[
            const SizedBox(height: 24),
            OutlinedButton.icon(
              onPressed: () => _confirmForget(context, event),
              icon: const Icon(Icons.delete_forever_outlined),
              label: const Text('Forget this event'),
            ),
          ],
        ],
      ),
    ),
  );
}

/// Fix-it feedback: "Which is right?" for contradictions, and "This is wrong".
class _FixIt extends StatelessWidget {
  const _FixIt({required this.event});
  final LifeEvent event;

  Future<void> _run(BuildContext context, Future<void> Function() action, String done) async {
    Navigator.pop(context); // the drawer shows an old copy of the event, so close it
    final messenger = ScaffoldMessenger.of(context);
    await action();
    messenger.showSnackBar(SnackBar(content: Text(done)));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final others = [
      for (final key in event.why.conflictsWith)
        ...appState.events.where((e) => e.key == key),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (event.status == ClaimStatus.contradicted && others.isNotEmpty) ...[
        Text('Which is right?', style: t.titleMedium),
        const Text('Your answer is saved as evidence "Confirmed by you" (mass 0.95).'),
        for (final other in others)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              FilledButton.tonal(
                onPressed: () => _run(context, () => appState.confirm(event, other), 'Saved: this event is right'),
                child: Text('This one (${fmtTime(event.start)})'),
              ),
              OutlinedButton(
                onPressed: () => _run(context, () => appState.confirm(other, event), 'Saved: the other event is right'),
                child: Text('${other.title} (${fmtTime(other.start)})', overflow: TextOverflow.ellipsis),
              ),
            ]),
          ),
        const SizedBox(height: 12),
      ],
      FutureBuilder<Set<String>>(
        future: appState.db.wrongEventKeys(),
        builder: (context, snap) {
          final reported = snap.data?.contains(event.key) ?? false;
          return TextButton.icon(
            onPressed: snap.hasData
                ? () => _run(
                      context,
                      () => appState.setWrong(event, !reported),
                      reported ? 'Report removed' : 'Thanks. Sources in this event now count a little less for you.',
                    )
                : null,
            icon: Icon(reported ? Icons.undo : Icons.thumb_down_alt_outlined),
            label: Text(reported ? 'Undo "This is wrong"' : 'This is wrong'),
          );
        },
      ),
    ]);
  }
}

/// Ask first, then delete the event's evidence, embeddings and AI sentences.
Future<void> _confirmForget(BuildContext context, LifeEvent event) async {
  final yes = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Forget this event?'),
      content: Text('LifeCache will delete its ${event.items.length} evidence links, their AI text and '
          'embeddings, and any AI answers that cited them. Your photos and calendar are not touched. '
          'This cannot be undone.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Forget')),
      ],
    ),
  );
  if (yes != true || !context.mounted) return;
  Navigator.pop(context); // close the drawer
  await appState.forget(event);
}

/// One evidence item: thumbnail, source, time and what the AI read in it.
class EvidenceTile extends StatelessWidget {
  const EvidenceTile({super.key, required this.item});
  final EvidenceItem item;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(width: 64, height: 64, child: PhotoThumb(item: item)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${item.label} · ${sourceLabel(item.source)} · mass ${item.reliability}', style: t.labelMedium),
                Text(item.source == EvidenceSource.calendar
                    ? '${fmtTime(item.time)} - ${fmtTime(item.end)} (planned)'
                    : fmtDateTime(item.time)),
                if (item.caption.isNotEmpty) Text(item.caption, style: t.bodyMedium),
                if (item.labels.isNotEmpty) Text('Labels: ${item.labels.join(', ')}', style: t.bodySmall),
                if (item.text.isNotEmpty)
                  Text('Text: ${item.text}', maxLines: 4, overflow: TextOverflow.ellipsis, style: t.bodySmall),
                if (item.isSample) Text('SAMPLE data', style: t.bodySmall?.copyWith(color: Colors.red)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Loads a small thumbnail of the photo from the phone's gallery.
/// Thumbnails are kept in memory, so scrolling the timeline doesn't reload them.
class PhotoThumb extends StatefulWidget {
  const PhotoThumb({super.key, required this.item});
  final EvidenceItem item;

  @override
  State<PhotoThumb> createState() => _PhotoThumbState();
}

class _PhotoThumbState extends State<PhotoThumb> {
  static final _cache = <String, Future<Uint8List?>>{};
  Future<Uint8List?>? _future;

  @override
  void initState() {
    super.initState();
    final key = widget.item.sourceKey;
    if (_isPhoto) {
      _future = _cache.putIfAbsent(key, () async {
        final asset = await AssetEntity.fromId(key);
        return asset?.thumbnailDataWithSize(const ThumbnailSize(160, 160));
      });
    }
  }

  bool get _isPhoto =>
      widget.item.source != EvidenceSource.userConfirmed &&
      widget.item.source != EvidenceSource.calendar &&
      widget.item.sourceKey.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).colorScheme.surfaceContainerHighest;
    if (widget.item.source == EvidenceSource.userConfirmed) {
      return ColoredBox(color: bg, child: const Icon(Icons.verified_user_outlined));
    }
    if (!_isPhoto) return ColoredBox(color: bg, child: const Icon(Icons.calendar_month));
    return FutureBuilder<Uint8List?>(
      future: _future,
      builder: (context, snap) => snap.data == null
          ? ColoredBox(color: bg, child: const Icon(Icons.image_outlined))
          : Image.memory(snap.data!, fit: BoxFit.cover, gaplessPlayback: true),
    );
  }
}
