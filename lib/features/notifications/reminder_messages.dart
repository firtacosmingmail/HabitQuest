/// Rotating habit reminder texts, in the same calm voice as the Projects
/// notifications: plain words, no pressure, no game talk.
library;

import '../../data/models/habit.dart';

/// Templates; `{emoji}` and `{name}` are replaced with the habit's.
const kReminderTemplates = <String>[
  'Time for {emoji} {name}',
  '{emoji} {name}, when you are ready',
  'A moment for {emoji} {name}',
  '{emoji} {name} is on today\'s plan',
  'Ready for {emoji} {name}?',
  'Next up: {emoji} {name}',
];

/// Body lines shown under the title, rotated with the same seed.
const kReminderBodies = <String>[
  'Check in when it is done.',
  'A few minutes still count.',
  'One step at a time.',
  'Start when you are ready.',
];

/// The reminder title for [habit], picked deterministically by [seed]
/// (e.g. a day number or slot index).
String reminderTitle(Habit habit, int seed) => kReminderTemplates[
        seed.abs() % kReminderTemplates.length]
    .replaceAll('{emoji}', habit.emoji)
    .replaceAll('{name}', habit.name);

/// The reminder body for [seed].
String reminderBody(int seed) =>
    kReminderBodies[seed.abs() % kReminderBodies.length];
