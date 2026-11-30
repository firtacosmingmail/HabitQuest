/// Route paths. Prefer these helpers over string literals.
abstract final class AppRoutes {
  /// Today tab (the app's home): the next block with "Start focus",
  /// today's tasks due and today's habits.
  static const today = '/today';

  /// Week tab: the Work split week, with the month grid behind a toggle.
  static const week = '/week';

  /// Goals tab: the list of projects (active + archived) and their goals.
  static const projects = '/projects';

  /// Every habit (today's, the others and the archived ones), stacked on
  /// the Today tab ("All habits").
  static const habits = '/habits';
  static const newHabit = '/habits/new';
  static const login = '/login';
  static const profile = '/profile';

  /// Settings (notification toggles), reached from Profile.
  static const settings = '/profile/settings';
  static const splash = '/splash';

  /// Today's quote and the past days' quotes (reached from Saved quotes).
  static const quotes = '/quotes';

  /// The user's loved quotes (Profile).
  static const savedQuotes = '/quotes/saved';

  /// Email confirmation deep link (`perseveo://auth-callback?...`).
  static const authCallback = '/auth-callback';

  /// Old tab locations, kept as redirects for links saved before the
  /// Today / Week / Goals bar: `/calendar` → [week] (query kept), `/quest`
  /// → [today], `/quote` (the retired signed-out quote screen) → [today].
  static const legacyCalendar = '/calendar';
  static const legacyQuest = '/quest';
  static const legacyPublicQuote = '/quote';

  /// Query parameter of [week]: `month` opens the month grid (default: the
  /// Work split week). `workSplit` is accepted too (old links).
  static const weekViewParam = 'view';
  static const weekViewMonth = 'month';
  static const weekViewWorkSplit = 'workSplit';

  /// Query parameter of [week]: the day (`yyyy-MM-dd`) to open on.
  static const weekDateParam = 'date';

  /// The Week tab on the week of [date] (`yyyy-MM-dd`; today when `null`).
  static String weekOf([String? date]) =>
      date == null ? week : '$week?$weekDateParam=$date';

  /// The onboarding wizard (docs/PROJECTS.md "Onboarding"). Opened on
  /// its own after sign-in for an account without projects, and from
  /// "New project" ([welcomeFromNewProject]).
  static const welcome = '/welcome';

  /// [welcome] opened from "New project" (closing returns there).
  static const welcomeFromNewProject = '/welcome?from=new';

  /// The focus timer (docs/FOCUS.md): the running or paused session.
  static const focus = '/focus';

  /// Starts a focus session on a block session, then shows [focus].
  static const focusStartPath = '/focus/start';

  /// Query parameters of [focusStartPath]: the time block id and the day
  /// (`yyyy-MM-dd`, today when missing).
  static const focusBlockParam = 'block';
  static const focusDateParam = 'date';

  /// `/focus/start?block=<timeBlockId>&date=<yyyy-MM-dd>`.
  static String focusStart(String timeBlockId, [String? date]) =>
      Uri(path: focusStartPath, queryParameters: {
        focusBlockParam: timeBlockId,
        focusDateParam: ?date,
      }).toString();

  static String habitDetails(String id) => '/habits/$id';
  static String editHabit(String id) => '/habits/$id/edit';

  /// New habit with [goalId] pre-filled (Phase 4, "habits for this goal").
  static String newHabitForGoal(String goalId) =>
      '$newHabit?goal=${Uri.encodeQueryComponent(goalId)}';

  /// Project details: goals, time blocks, work split, sessions.
  static String projectDetails(String id) => '/projects/$id';

  /// New-goal wizard in project [projectId] (goal, deadline, plan, actions).
  static String newGoal(String projectId) => '/projects/$projectId/goals/new';

  /// Goal editor: title, deadline, status, plan and consistent actions.
  static String goalEditor(String projectId, String goalId) =>
      '/projects/$projectId/goals/$goalId';
}
