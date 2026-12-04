import 'dart:io';

import 'package:flutter_gemma/flutter_gemma.dart';

/// One on-device language model the user can download.
class LlmChoice {
  final String id;
  final String name;
  final String url;
  final String sizeLabel;
  final ModelType modelType;
  final ModelFileType fileType;
  final bool vision; // can it look at photos (captions)?
  final bool needsToken; // gated on HuggingFace (needs a token)
  final int maxTokens; // context window (prompt + answer)
  final int minRamGb; // our rule of thumb for this phone class

  const LlmChoice({
    required this.id,
    required this.name,
    required this.url,
    required this.sizeLabel,
    required this.modelType,
    required this.fileType,
    required this.vision,
    required this.needsToken,
    required this.maxTokens,
    required this.minRamGb,
  });
}

/// Main model: Gemma 4 E2B. Multimodal (reads photos), 2.4 GB, public download.
/// Fits an 8 GB phone like the Galaxy A55.
const gemma4E2b = LlmChoice(
  id: 'gemma4_e2b',
  name: 'Gemma 4 E2B',
  url: 'https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/resolve/main/gemma-4-E2B-it.litertlm',
  sizeLabel: '2.4 GB',
  modelType: ModelType.gemma4,
  fileType: ModelFileType.litertlm,
  vision: true,
  needsToken: false,
  maxTokens: 4096,
  minRamGb: 6,
);

/// Smaller fallback: Gemma 3 1B. Text only (no photo captions), 0.5 GB.
/// Gated on HuggingFace, so it needs a token at build time.
const gemma3_1b = LlmChoice(
  id: 'gemma3_1b',
  name: 'Gemma 3 1B',
  url: 'https://huggingface.co/litert-community/Gemma3-1B-IT/resolve/main/gemma3-1b-it-int4.task',
  sizeLabel: '0.5 GB',
  modelType: ModelType.gemmaIt,
  fileType: ModelFileType.task,
  vision: false,
  needsToken: true,
  maxTokens: 1024,
  minRamGb: 3,
);

const llmChoices = [gemma4E2b, gemma3_1b];

/// Embedding model: Gecko 110M (256-token input), 768-dim vectors, public.
const geckoModelUrl = 'https://huggingface.co/litert-community/Gecko-110m-en/resolve/main/Gecko_256_quant.tflite';
const geckoTokenizerUrl = 'https://huggingface.co/litert-community/Gecko-110m-en/resolve/main/sentencepiece.model';
const geckoSizeLabel = '114 MB';

/// HuggingFace token, passed at build time: --dart-define=HUGGINGFACE_TOKEN=hf_...
/// Never stored in the code or in git.
const huggingFaceToken = String.fromEnvironment('HUGGINGFACE_TOKEN');

/// Total phone RAM in GB, read from Android's /proc/meminfo. Null if unknown.
Future<double?> deviceRamGb() async {
  try {
    final lines = await File('/proc/meminfo').readAsLines();
    final total = lines.firstWhere((l) => l.startsWith('MemTotal:'));
    final kb = int.parse(RegExp(r'(\d+)').firstMatch(total)!.group(1)!);
    return kb / 1024 / 1024;
  } catch (_) {
    return null;
  }
}

/// Pick the biggest model that fits the phone's RAM (and has a token if needed).
LlmChoice recommendedLlm(double? ramGb) {
  // Android reports a bit less than the label (an "8 GB" phone shows ~7.3).
  if (ramGb == null || ramGb + 1 >= gemma4E2b.minRamGb) return gemma4E2b;
  return gemma3_1b;
}
