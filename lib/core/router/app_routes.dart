/// Route paths. Prefer these helpers over string literals.
abstract final class AppRoutes {
  static const habits = '/habits';
  static const calendar = '/calendar';
  static const quest = '/quest';

  /// Projects tab: the list of projects (active + archived).
  static const projects = '/projects';
  static const newHabit = '/habits/new';
  static const login = '/login';
  static const profile = '/profile';

  /// Settings (notification toggles), reached from Profile.
  static const settings = '/profile/settings';
  static const splash = '/splash';

  /// Today's quote and the past days' quotes.
  static const quotes = '/quotes';

  /// Today's quote for signed-out users (the Daily quote widget's link
  /// while signed out). The only route the auth gate allows signed out;
  /// signed in it redirects to [habitsQuotes].
  static const publicQuote = '/quote';

  /// The user's loved quotes.
  static const savedQuotes = '/quotes/saved';

  /// The Quotes screen stacked on the Habits tab: where a widget's quote link
  /// lands, so that Back returns to Habits. (`/quotes` alone would replace
  /// the whole stack: Back would then send the app to the background while it
  /// still shows Quotes, and the next launcher start would show it again.)
  static const habitsQuotes = '/habits/quotes';

  /// [savedQuotes] stacked on [habitsQuotes] (widget link).
  static const habitsSavedQuotes = '/habits/quotes/saved';

  /// Email confirmation deep link (`perseveo://auth-callback?...`).
  static const authCallback = '/auth-callback';

  /// Query parameter of [calendar]: `workSplit` opens the Work split view.
  static const calendarViewParam = 'view';
  static const calendarViewWorkSplit = 'workSplit';

  /// Query parameter of [calendar]: the day (`yyyy-MM-dd`) to open on.
  static const calendarDateParam = 'date';

  /// The Calendar tab on the Work split view, on the week of [date]
  /// (`yyyy-MM-dd`; today when `null`).
  static String calendarWorkSplit([String? date]) =>
      '$calendar?$calendarViewParam=$calendarViewWorkSplit'
      '${date == null ? '' : '&$calendarDateParam=$date'}';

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
