import 'package:meta/meta.dart';

/// Severity level for [AdLogRecord].
enum AdLogLevel {
  /// Detailed diagnostic information.
  debug,

  /// Normal operational lifecycle messages.
  info,

  /// Recoverable issues or fallback behavior.
  warning,

  /// Errors affecting ad loading, presentation, or configuration.
  error,
}

/// Structured log entry emitted by [AdKit].
///
/// Sensitive user identifiers and SSV payloads are never included in [message].
@immutable
class AdLogRecord {
  /// Creates an [AdLogRecord].
  const AdLogRecord({
    required this.level,
    required this.message,
    required this.timestamp,
    this.error,
  });

  /// Log severity level.
  final AdLogLevel level;

  /// Diagnostic message.
  final String message;

  /// Timestamp when the log was created.
  final DateTime timestamp;

  /// Optional associated error object.
  final Object? error;

  @override
  String toString() =>
      '[${level.name.toUpperCase()}] $message${error != null ? ' ($error)' : ''}';
}
