# Perseveo — Architecture

Flutter (iOS, Android, web), all data on the device. State: **Riverpod 3**
(plain providers, no codegen). Navigation: **go_router**. Storage: **hive_ce**
(JSON strings in boxes, no adapters/codegen). Fonts: **google_fonts**
(Fredoka headings, Nunito body).

## Folders

```
lib/
  main.dart                  Hive.initFlutter → HiveHabitRepository.open → ProviderScope(overrides)
  app.dart                   HabitQuestApp (MaterialApp.router, light/dark themes)
  core/
    constants/habit_defaults.dart  HabitDefaults: emoji choices, weekday labels
    config/env.dart          per-environment backend, AdMob and OAuth settings
    config/feature_flags.dart  FeatureFlags + featureFlagsProvider (FF_* dart-defines; Release A
                             flags on by default, paywall/ai off)
    router/app_routes.dart   AppRoutes: path constants + helpers (legacy /calendar, /quest, /quote)
    router/app_router.dart   createRouter(), routerProvider
    router/app_shell.dart    AppShell: Today / Week / Goals NavigationBar; opens /welcome when
                             onboarding is needed and offers the missed-block sheet on open/resume
    theme/app_colors.dart    AppColors (brand), HabitPalette (habit colour choices)
    theme/app_theme.dart     AppTheme.light / .dark, radii, useGoogleFonts flag
    utils/dates.dart         date-only helpers (dateOnly, addDays, daysBetween, ISO weeks, dateKey)
    widgets/message_view.dart  MessageView: shared emoji + title + message empty/error/not-found state
  data/
    models/habit.dart            Habit, ReminderTime
    models/habit_schedule.dart   sealed HabitSchedule + 4 subclasses
    models/completion_log.dart   CompletionLog (immutable snapshot of all check-ins)
    models/quote.dart            Quote, DailyQuote, QuoteHistory (quotes contract)
    remote/quotes_api.dart       abstract QuotesApi (quotes + quote-loves functions)
    remote/http_quotes_api.dart  HttpQuotesApi (over AuthenticatedTransport)
    remote/fake_quotes_api.dart  FakeQuotesApi (tests)
    repositories/habit_repository.dart          abstract HabitRepository
    repositories/hive_habit_repository.dart     HiveHabitRepository (app)
    repositories/in_memory_habit_repository.dart InMemoryHabitRepository (tests)
  domain/                    pure Dart (no Flutter imports, except providers.dart)
    recurrence.dart          isScheduledOn, isDue, dueHabitsOn, isPerfectDay, dayProgress
    streaks.dart             currentStreak, bestStreak, streakInfo, StreakInfo, StreakUnit
    habit_events.dart        CompletionEvent, HabitChangeEvent, HabitChangeType
    habit_service.dart       HabitService (all mutations + event streams)
    providers.dart           all data/domain Riverpod providers
  features/
    today/           TodayScreen (/today, the home tab), today.dart (nextBlockSession,
                     tasksDueToday, todayHabits; shared with the Today's habits widget)
    habits/          HabitsScreen (/habits, "All habits"), HabitFormScreen (/habits/new,
                     /habits/new?goal=, /habits/:id/edit)
    habit_details/   HabitDetailsScreen (/habits/:id)
    calendar/        CalendarScreen (/week: Week = work split by default, Month grid)
    projects/        Goals tab (/projects), project details, goal editor, new-goal wizard,
                     time blocks, sessions, SessionOverride + missed-block sheet, overlap
                     rules, ProjectService, Hive storage — see docs/PROJECTS.md
    focus/           FocusSession, FocusService, FocusScreen (/focus, /focus/start) — docs/FOCUS.md
    onboarding/      WelcomeScreen (/welcome, 7 steps), OnboardingDraft (hive box onboarding),
                     GoalProfile, block proposal, starter task templates
    goal_habits/     habits linked to goals: grouping, GoalHabitsArchiver, local migration
    export/          Export my plan (PlanExport JSON v1, Markdown, share/download) — docs/EXPORT.md
    quotes/          QuotesScreen (/quotes, no longer linked), SavedQuotesScreen (/quotes/saved),
                     quotes_providers.dart, quotes_cache.dart (hive box quotes_cache)
    game/            game engine (logic, still running and synced); UI hidden — see README there
    notifications/   reminder scheduling, notification_taps.dart (payload → route, Start focus)
                     — see README there
    ads/             AdMob banners, consent (UMP + ATT), AdSlot; see README "Advertising"
    entitlements/    Entitlements (plan, maxActiveProjects, aiBreakdown, aiReview, showAds)
                     + entitlementsProvider (always the free plan for now: ads on, AI off)
    profile/         ProfileScreen (/profile, from the Today header)
    settings/        SettingsScreen (/profile/settings): notification toggles, exact-alarm row,
                     Your data (export), ad privacy options
    widgets_bridge/  home-screen widget snapshots and links — docs/WIDGETS.md
    sync/            SyncEngine, SyncController, sync indicator
test/
  flutter_test_config.dart   disables Google Fonts fetching for all tests
  helpers/test_app.dart      pumpHabitQuestApp(tester, …), wrapForTest(widget, …)
  helpers/fixtures.dart      d(y,m,d), habit(…), log(…), range(…)
  flows/                     end-to-end check-in flows across screens + game engine
```

