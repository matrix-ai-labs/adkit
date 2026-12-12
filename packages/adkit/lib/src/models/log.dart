import 'dart:collection';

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

/// In-memory ring buffer that collects [AdLogRecord]s for runtime diagnostics.
///
/// Pass [call] directly to `AdKit.initialize(logger: buffer.call)` and call
/// [exportText] to copy or share a timestamped, redacted execution trace from
/// an installed app.
class AdLogBuffer {
  /// Creates an [AdLogBuffer] retaining up to [maxEntries] records at or above
  /// [minLevel].
  AdLogBuffer({
    int maxEntries = 500,
    this.minLevel = AdLogLevel.debug,
    this.onRecord,
  }) : maxEntries = maxEntries < 1 ? 1 : maxEntries;

  /// Maximum number of log entries kept in memory.
  final int maxEntries;

  /// Minimum severity level recorded by this buffer.
  final AdLogLevel minLevel;

  /// Optional downstream callback invoked for each accepted record.
  final void Function(AdLogRecord record)? onRecord;

  final Queue<AdLogRecord> _records = Queue<AdLogRecord>();

  /// Records [record] if its severity is at or above [minLevel].
  void call(AdLogRecord record) {
    if (record.level.index < minLevel.index) return;
    while (_records.length >= maxEntries) {
      _records.removeFirst();
    }
    _records.addLast(record);
    final callback = onRecord;
    if (callback != null) {
      try {
        callback(record);
      } catch (_) {
        // Never allow host log callbacks to disrupt AdKit control flow.
      }
    }
  }

  /// Returns an unmodifiable snapshot of buffered records in chronological order.
  List<AdLogRecord> get records => List.unmodifiable(_records);

  /// Formats all buffered records as UTC ISO-8601 plain text lines.
  String exportText() => _records
      .map((r) => '${r.timestamp.toUtc().toIso8601String()} $r')
      .join('\n');

  /// Removes all buffered records.
  void clear() => _records.clear();
}
