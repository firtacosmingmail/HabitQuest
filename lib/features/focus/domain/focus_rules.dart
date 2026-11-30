/// Pure focus timer rules (no clock, no storage), see docs/FOCUS.md.
library;

/// The attended rule, in one place (the default until Cosmin decides
/// otherwise): finishing a session that was focused for at least
/// [fraction] of its planned length **and** at least [minimum] marks the
/// session attended (through `ProjectService`, which grants the XP).
abstract final class FocusAttendedRule {
  /// Share of the planned length (the block's length) that must be focused.
  static const fraction = 0.5;

  /// Focused time needed whatever the block length.
  static const minimum = Duration(minutes: 10);

  /// Whether [focused] time on a session planned for [planned] counts.
  static bool isMet({required Duration focused, required Duration planned}) =>
      focused >= minimum &&
      focused.inMilliseconds >= planned.inMilliseconds * fraction;

  /// The focused time needed for a session planned for [planned].
  static Duration needed(Duration planned) {
    final half = Duration(
      milliseconds: (planned.inMilliseconds * fraction).ceil(),
    );
    return half > minimum ? half : minimum;
  }
}

/// The local notification time for a session ending at [plannedEnd]: the
/// next whole minute (platform schedulers drop the seconds, which would
/// fire it early).
DateTime focusNotificationTime(DateTime plannedEnd) {
  final l = plannedEnd.toLocal();
  final floor = DateTime(l.year, l.month, l.day, l.hour, l.minute);
  return floor == l ? floor : floor.add(const Duration(minutes: 1));
}

/// `mm:ss`, or `h:mm:ss` from an hour, for a countdown.
String formatCountdown(Duration d) {
  final s = d.isNegative ? 0 : d.inSeconds;
  final h = s ~/ 3600;
  final m = (s % 3600) ~/ 60;
  final sec = s % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(sec)}' : '${two(m)}:${two(sec)}';
}
