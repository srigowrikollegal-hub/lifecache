import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_image_labeling/google_mlkit_image_labeling.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';

import '../data/database.dart';
import '../engine/dhash.dart';
import '../engine/evidence.dart';
import '../engine/photo_reading.dart';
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

  /// Exact text in the image (ML Kit), with the headline (largest font) first.
  Future<String> readText(File file) async {
    final result = await _ocr.processImage(InputImage.fromFilePath(file.path));
    final lines = [
      for (final b in result.blocks)
        for (final l in b.lines) (text: l.text, height: l.boundingBox.height, confidence: l.confidence),
    ];
    return orderText(lines);
  }

  /// Up to 3 confident, specific object labels (ML Kit). Vague ones like "Font" are dropped.
  Future<List<String>> readLabels(File file) async {
    final labels = await _labeler.processImage(InputImage.fromFilePath(file.path));
    return cleanLabels([for (final l in labels) (label: l.label, confidence: l.confidence)]);
  }

  /// A 1280 px copy of the photo saved to a temp file. ML Kit reads this much
  /// faster than a full 50 MP photo, and it is still sharp enough for text.
  Future<File?> _readableCopy(AssetEntity asset) async {
    final bytes = await asset.thumbnailDataWithSize(const ThumbnailSize(1280, 1280), quality: 90);
    if (bytes == null) return null;
    final file = File('${(await getTemporaryDirectory()).path}/lifecache_read.jpg');
    return file.writeAsBytes(bytes, flush: true);
  }

  /// The picture's dHash: shrink it to 9 x 8 pixels, make it gray, compare neighbours.
  Future<int?> lookHash(File file) async {
    final codec = await ui.instantiateImageCodec(await file.readAsBytes(), targetWidth: 9, targetHeight: 8);
    final image = (await codec.getNextFrame()).image;
    final rgba = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    codec.dispose();
    if (rgba == null) return null;
    final px = rgba.buffer.asUint8List();
    final gray = [
      for (var i = 0; i < 72; i++) (0.299 * px[i * 4] + 0.587 * px[i * 4 + 1] + 0.114 * px[i * 4 + 2]).round(),
    ];
    return dHash(gray);
  }

  /// A small JPEG for the vision model (768 px is enough and saves memory).
  Future<Uint8List?> smallJpeg(AssetEntity asset) =>
      asset.thumbnailDataWithSize(const ThumbnailSize(768, 768), quality: 85);

  /// Process items that still need perception, newest first, in two passes:
  ///  1. text + labels for every photo (fast, no Gemma), saved one by one, so
  ///     closing the app loses nothing and plans can be matched early;
  ///  2. Gemma captions for the photos [captionTargets] picks: one per event (several seconds each).
  /// Stops early when [shouldStop] returns true. Returns how many were saved.
  Future<int> run({
    required bool Function() shouldStop,
    required void Function(String) onProgress,
    Future<void> Function()? onBatch, // called now and then to refresh the timeline
    void Function(int done, int total)? onCount, // for the progress bar
    Future<List<int>> Function()? captionTargets, // which photos the vision AI describes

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
            text: await readText(file),
            labels: await readLabels(file),
            caption: '',
            level: 1,
            dhash: await lookHash(file));
        done++;
        if (done == 5 || done % 50 == 0) await onBatch?.call();
      } catch (e) {
        failure = e;
        debugPrint('Perception failed for item $id: $e');
      }
    }
    if (done > 0) await onBatch?.call();

    var captionsTooSlow = false;
    if (ai.canCaption) {
      final ids = await captionTargets?.call() ?? const <int>[];
      for (var i = 0; i < ids.length; i++) {
        await _waitForUser(shouldStop); // a question from the user goes first
        if (shouldStop()) break;
        onProgress('AI is describing one photo per event: ${i + 1} of ${ids.length}');
        onCount?.call(i, ids.length);
        final id = ids[i];
        try {
          final item = await db.evidenceById(id);
          if (item == null || item.caption.isNotEmpty) continue;
          final asset = await AssetEntity.fromId(item.sourceKey);
          final bytes = asset == null ? null : await smallJpeg(asset);
          // Never wait forever: if the model takes over 2 minutes, stop captioning for this run.
          final caption = bytes == null ? null : await ai.caption(bytes);
          if (ai.lastTimedOut && !ai.userWaiting) captionsTooSlow = true;
          if (captionsTooSlow) break;
          if (caption == null) continue; // try again next run
          await db.savePerception(id, text: item.text, labels: item.labels, caption: caption, level: 2);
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
      await _waitForUser(shouldStop);
      if (shouldStop()) return;
      onProgress('Building search memory: ${i + 1} of ${items.length}');
      final vector = await ai.embedDocument(textForEmbedding(items[i]));
      if (vector != null) await db.saveEmbedding(items[i].id, vector);
    }
  }

  /// Pause background AI work while the user is waiting for an answer.
  Future<void> _waitForUser(bool Function() shouldStop) async {
    while (ai.userWaiting && !shouldStop()) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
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
