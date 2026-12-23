import '../../models/health.dart';
import '../../services/health/learning.dart';

/// Keeps "35 °C" in one piece inside Urdu text.
String ltr(String text) => '\u2066$text\u2069';

/// What one family's part of the ring and its panel show. It says how far
/// learning has come, never whether the car is healthy.
FamilyHealth familyView(CarLearning? car, FaultFamily family) {
  final main = car?.main(family);
  final coverage = car?.coverage[family] ?? Coverage();
  final learnt = main?.learnt ?? false;
  if (learnt) {
    final n = main!.baseline!.drives;
    return FamilyHealth(
      family: family,
      state: HealthState.learnt,
      summary: Bi('Learnt from $n drives', '${ltr('$n')} سفر سے سیکھا'),
      short: const Bi('Learnt', 'سیکھ لیا'),
    );
  }
  // Enough driving but still nothing learnt has a reason of its own, and one
  // hundred percent would be a lie.
  final percent = (coverage.fraction * 100).floor().clamp(0, 99);
  return FamilyHealth(
    family: family,
    state: HealthState.learning,
    summary: percent == 0
        ? const Bi('Not started yet', 'ابھی شروع نہیں ہوا')
        : const Bi('Still learning', 'ابھی سیکھ رہا ہے'),
    short: percent == 0
        ? const Bi('Not started', 'شروع نہیں ہوا')
        : const Bi('Learning', 'سیکھ رہا ہے'),
    learning: LearningProgress(
      days: coverage.days.length,
      minutes: coverage.minutes.floor(),
      fraction: percent / 100,
      next: nextStep(coverage, main),
    ),
  );
}

/// What to drive next, or what stands in the way.
Bi nextStep(Coverage coverage, CheckLearning? main) {
  if (coverage.days.isNotEmpty && main != null) {
    if (main.noReadings && main.noAmbient) {
      return const Bi(
        'Waiting for the outside temperature of your drives',
        'آپ کے سفر کے باہر کے درجہ حرارت کا انتظار ہے',
      );
    }
    if (main.noReadings && coverage.ready) {
      return Bi(
        'This car does not report what is needed: '
            '${main.check.label.en.toLowerCase()}',
        'یہ گاڑی ضروری ریڈنگ نہیں دیتی: ${main.check.label.ur}',
      );
    }
  }
  final days = Coverage.minDays - coverage.days.length;
  final minutes = (Coverage.minMinutes - coverage.minutes).ceil();
  final en = <String>[], ur = <String>[];
  if (days > 0) {
    en.add('drive on $days more ${days == 1 ? 'day' : 'days'}');
    ur.add('مزید ${ltr('$days')} دن گاڑی چلائیں');
  } else if (minutes > 0) {
    en.add('drive $minutes more minutes');
    ur.add('مزید ${ltr('$minutes')} منٹ گاڑی چلائیں');
  }
  if (!coverage.enoughHighway) {
    en.add('include a highway');
    ur.add('ہائی وے پر بھی جائیں');
  }
  if (!coverage.enoughCity) {
    en.add('include town driving');
    ur.add('شہر میں بھی چلائیں');
  }
  if (!coverage.enoughIdle) {
    en.add('let it idle for a few minutes');
    ur.add('چند منٹ کھڑی گاڑی کا انجن چلنے دیں');
  }
  if (en.isEmpty) {
    return const Bi(
      'Next: longer drives, so the engine is fully warm',
      'اگلا قدم: لمبے سفر، تاکہ انجن پوری طرح گرم ہو',
    );
  }
  return Bi('Next: ${en.join(', ')}', 'اگلا قدم: ${ur.join('، ')}');
}

/// The families learn from the same drives, so most need the same thing. That is
/// said once, and only a family with a need of its own says it itself.
LearningProgress? sharedProgress(List<FamilyHealth> all) {
  final learning = [for (final h in all) ?h.learning];
  for (final one in learning) {
    if (learning.where((l) => l.next.en == one.next.en).length > 1) return one;
  }
  return null;
}
