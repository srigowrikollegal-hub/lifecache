import 'dart:io';
import 'dart:typed_data';

import 'package:google_mlkit_image_labeling/google_mlkit_image_labeling.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:photo_manager/photo_manager.dart';

import '../data/database.dart';
import '../engine/evidence.dart';
import 'ai_service.dart';

/// Perception: turns each photo into text the engine and the LLM can use.
///  1. ML Kit text recognition: exact text (great for screenshots and slides).
///  2. ML Kit image labeling: objects in the photo ("Person", "Screen").
///  3. Gemma (vision): a one-line caption.
///  4. Gecko: an embedding (meaning vector) of all that text.
class PerceptionService {
  PerceptionService(this.db, this.ai);
  final AppDatabase db;
  final AiService ai;

  final _ocr = TextRecognizer(script: TextRecognitionScript.latin);
  final _labeler = ImageLabeler(options: ImageLabelerOptions(confidenceThreshold: 0.6));

  /// Exact text in the image (ML Kit). Long text is cut to 2000 characters.
  Future<String> readText(File file) async {
    final result = await _ocr.processImage(InputImage.fromFilePath(file.path));
    final text = result.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return text.length > 2000 ? text.substring(0, 2000) : text;
  }

  /// Up to 5 object labels (ML Kit), most confident first.
  Future<List<String>> readLabels(File file) async {
    final labels = await _labeler.processImage(InputImage.fromFilePath(file.path));
    labels.sort((a, b) => b.confidence.compareTo(a.confidence));
    return labels.take(5).map((l) => l.label).toList();
  }

  /// A small JPEG for the vision model (768 px is enough and saves memory).
  Future<Uint8List?> smallJpeg(AssetEntity asset) =>
      asset.thumbnailDataWithSize(const ThumbnailSize(768, 768), quality: 85);

  /// Process items that still need perception. Stops early when [shouldStop]
  /// returns true. At most [maxCaptions] captions per run, because each takes
  /// several seconds on a phone. Returns how many items were processed.
  Future<int> run({
    required bool Function() shouldStop,
    required void Function(String) onProgress,
    Future<void> Function()? onBatch, // called every few items to refresh the timeline
    int maxCaptions = 40,
  }) async {
    final target = ai.canCaption ? 2 : 1; // 2 = also wants an AI caption
    final pending = await db.pendingPerception(target);
    var done = 0, captions = 0;

    for (final (id, key, level) in pending) {
      if (shouldStop()) break;
      onProgress('Reading photos with AI: ${done + 1} / ${pending.length}');
      final asset = await AssetEntity.fromId(key);
      final file = await asset?.file;
      if (asset == null || file == null) {
        // Photo was deleted from the phone: mark done so we don't retry forever.
        await db.savePerception(id, text: '', labels: const [], caption: '', level: 2);
        continue;
      }
      // Keep earlier OCR/labels if this item already had them.
      final old = await db.evidenceById(id);
      final text = level >= 1 ? old!.text : await readText(file);
      final labels = level >= 1 ? old!.labels : await readLabels(file);

      var caption = old?.caption ?? '';
      var newLevel = 1;
      if (target == 2 && captions < maxCaptions) {
        final bytes = await smallJpeg(asset);
        if (bytes != null) caption = await ai.caption(bytes) ?? caption;
        captions++;
        newLevel = 2;
      }
      // Already had OCR and no caption was added this run: nothing new to save
      // (saving would needlessly clear its embedding).
      if (level >= 1 && newLevel == 1) continue;
      await db.savePerception(id, text: text, labels: labels, caption: caption, level: newLevel);
      done++;
      if (done % 5 == 0) await onBatch?.call();
    }
    await embedPending(shouldStop: shouldStop, onProgress: onProgress);
    return done;
  }

  /// Give every item that has text a meaning vector (if the embedder is installed).
  Future<void> embedPending({required bool Function() shouldStop, required void Function(String) onProgress}) async {
    if (!ai.hasEmbedder) return;
    final items = await db.pendingEmbedding();
    for (var i = 0; i < items.length; i++) {
      if (shouldStop()) return;
      onProgress('Building semantic memory: ${i + 1} / ${items.length}');
      final vector = await ai.embedDocument(textForEmbedding(items[i]));
      if (vector != null) await db.saveEmbedding(items[i].id, vector);
    }
  }

  Future<void> dispose() async {
    await _ocr.close();
    await _labeler.close();
  }
}

/// The text we embed for an item. Items with no text at all fall back to
/// their source name, so they still get a (neutral) vector.
String textForEmbedding(EvidenceItem e) =>
    e.searchableText.isEmpty ? sourceLabel(e.source) : e.searchableText;