Each feature owns its folder. The router depends on the screen constructors
(`HabitFormScreen({String? habitId})`,
`HabitDetailsScreen({required String habitId})`). Unknown routes show a
friendly "lost" page (`errorBuilder`) that links back to `/today`.

## Dates

Everything is a **local calendar day**: `dateOnly(dt)` → `DateTime(y, m, d)`.
Never add `Duration(days: n)`; use `addDays(d, n)` and `daysBetween(a, b)`
(DST-safe). Weeks are ISO (Monday–Sunday): `startOfIsoWeek`, `endOfIsoWeek`.
Storage key: `dateKey(d)` = `yyyy-MM-dd`. All domain APIs normalise inputs, so
passing a `DateTime` with a time (or a UTC date from `table_calendar`) is fine.

## Models

```dart
class Habit { String id, name, emoji; int colorValue; HabitSchedule schedule;
  ReminderTime? reminderTime; DateTime createdAt; DateTime startDate /*date-only*/;
  bool archived; copyWith(..., clearReminderTime), toJson(), Habit.fromJson() }
class ReminderTime { int hour, minute; }

sealed class HabitSchedule
  DailySchedule()                 // every day
  WeekdaysSchedule(Set<int> days) // ISO 1=Mon … 7=Sun
  EveryNDaysSchedule(int n)       // startDate, startDate+n, …
  TimesPerWeekSchedule(int times) // 1..7 check-ins per ISO week

class CompletionLog { isCompleted(id, date), datesFor(id), keysFor(id),
  countInRange(id, from, to), totalFor(id), habitIds, withCompletion(...) }
```

Colours: `Habit.colorValue` = `Color.toARGB32()`; use `HabitPalette.colors`,
`HabitPalette.fromValue(v)`, `HabitPalette.onColor(bg)`.

## Recurrence rules (`lib/domain/recurrence.dart`)

* Nothing is due before `startDate`.
* `isScheduledOn(habit, date)` — schedule only (times-per-week: every day).
* `isDue(habit, date, [log])` — for times-per-week: due while check-ins on
  *earlier* days of that ISO week are `< times` (the day that reaches the
  target stays due). Does not look at `archived`.
* `dueHabitsOn(habits, date, log)` — non-archived habits due that day.
* `isPerfectDay(date, habits, log)` — ≥ 1 due habit and all due habits done.
* `dayProgress(date, habits, log)` → `(done:, due:)`.

## Streak rules (`lib/domain/streaks.dart`)

Counted in scheduled periods. Day schedules: consecutive *scheduled* days done;
non-scheduled days never break it and check-ins on them do not extend it.
Times-per-week: consecutive successful ISO weeks (first, partial week only needs
`min(times, days left)`). Today / the current week extends the current streak
once done but never breaks it. `streakUnitOf(habit)` → `days` / `weeks`.

