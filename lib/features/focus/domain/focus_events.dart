import '../models/focus_session.dart';

enum FocusEventType {
  /// A session was started on this device.
  started,

  /// The running session was paused.
  paused,

  /// The paused session was resumed ([FocusSession.plannedEnd] moved).
  resumed,

  /// The session ended with [FocusOutcome.finished]: finished early by the
  /// user, or reached its planned end ([FocusEvent.reachedEnd]).
  finished,

  /// The session was stopped without finishing.
  abandoned,

  /// "Skip break": the current break was cut short (the session itself is
  /// unchanged; its device-local phase plan moved the later phases).
  breakSkipped,

  /// A session changed through sync (another device) or a local wipe. The
  /// active session may have changed: re-read [FocusService.active].
  synced,
}

/// Emitted by `FocusService` after every change was persisted (like
/// `ProjectChangeEvent`). The timer widget and the reminders refresh on
/// these; nothing else needs to poll.
class FocusEvent {
  final FocusEventType type;

  /// The session after the change.
  final FocusSession session;

  /// For [FocusEventType.finished]: whether the attended rule was met (the
  /// session was then marked attended through `ProjectService`).
  final bool attended;

  /// For [FocusEventType.finished]: it ran to its planned end (rather than
  /// being finished early).
  final bool reachedEnd;

  const FocusEvent(
    this.type,
    this.session, {
    this.attended = false,
    this.reachedEnd = false,
  });

  @override
  bool operator ==(Object other) =>
      other is FocusEvent &&
      other.type == type &&
      other.session == session &&
      other.attended == attended &&
      other.reachedEnd == reachedEnd;

  @override
  int get hashCode => Object.hash(type, session, attended, reachedEnd);

  @override
  String toString() =>
      'FocusEvent(${type.name}, ${session.id}'
      '${attended ? ', attended' : ''}${reachedEnd ? ', reached end' : ''})';
}

/// Thrown by `FocusService.start` while another session is active (one
/// active session per account).
class FocusSessionActiveException implements Exception {
  final FocusSession active;

  const FocusSessionActiveException(this.active);

  @override
  String toString() => 'FocusSessionActiveException(${active.id})';
}
