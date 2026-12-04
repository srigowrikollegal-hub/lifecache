import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';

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
          WhyPanel(event: event),
          const SizedBox(height: 20),
          Text('Evidence (${event.items.length})', style: Theme.of(context).textTheme.titleMedium),
          if (event.items.isEmpty) const Text('None. This event was inferred from a gap.'),
          for (final item in event.items) EvidenceTile(item: item),
        ],
      ),
    ),
  );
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
            child: SizedBox(width: 64, height: 64, child: _Thumb(item: item)),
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
class _Thumb extends StatelessWidget {
  const _Thumb({required this.item});
  final EvidenceItem item;

  Future<Uint8List?> _load() async {
    final asset = await AssetEntity.fromId(item.sourceKey);
    return asset?.thumbnailDataWithSize(const ThumbnailSize(160, 160));
  }

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).colorScheme.surfaceContainerHighest;
    if (item.source == EvidenceSource.calendar || item.sourceKey.isEmpty) {
      return ColoredBox(color: bg, child: const Icon(Icons.calendar_month));
    }
    return FutureBuilder<Uint8List?>(
      future: _load(),
      builder: (context, snap) => snap.data == null
          ? ColoredBox(color: bg, child: const Icon(Icons.image_outlined))
          : Image.memory(snap.data!, fit: BoxFit.cover),
    );
  }
}