```dart
int currentStreak(Habit, CompletionLog, DateTime today)
int bestStreak(Habit, CompletionLog, DateTime today)
StreakInfo streakInfo(Habit, CompletionLog, DateTime today) // {current, best, unit}
```

## HabitService (`lib/domain/habit_service.dart`)

Use it for **every** mutation so events stay consistent.

```dart
Future<Habit> createHabit({name, emoji, colorValue, schedule = Daily, reminderTime, startDate /*default today*/})
Future<Habit> updateHabit(Habit)                 // emits updated / archived / unarchived
Future<Habit> archiveHabit(String id, {bool archived = true})
Future<void>  deleteHabit(String id)             // also deletes its check-ins
Future<bool>  toggleCompletion(String id, DateTime date) // → new state
Future<void>  setCompletion(String id, DateTime date, bool completed) // idempotent
bool          isCompleted(String id, DateTime date)
DateTime      today
Stream<CompletionEvent>  completionEvents  // broadcast {habitId, date, completed}
Stream<HabitChangeEvent> habitChanges      // broadcast {type, habit, previous?, removedCompletions}
```

* Future dates throw `ArgumentError`; unknown ids throw `StateError`.
* Events fire **after** the repository write; no event if nothing changed.
* Deleting a habit emits only `HabitChangeEvent(deleted, removedCompletions: [...])`
  — no `CompletionEvent`s for the removed check-ins (game: reverse XP there if needed).

## Providers (`lib/domain/providers.dart`)

| Provider | Type |
|---|---|
| `habitRepositoryProvider` | `Provider<HabitRepository>` — **must be overridden** |
| `clockProvider` | `Provider<DateTime Function()>` — override in tests |
| `todayProvider` | `Provider<DateTime>` (date-only; invalidated on app resume) |
| `habitServiceProvider` | `Provider<HabitService>` |
| `habitsProvider` | `StreamProvider<List<Habit>>` (incl. archived) |
| `activeHabitsProvider` / `archivedHabitsProvider` | `Provider<AsyncValue<List<Habit>>>` |
| `habitByIdProvider(id)` | `Provider<AsyncValue<Habit?>>` |
| `completionsProvider` | `StreamProvider<CompletionLog>` |
| `dueHabitsProvider(date)` / `dueTodayProvider` | `Provider<AsyncValue<List<Habit>>>` |
| `streakProvider(id)` | `Provider<StreakInfo?>` |
| `isPerfectDayProvider(date)` | `Provider<bool>` |
| `completionEventsProvider` | `Provider<Stream<CompletionEvent>>` |
| `habitChangesProvider` | `Provider<Stream<HabitChangeEvent>>` |
| `routerProvider` (core/router) | `Provider<GoRouter>` |

Pass `dateOnly(...)` values as family keys.

### Entitlements and feature flags

Two different switches, kept apart on purpose:

- **`FeatureFlags`** (`lib/core/config/feature_flags.dart`,
  `featureFlagsProvider`): is this *build* allowed to show an unfinished
  feature? Compile-time, from `FF_*` dart-defines. The Release A flags
  (`focusTimer`, `missedBlock`, `onboarding`, `goalHabits`) are on by
  default (`FeatureFlags.releaseA`); `paywall` and `ai` are off and nothing
  reads them yet (README "Feature flags").
- **`Entitlements`** (`lib/features/entitlements/entitlements.dart`,
  `entitlementsProvider`): what may *this account* use (plan, project limit,
  AI, ads)? Always `Entitlements.free` for now: no limits, AI off,
  `showAds = true`. Features ask for a capability (`showAds`,
  `aiBreakdown`, …), never for the plan name.

Ads combine an entitlement with a build switch: `adsVisibleProvider` =
`entitlements.showAds && AdConfig.enabled` (`ADS_ENABLED`). Placements:
`AdPlacement.habitsList` between the Today tab's habit cards and
`AdPlacement.habitDetails` on a habit's details; nowhere else.

### Quote providers (`lib/features/quotes/quotes_providers.dart`)

