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
/// widget URI. A check-off URI lands on the Today tab (the check-off itself
/// is done by the caller).
///
/// `perseveo://quotes` comes from the retired Daily quote widget (still on
/// some home screens): it opens the Today tab, like `perseveo://open`.
String? widgetDeepLinkLocation(Uri uri) {
  if (uri.scheme != WidgetConstants.urlScheme && uri.host.isEmpty) {
    return null;
  }
  if (!_isAppScheme(uri)) return null;
  switch (uri.host) {
    case WidgetConstants.quotesHost:
      return AppRoutes.today;
    case WidgetConstants.openHost:
      return AppRoutes.today;
    case WidgetConstants.widgetHost:
      return AppRoutes.today;
    case WidgetConstants.calendarHost:
      // `/work-split` (any other path also lands on the Week tab: the
      // calendar host has no other widget target).
      final date = parseWidgetDate(
        uri.queryParameters[WidgetConstants.dateParam],
      );
      return AppRoutes.weekOf(date == null ? null : dateKey(date));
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
