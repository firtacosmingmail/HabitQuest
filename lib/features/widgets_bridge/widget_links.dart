/// Widget URIs (`perseveo://widget/toggle?habitId=`, `perseveo://quotes`,
/// `perseveo://open`, `perseveo://calendar/work-split?date=`,
/// `perseveo://projects/<id>`, `perseveo://focus`,
/// `perseveo://focus/start?block=&date=`) → in-app behaviour.
library;

import '../../core/router/app_routes.dart';
import '../../core/utils/dates.dart';
import 'widget_constants.dart';

/// Host of the focus timer links: `perseveo://focus` opens `/focus`;
/// `perseveo://focus/start?block=<timeBlockId>&date=<yyyy-MM-dd>` starts a
/// session on that block session (docs/FOCUS.md).
const kFocusLinkHost = WidgetConstants.focusHost;

bool _isAppScheme(Uri uri) =>
    uri.scheme.isEmpty || uri.scheme == WidgetConstants.urlScheme;

/// The habit id of a check-off URI, or `null` for any other URI.
String? toggleHabitId(Uri? uri) {
  if (uri == null || !_isAppScheme(uri)) return null;
  if (uri.host != WidgetConstants.widgetHost) return null;
  if (uri.path != WidgetConstants.togglePath) return null;
  final id = uri.queryParameters[WidgetConstants.habitIdParam];
  return (id == null || id.isEmpty) ? null : id;
}

/// Whether [uri] is the background daily refresh
/// (`perseveo://widget/refresh`, sent by Android's `WidgetRefreshWorker`).
bool isWidgetRefreshUri(Uri? uri) =>
    uri != null &&
    _isAppScheme(uri) &&
    uri.host == WidgetConstants.widgetHost &&
    uri.path == WidgetConstants.refreshPath;

/// The in-app location for a widget URI that opened the app (go_router
/// sees the platform deep link with its host), or `null` if [uri] is not a
/// widget URI. A check-off URI lands on the Habits tab (the check-off itself
/// is done by the caller).
///
/// The quotes link maps to the Quotes screen stacked on the Habits tab, never
/// to a stack holding only Quotes: the link is then consumed by this one
/// navigation, Back returns to Habits, and a later launcher start (which on
/// Android 12+ resumes the same activity) shows Habits rather than replaying
/// the Quotes screen.
String? widgetDeepLinkLocation(Uri uri) {
  if (uri.scheme != WidgetConstants.urlScheme && uri.host.isEmpty) {
    return null;
  }
  if (!_isAppScheme(uri)) return null;
  switch (uri.host) {
    case WidgetConstants.quotesHost:
      return uri.path == '/saved'
          ? AppRoutes.habitsSavedQuotes
          : AppRoutes.habitsQuotes;
    case WidgetConstants.openHost:
      return AppRoutes.habits;
    case WidgetConstants.widgetHost:
      return AppRoutes.habits;
    case WidgetConstants.calendarHost:
      // `/work-split` (any other path also lands on the Work split view:
      // the calendar host has no other widget target).
      final date = parseWidgetDate(
        uri.queryParameters[WidgetConstants.dateParam],
      );
      return AppRoutes.calendarWorkSplit(date == null ? null : dateKey(date));
    case WidgetConstants.projectsHost:
      final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
      if (segments.isEmpty) return AppRoutes.projects;
      return AppRoutes.projectDetails(Uri.encodeComponent(segments.first));
    case kFocusLinkHost:
      // `perseveo://focus` (the Focus widget, or any other path) opens the
      // timer screen; `perseveo://focus/start?block=&date=` starts a session
      // on that block session.
      final block = uri.queryParameters[AppRoutes.focusBlockParam];
      if (uri.path != '/start' || block == null || block.isEmpty) {
        return AppRoutes.focus;
      }
      final date = parseWidgetDate(
        uri.queryParameters[AppRoutes.focusDateParam],
      );
      return AppRoutes.focusStart(block, date == null ? null : dateKey(date));
  }
  return null;
}

/// A strict `yyyy-MM-dd` day, or `null` when missing or invalid (e.g.
/// `2026-02-30`).
DateTime? parseWidgetDate(String? value) {
  if (value == null || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
    return null;
  }
  final d = parseDateKey(value);
  return dateKey(d) == value ? d : null;
}