| Provider | Type |
|---|---|
| `quotesApiProvider` (features/auth) | `Provider<QuotesApi>` — `HttpQuotesApi`; `FakeQuotesApi` in tests |
| `quotesCacheProvider` | `Provider<QuotesCache>` — memory by default; `main.dart` overrides it with the hive box `quotes_cache` |
| `quotesUserIdProvider` | `Provider<String?>` — signed-in user id |
| `todayQuoteProvider` | `AsyncNotifierProvider<TodayQuoteController, DailyQuote?>` — today's (local day) quote; cache first, then server; `null` when signed out or no quotes |
| `pastQuotesProvider` | `FutureProvider.autoDispose<List<Quote>>` — the 30 local days before today |
| `savedQuotesProvider` | `AsyncNotifierProvider<SavedQuotesController, List<Quote>>` — loved quotes, newest first; cache first, then server |
| `quoteLoveOverridesProvider` | `NotifierProvider<…, Map<String, bool>>` — love state set on this device |
| `quoteLovedProvider(quote)` | `Provider<bool>` — whether a quote is loved (override, else `quote.loved`) |
| `quoteLoveControllerProvider` | `Provider<QuoteLoveController>` — `toggle` / `setLoved`: optimistic, rolled back on error |

To read today's quote elsewhere (e.g. a home-screen widget bridge):
`ref.watch(todayQuoteProvider).value?.quote` → `text`, `author` (nullable,
anonymous) or `attribution` (`— Author` / `— Unknown`).

## Storage

`HiveHabitRepository` boxes: `habits` (`id → jsonEncode(habit)`), `completions`
(`"<habitId>|yyyy-MM-dd" → true`). Other features should open **their own**
boxes (e.g. `game_profile`, `notification_state`) after `Hive.initFlutter()`
in `main.dart`. Watch streams emit the current value on listen, then on change.
Quotes use the box `quotes_cache` (`QuotesCache.boxName`; keys `owner`,
`today` = JSON `DailyQuote`, `loved` = JSON list of `Quote`).
Release A boxes: `focus_sessions`, `project_session_overrides` and
`goal_profiles` (opened by `HiveProjectRepository` with the other projects
boxes; synced),
`onboarding` (wizard draft, `done:<userId>`, `permissionHandled`; device
only), `missed_block_prompts` (sessions already offered; device only).

## Routes

`StatefulShellRoute.indexedStack` with branches `/today`, `/week` and
`/projects` (Today / Week / Goals). `/habits` (All habits), `/habits/new`,
`/habits/:id`, `/habits/:id/edit` are pushed on the root navigator (full
screen). Use `context.push(AppRoutes.habitDetails(id))`. `/profile`,
`/profile/settings`, `/focus`, `/focus/start?block=&date=`, `/welcome`
(`?from=new` from New project), `/quotes` and `/quotes/saved` are
top-level full-screen routes. Legacy paths redirect: `/calendar` →
`/week`, `/quest` and `/quote` → `/today`.
Home-screen widget and notification links (`perseveo://open`,
`perseveo://quotes` → Today, `perseveo://widget/toggle?habitId=`,
`perseveo://calendar/work-split?date=` → `/week?date=`,
`perseveo://focus`, `perseveo://focus/start?block=&date=`) are mapped in
the router's redirect (`lib/features/widgets_bridge/widget_links.dart`);
the widget bridge contract is in [docs/WIDGETS.md](docs/WIDGETS.md).
Notification taps are resolved in one place,
`notificationTapLocation` (`lib/features/notifications/notification_taps.dart`).

## Testing

```dart
await pumpHabitQuestApp(tester, repository: InMemoryHabitRepository(habits: [...]),
    clock: () => DateTime(2026, 1, 5));
await tester.pumpWidget(wrapForTest(MyWidget(), repository: repo));
```
`test/flutter_test_config.dart` sets `AppTheme.useGoogleFonts = false`.
`pumpHabitQuestApp` / `wrapForTest` take `quotesApi:` (default: a
`FakeQuotesApi` without quotes). Override `featureFlagsProvider` to test a
flag off or on (`FeatureFlags.off`, `.releaseA`, `.all`).
