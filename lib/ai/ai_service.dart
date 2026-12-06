import 'dart:typed_data';

import 'package:flutter_gemma/flutter_gemma.dart';

import '../data/database.dart';
import 'ai_models.dart';

/// Owns the on-device AI models: one language model (LLM) and one embedder.
/// Downloads happen once; after that everything runs offline on the phone.
class AiService {
  AiService(this.db);
  final AppDatabase db;

  LlmChoice? llmChoice; // which LLM the user installed (null = none)
  bool embedderInstalled = false;
  InferenceModel? _llm; // loaded lazily, kept in memory
  EmbeddingModel? _embedder;
  String? lastError;

  bool get hasLlm => llmChoice != null;
  bool get canCaption => llmChoice?.vision ?? false;

  /// Read which models were installed before. Must run before anything else.
  Future<void> init() async {
    await FlutterGemma.initialize(huggingFaceToken: huggingFaceToken.isEmpty ? null : huggingFaceToken);
    final id = await db.getSetting('llm_model');
    llmChoice = llmChoices.where((c) => c.id == id).firstOrNull;
    embedderInstalled = (await db.getSetting('embedder_installed')) == '1';
  }

  /// Download (or just activate, if already downloaded) the chosen LLM.
  Future<void> installLlm(LlmChoice choice, void Function(int percent) onProgress) async {
    await _closeLlm();
    await FlutterGemma.installModel(modelType: choice.modelType, fileType: choice.fileType)
        .fromNetwork(choice.url, token: huggingFaceToken.isEmpty ? null : huggingFaceToken)
        .withProgress(onProgress)
        .install();
    llmChoice = choice;
    await db.setSetting('llm_model', choice.id);
  }

  /// Download (or activate) the Gecko embedding model and its tokenizer.
  Future<void> installEmbedder(void Function(int percent) onProgress) async {
    await FlutterGemma.installEmbedder()
        .modelFromNetwork(geckoModelUrl)
        .tokenizerFromNetwork(geckoTokenizerUrl)
        .withModelProgress(onProgress)
        .install();
    embedderInstalled = true;
    await db.setSetting('embedder_installed', '1');
  }

  /// Load the LLM into memory. Tries the GPU first, then the CPU.
  Future<InferenceModel?> _loadLlm() async {
    if (_llm != null) return _llm;
    final choice = llmChoice;
    if (choice == null) return null;
    // install() is instant when the file is already there; it re-selects the model.
    await FlutterGemma.installModel(modelType: choice.modelType, fileType: choice.fileType)
        .fromNetwork(choice.url, token: huggingFaceToken.isEmpty ? null : huggingFaceToken)
        .install();
    // CPU first: on the Galaxy A55 the GPU (OpenCL) path loops on driver errors
    // ("SOCL: Valid mapped region entry not found") and never returns.
    for (final backend in [PreferredBackend.cpu, PreferredBackend.gpu]) {
      try {
        _llm = await FlutterGemma.getActiveModel(
          maxTokens: choice.maxTokens,
          preferredBackend: backend,
          supportImage: choice.vision,
          maxNumImages: choice.vision ? 1 : null,
        );
        lastError = null;
        return _llm;
      } catch (e) {
        lastError = 'Could not load ${choice.name} on $backend: $e';
      }
    }
    return null;
  }

  Future<EmbeddingModel?> _loadEmbedder() async {
    if (_embedder != null) return _embedder;
    if (!embedderInstalled) return null;
    try {
      await FlutterGemma.installEmbedder().modelFromNetwork(geckoModelUrl).tokenizerFromNetwork(geckoTokenizerUrl).install();
      _embedder = await FlutterGemma.getActiveEmbedder(preferredBackend: PreferredBackend.cpu);
    } catch (e) {
      lastError = 'Could not load embedding model: $e';
    }
    return _embedder;
  }

  /// One fresh conversation, asked once, answer returned as plain text.
  Future<String?> _ask(Message message, {double temperature = 0.2}) async {
    final model = await _loadLlm();
    if (model == null) return null;
    final chat = await model.createChat(
      temperature: temperature,
      topK: 1, // always pick the most likely word: steadier, less made-up text
      supportImage: message.hasImage,
      modelType: llmChoice!.modelType,
    );
    try {
      await chat.addQueryChunk(message);
      final response = await chat.generateChatResponse();
      return response is TextResponse ? response.token.trim() : null;
    } finally {
      await chat.close();
    }
  }

  /// One-line caption of a photo. Returns null if no vision model.
  Future<String?> caption(Uint8List jpegBytes) async {
    if (!canCaption) return null;
    final text = await _ask(Message.withImage(
      text: 'Describe this photo in one short factual sentence (max 15 words). '
          'Only say what is visible. Do not guess names or places.',
      imageBytes: jpegBytes,
      isUser: true,
    ));
    if (text == null) return null;
    // Keep only the first line, without quotes.
    return text.split('\n').first.replaceAll('"', '').trim();
  }

  /// Ask the LLM a text-only prompt.
  Future<String?> generate(String prompt) => _ask(Message.text(text: prompt, isUser: true));

  /// Meaning vector for a stored evidence item.
  Future<List<double>?> embedDocument(String text) async {
    final e = await _loadEmbedder();
    return e?.generateEmbedding(text, taskType: TaskType.retrievalDocument);
  }

  /// Meaning vector for a user question.
  Future<List<double>?> embedQuery(String text) async {
    final e = await _loadEmbedder();
    return e?.generateEmbedding(text, taskType: TaskType.retrievalQuery);
  }

  bool get hasEmbedder => embedderInstalled;

  Future<void> _closeLlm() async {
    await _llm?.close();
    _llm = null;
  }

  /// Free memory (e.g. before switching models).
  Future<void> unload() async {
    await _closeLlm();
    await _embedder?.close();
    _embedder = null;
  }
}
