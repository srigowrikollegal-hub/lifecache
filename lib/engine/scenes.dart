// Scene reader: names an event from what ML Kit saw and read, instantly, with
// fixed keyword rules (no AI, so it is fast, explainable and unit tested).
// Example: labels "Food, Tableware" at 13:10 -> scene "meal" -> title "Lunch".

import 'evidence.dart';

/// One kind of scene, with the words that point to it.
class Scene {
  final String id; // 'meal', 'work', ...
  final String name; // shown when no better name exists
  final Set<String> labels; // ML Kit image labels (lowercase)
  final Set<String> words; // words in screenshot / photo text
  final Set<String> planWords; // words in a calendar title that mean this scene
  const Scene(this.id, this.name, {this.labels = const {}, this.words = const {}, this.planWords = const {}});
}

/// All scenes, in priority order (earlier wins a tie).
const scenes = [
  Scene('meal', 'Meal',
      labels: {'food', 'dish', 'cuisine', 'tableware', 'cup', 'coffee', 'drink', 'fast food', 'dessert', 'cake',
        'bread', 'pizza', 'fruit', 'vegetable', 'plate', 'meal', 'juice', 'ice cream', 'cookie', 'bowl'},
      words: {'menu', 'restaurant', 'cafe', 'swiggy', 'zomato', 'zepto', 'blinkit', 'delivered', 'biryani', 'pizza',
        'coffee'},
      planWords: {'lunch', 'dinner', 'breakfast', 'brunch', 'coffee', 'meal', 'food', 'cafe', 'restaurant',
        'snack', 'tea', 'treat'}),
  Scene('work', 'Work session',
      labels: {'computer', 'laptop', 'monitor', 'keyboard', 'desk', 'whiteboard', 'presentation', 'office',
        'conference', 'classroom', 'book', 'stationery'},
      words: {'slide', 'agenda', 'meeting', 'project', 'assignment', 'lecture', 'class', 'exam', 'deadline',
        'demo', 'presentation', 'hackathon', 'code', 'github', 'flutter', 'submission', 'notes'},
      planWords: {'meeting', 'class', 'lecture', 'presentation', 'demo', 'project', 'work', 'study', 'exam',
        'interview', 'hackathon', 'standup', 'review', 'lab', 'seminar', 'workshop'}),
  Scene('exercise', 'Workout',
      labels: {'gym', 'sports', 'exercise', 'dumbbell', 'running', 'bicycle', 'yoga', 'swimming', 'ball',
        'stadium', 'sneakers'},
      words: {'workout', 'steps', 'calories', 'gym', 'run', 'pace'},
      planWords: {'gym', 'workout', 'run', 'running', 'yoga', 'zumba', 'swim', 'swimming', 'football',
        'cricket', 'walk', 'badminton', 'dance', 'sport', 'training'}),
  Scene('travel', 'Travel',
      labels: {'car', 'vehicle', 'airplane', 'aircraft', 'airport', 'train', 'bus', 'road', 'highway',
        'motorcycle', 'luggage'},
      words: {'boarding', 'pnr', 'flight', 'gate', 'departure', 'arrival', 'uber', 'ola', 'rapido', 'ticket',
        'platform', 'metro', 'maps', 'irctc', 'makemytrip', 'indigo'},
      planWords: {'flight', 'travel', 'trip', 'airport', 'train', 'bus', 'drive', 'cab', 'journey', 'commute'}),
  Scene('payment', 'Payment',
      words: {'paid', 'upi', 'payment', 'transaction', 'invoice', 'receipt', 'total', 'gpay', 'phonepe', 'paytm',
        'bhim'},
      planWords: {'pay', 'bill', 'rent', 'shopping'}),
  Scene('people', 'Time with people',
      labels: {'crowd', 'smile', 'team', 'selfie', 'party', 'wedding', 'fun'},
      words: {'birthday', 'party', 'wedding', 'congratulations'},
      planWords: {'party', 'birthday', 'wedding', 'meetup', 'hangout', 'celebration', 'reunion', 'visit'}),
  Scene('outdoors', 'Outdoors',
      labels: {'sky', 'tree', 'plant', 'flower', 'beach', 'mountain', 'park', 'lake', 'sunset', 'cloud',
        'garden', 'river', 'grass'},
      planWords: {'park', 'picnic', 'hike', 'beach', 'trek'}),
];

/// The scene a calendar title means, or null ("Team lunch" -> meal).
/// Work words ("class", "review") are the most general, so they are checked
/// last: "Zumba class" is a workout, not a lecture.
Scene? sceneOfPlan(String title) {
  final words = _words(title);
  final order = [...scenes.where((s) => s.id != 'work'), ...scenes.where((s) => s.id == 'work')];
  for (final s in order) {
    if (s.planWords.any(words.contains)) return s;
  }
  return null;
}

/// The best scene for some photos/screenshots, with the reasons, or null.
/// A matching object label adds 2 points, a matching text word 1 point.
/// A scene needs at least 2 points, so one stray word in a long screenshot
/// is not enough. The most points wins.
({Scene scene, List<String> reasons})? sceneOf(List<EvidenceItem> items) {
  Scene? best;
  var bestScore = 0;
  var bestReasons = <String>[];
  for (final s in scenes) {
    var score = 0;
    final reasons = <String>{};
    for (final e in items) {
      for (final l in e.labels) {
        if (s.labels.contains(l.toLowerCase())) {
          score += 2;
          reasons.add(l.toLowerCase());
        }
      }
      for (final w in _words('${e.text} ${e.app}').where(s.words.contains)) {
        score++;
        reasons.add('"$w"');
      }
    }
    if (score >= 2 && score > bestScore) {
      best = s;
      bestScore = score;
      bestReasons = reasons.toList();
    }
  }
  return best == null ? null : (scene: best, reasons: bestReasons);
}

/// A friendly title for a scene at a time of day ("meal" at 13:00 -> "Lunch").
String sceneTitle(Scene s, DateTime t) {
  final h = t.hour;
  String part() => h < 12 ? 'Morning' : (h < 17 ? 'Afternoon' : (h < 21 ? 'Evening' : 'Night'));
  switch (s.id) {
    case 'meal':
      return h >= 5 && h < 11 ? 'Breakfast' : (h < 16 ? 'Lunch' : (h < 19 ? 'Snack break' : 'Dinner'));
    case 'work':
      return '${part()} work session';
    case 'exercise':
      return '${part()} workout';
    case 'outdoors':
      return h >= 17 && h < 20 ? 'Evening outdoors' : 'Outdoors';
    default:
      return s.name;
  }
}

/// Is this a screenshot of LifeCache itself? It shows the app, not your day,
/// so it must never count as evidence (it would "prove" whatever it displays).
bool isSelfScreenshot(EvidenceItem e) {
  if (e.source != EvidenceSource.screenshot) return false;
  final t = e.text.toLowerCase();
  const ownPhrases = ['lifecache', 'never by the ai', 'maths checks', 'plausibility'];
  return ownPhrases.any(t.contains) || (t.contains('proven') && t.contains('guessed'));
}

Set<String> _words(String s) => RegExp('[a-z]+').allMatches(s.toLowerCase()).map((m) => m.group(0)!).toSet();
