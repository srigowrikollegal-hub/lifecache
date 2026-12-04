import 'claim_verifier.dart';

// Answers are generated and verified in English (the verifier and the Gecko
// embedder are English-only). The kept sentences are then translated for
// display. This file checks, without AI, that a translation did not lose or
// change any evidence ID or number (times, dates, counts).

/// Languages the answer can be shown in.
enum AnswerLanguage { english, hindi, kannada }

String languageName(AnswerLanguage l) => switch (l) {
      AnswerLanguage.english => 'English',
      AnswerLanguage.hindi => 'हिंदी',
      AnswerLanguage.kannada => 'ಕನ್ನಡ',
    };

/// Name used in the prompt to the model.
String languagePromptName(AnswerLanguage l) => switch (l) {
      AnswerLanguage.english => 'English',
      AnswerLanguage.hindi => 'Hindi',
      AnswerLanguage.kannada => 'Kannada',
    };

/// Turn Devanagari (०-९) and Kannada (೦-೯) digits into 0-9.
String normaliseDigits(String s) {
  final out = StringBuffer();
  for (final r in s.runes) {
    if (r >= 0x0966 && r <= 0x096F) {
      out.writeCharCode(0x30 + r - 0x0966); // Devanagari
    } else if (r >= 0x0CE6 && r <= 0x0CEF) {
      out.writeCharCode(0x30 + r - 0x0CE6); // Kannada
    } else {
      out.writeCharCode(r);
    }
  }
  return out.toString();
}

/// Numbers in a sentence, ignoring the ones inside [E12] citations.
List<String> _numbers(String s) {
  final noCites = normaliseDigits(s).replaceAll(RegExp(r'\[[^\]]*\]'), ' ');
  final list = [for (final m in RegExp(r'\d+').allMatches(noCites)) int.parse(m.group(0)!).toString()];
  return list..sort();
}

/// Null if the translation kept every citation and number, else the reason.
String? translationProblem(String english, String translated) {
  final a = extractCitations(english).toSet();
  final b = extractCitations(normaliseDigits(translated)).toSet();
  if (a.length != b.length || !a.containsAll(b)) {
    return 'Translation changed the evidence IDs (${a.join(', ')} → ${b.isEmpty ? 'none' : b.join(', ')})';
  }
  final na = _numbers(english), nb = _numbers(translated);
  if (na.join(',') != nb.join(',')) {
    return 'Translation changed a number or time (${na.join(', ')} → ${nb.join(', ')})';
  }
  return null;
}

/// Prompt asking the on-device model to translate one verified sentence.
String translatePrompt(String sentence, AnswerLanguage to) => '''
Translate this sentence into ${languagePromptName(to)}.
Keep every ID in square brackets like [E12] exactly as it is.
Keep every number and time exactly as it is, written with 0-9 digits.
Do not add or remove any information. Output only the translation.

Sentence: $sentence
Translation:''';

/// Prompt to turn a question asked in Hindi or Kannada into English.
String questionToEnglishPrompt(String question) => '''
Translate this question into English. Keep names, dates and numbers exactly. Output only the English question.

Question: $question
English:''';
