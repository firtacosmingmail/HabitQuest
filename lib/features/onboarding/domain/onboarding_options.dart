/// The fixed choices of the onboarding wizard (docs/PROJECTS.md
/// "Onboarding"). Answers are stored as the option [id]s, never as the
/// label, so the wording can change freely. Never reuse an id for a
/// different meaning.
library;

import '../../projects/models/clock_time.dart';

/// One fixed answer.
class OnboardingOption {
  final String id;
  final String label;
  final String emoji;

  const OnboardingOption(this.id, this.label, this.emoji);
}

/// Step 1: the kind of goal. Picks the starter tasks of step 6.
const goalTypes = [
  OnboardingOption('creative', 'Make or write something', '✍️'),
  OnboardingOption('learning', 'Learn or pass an exam', '📚'),
  OnboardingOption('health', 'Health or fitness', '🏃'),
  OnboardingOption('business', 'Work or a side project', '💼'),
  OnboardingOption('home', 'Home or personal', '🏡'),
  OnboardingOption('other', 'Something else', '✨'),
];

/// Step 3: what usually gets in the way (any number, optional).
const obstacleOptions = [
  OnboardingOption('no_time', 'Not enough time', '⏳'),
  OnboardingOption('tired', 'Too tired after the day', '😴'),
  OnboardingOption('distractions', 'Phone and distractions', '📱'),
  OnboardingOption('unclear_next_step', 'Not sure what to do next', '🧭'),
  OnboardingOption('perfectionism', 'Waiting until it feels perfect', '🎯'),
  OnboardingOption('motivation', 'Motivation comes and goes', '🌊'),
  OnboardingOption('other_people', "Other people's plans", '👥'),
];

/// Step 4: what would help (any number, optional).
const helpOptions = [
  OnboardingOption('shorter_blocks', 'Shorter sessions', '⏱️'),
  OnboardingOption('small_steps', 'Small, clear next steps', '🪜'),
  OnboardingOption('fixed_time', 'The same time every week', '📅'),
  OnboardingOption('reminders', 'A nudge before I start', '🔔'),
  OnboardingOption('focus_timer', 'A timer while I work', '🍅'),
  OnboardingOption('see_progress', 'Seeing my progress', '📈'),
];

/// The help that makes sessions shorter by default (step 5).
const shorterBlocksHelp = 'shorter_blocks';

/// Session lengths offered in step 5, in minutes.
const sessionLengths = [25, 45, 60, 90];

/// The default length: [shorterBlocksHelp] picks the shortest.
int defaultSessionMinutes(Iterable<String> helps) =>
    helps.contains(shorterBlocksHelp) ? 25 : 45;

/// Step 5: the part of the day. [preferred] is where a session starts if
/// the time is free; the session must fit in `[from, to)`.
enum PartOfDay {
  morning('Morning', '🌅', ClockTime(8, 0), ClockTime(6, 0), ClockTime(12, 0)),
  afternoon(
    'Afternoon',
    '☀️',
    ClockTime(14, 0),
    ClockTime(12, 0),
    ClockTime(18, 0),
  ),
  evening('Evening', '🌙', ClockTime(19, 0), ClockTime(17, 0), ClockTime(23, 0));

  const PartOfDay(this.label, this.emoji, this.preferred, this.from, this.to);

  final String label;
  final String emoji;
  final ClockTime preferred;
  final ClockTime from;
  final ClockTime to;

  static PartOfDay? fromName(String? name) {
    for (final p in values) {
      if (p.name == name) return p;
    }
    return null;
  }
}

/// Step 6 (no AI): three editable starter tasks per goal type. Phase 6
/// will offer an AI breakdown and keep these as the offline fallback.
const starterTaskTemplates = <String, List<String>>{
  'creative': [
    'Write the idea down in one paragraph',
    'Make a rough first draft',
    'Show the draft to one person',
  ],
  'learning': [
    'List the topics to cover',
    'Gather the material for the first topic',
    'Study the first topic for one session',
  ],
  'health': [
    'Pick the routine you will follow',
    'Get what you need ready',
    'Do the first session and note how it went',
  ],
  'business': [
    'Write down what "done" looks like',
    'List the first three things to build or send',
    'Finish the first of them',
  ],
  'home': [
    'Write down everything it involves',
    'Pick the first part to tackle',
    'Finish that first part',
  ],
  'other': [
    'Write down what "done" looks like',
    'Split it into three parts',
    'Finish the first part',
  ],
};

/// The starter tasks for [goalType] (the generic set when unknown).
List<String> starterTasksFor(String? goalType) =>
    List.of(starterTaskTemplates[goalType] ?? starterTaskTemplates['other']!);

String? optionLabel(List<OnboardingOption> options, String id) {
  for (final o in options) {
    if (o.id == id) return o.label;
  }
  return null;
}
