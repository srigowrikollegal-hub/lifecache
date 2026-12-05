import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_image_labeling/google_mlkit_image_labeling.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path_provider/path_provider.dart';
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

  /// A 1280 px copy of the photo saved to a temp file. ML Kit reads this much
  /// faster than a full 50 MP photo, and it is still sharp enough for text.
  Future<File?> _readableCopy(AssetEntity asset) async {
    final bytes = await asset.thumbnailDataWithSize(const ThumbnailSize(1280, 1280), quality: 90);
    if (bytes == null) return null;
    final file = File('${(await getTemporaryDirectory()).path}/lifecache_read.jpg');
    return file.writeAsBytes(bytes, flush: true);
  }

  /// A small JPEG for the vision model (768 px is enough and saves memory).
  Future<Uint8List?> smallJpeg(AssetEntity asset) =>
      asset.thumbnailDataWithSize(const ThumbnailSize(768, 768), quality: 85);

  /// Process items that still need perception, newest first, in two passes:
  ///  1. text + labels for every photo (fast, no Gemma), saved one by one, so
  ///     closing the app loses nothing and plans can be matched early;
  ///  2. Gemma captions for at most [maxCaptions] photos (several seconds each).
  /// Stops early when [shouldStop] returns true. Returns how many were saved.
  Future<int> run({
    required bool Function() shouldStop,
    required void Function(String) onProgress,
    Future<void> Function()? onBatch, // called now and then to refresh the timeline
    void Function(int done, int total)? onCount, // for the progress bar
    int maxCaptions = 40,
  }) async {
    var done = 0;
    Object? failure; // one bad photo must not stop the rest

    final unread = await db.pendingPerception(1, limit: 100000);
    for (var i = 0; i < unread.length; i++) {
      if (shouldStop()) break;
      final (id, key, _) = unread[i];
      onProgress('Reading your photos: ${i + 1} of ${unread.length}');
      onCount?.call(i, unread.length);
      try {
        final asset = await AssetEntity.fromId(key);
        final file = asset == null ? null : await _readableCopy(asset);
        if (file == null) {
          // Photo was deleted from the phone: mark done so we don't retry forever.
          await db.savePerception(id, text: '', labels: const [], caption: '', level: 2);
          continue;
        }
        await db.savePerception(id,
            text: await readText(file), labels: await readLabels(file), caption: '', level: 1);
        done++;
        if (done == 5 || done % 50 == 0) await onBatch?.call();
      } catch (e) {
        failure = e;
        debugPrint('Perception failed for item $id: $e');
      }
    }
    if (done > 0) await onBatch?.call();

    if (ai.canCaption) {
      final uncaptioned = await db.pendingPerception(2, limit: maxCaptions);
      for (var i = 0; i < uncaptioned.length; i++) {
        if (shouldStop()) break;
        final (id, key, level) = uncaptioned[i];
        if (level < 1) continue; // its text reading failed above
        onProgress('AI is describing your newest photos: ${i + 1} of ${uncaptioned.length}');
        onCount?.call(i, uncaptioned.length);
        try {
          final asset = await AssetEntity.fromId(key);
          final bytes = asset == null ? null : await smallJpeg(asset);
          final caption = bytes == null ? null : await ai.caption(bytes);
          if (caption == null) continue; // try again next run
          final old = (await db.evidenceById(id))!;
          await db.savePerception(id, text: old.text, labels: old.labels, caption: caption, level: 2);
          done++;
          if (done % 5 == 0) await onBatch?.call();
        } catch (e) {
          failure = e;
          debugPrint('Caption failed for item $id: $e');
        }
      }
    }

    if (done == 0 && failure != null) throw failure;
    await embedPending(shouldStop: shouldStop, onProgress: onProgress);
    return done;
  }

  /// Give every item that has text a meaning vector (if the embedder is installed).
  Future<void> embedPending({required bool Function() shouldStop, required void Function(String) onProgress}) async {
    if (!ai.hasEmbedder) return;
    final items = await db.pendingEmbedding();
    for (var i = 0; i < items.length; i++) {
      if (shouldStop()) return;
      onProgress('Building search memory: ${i + 1} of ${items.length}');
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
