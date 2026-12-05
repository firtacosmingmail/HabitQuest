/// Copy for Projects notifications, in a calm voice: plain words, no
/// pressure, no game talk. Picked deterministically by a seed so a
/// rescheduled notification keeps its text.
library;

/// Time block start. `{project}`, `{block}` and `{time}` are replaced;
/// `{block}` is the block label, or the project name when it has none.
const kWorkSplitTitles = <String>[
  '{block} starts now',
  'Time for {block}',
  '{block} is starting',
];
const kWorkSplitBodies = <String>[
  '{project}, {time}. Start when you are ready.',
  '{project} at {time}. One step at a time.',
  '{project}, {time}. A few focused minutes still count.',
];

/// 15 minutes before a time block starts. Same placeholders.
const kWorkSplitLeadTitles = <String>[
  '{block} in 15 minutes',
  'Coming up at {time}: {block}',
];
const kWorkSplitLeadBodies = <String>[
  '{project}. A good moment to wrap up what you are doing.',
  '{project}. Time to get ready, there is no rush.',
];

/// Deadline approaching, by days left (3, 1, 0). `{goal}`, `{project}`.
const kDeadlineTitles = <int, List<String>>{
  3: ['3 days until {goal}', '{goal} is due in 3 days'],
  1: ['{goal} is due tomorrow', 'One day until {goal}'],
  0: ['{goal} is due today', 'Today: {goal}'],
};
const kDeadlineBodies = <String>[
  '{project}. Do what you can today.',
  '{project}. Mark it done when it is finished.',
  '{project}. Small progress still counts.',
];

/// Plan task delivery tomorrow. `{task}`, `{goal}`, `{project}`.
const kTaskDeliveryTitles = <String>[
  'Due tomorrow: {task}',
  '{task} is due tomorrow',
];
const kTaskDeliveryBodies = <String>[
  '{goal}, {project}. Check it off when it is done.',
  'Part of {goal} ({project}).',
];

String pick(List<String> options, int seed) =>
    options[seed.abs() % options.length];

String fill(String template, Map<String, String> values) {
  var out = template;
  values.forEach((k, v) => out = out.replaceAll('{$k}', v));
  return out;
}
