import 'evidence.dart';

// A calendar entry is only a PLAN. A photo or screenshot counts as evidence for
// it only if what is IN the picture (text, labels, caption) shares a word with
// the plan's title. Being taken at the same time is not enough.

/// Words too general to link a photo to a plan.
const _ignored = {
  'the', 'and', 'for', 'with', 'from', 'about', 'your', 'our', 'this', 'that',
  'meeting', 'meet', 'call', 'event', 'plan', 'time', 'day', 'today', 'reminder',
  'session', 'new', 'get', 'com', 'www', 'http', 'https',
};

/// Lower-case words of 3+ letters, without general words; "slides" -> "slide".
Set<String> keyWords(String s) => {
      for (final m in RegExp(r'[a-z0-9]+').allMatches(s.toLowerCase()))
        if (m.group(0)!.length >= 3 && !_ignored.contains(m.group(0)))
          m.group(0)!.length > 3 && m.group(0)!.endsWith('s')
              ? m.group(0)!.substring(0, m.group(0)!.length - 1)
              : m.group(0)!,
    };

/// The title words found inside [item]. Empty = no content link.
Set<String> planWordsIn(EvidenceItem plan, EvidenceItem item) =>
    keyWords(plan.caption).intersection(keyWords(item.searchableText));
