import 'package:meta/meta.dart';

import 'source.dart';

/// Lifecycle events emitted on [AdSession.events] during ad presentation.
sealed class AdEvent {
  /// Creates an [AdEvent].
  const AdEvent();
}

/// Emitted when an ad source starts loading.
final class AdLoading extends AdEvent {
  /// Creates an [AdLoading] event for [source].
  const AdLoading(this.source);

  /// The ad source being loaded.
  final AdSourceInfo source;
}

/// Emitted when an ad source finishes loading.
final class AdLoaded extends AdEvent {
  /// Creates an [AdLoaded] event for [source].
  const AdLoaded(this.source);

  /// The ad source that loaded.
  final AdSourceInfo source;
}

/// Emitted when an ad becomes visible on screen.
final class AdShown extends AdEvent {
  /// Creates an [AdShown] event for [source].
  const AdShown(this.source);

  /// The ad source currently shown.
  final AdSourceInfo source;
}

/// Emitted when the user taps the ad.
final class AdClicked extends AdEvent {
  /// Creates an [AdClicked] event for [source].
  const AdClicked(this.source);

  /// The ad source that was clicked.
  final AdSourceInfo source;
}

/// Emitted when the ad network confirms the user earned the reward.
final class AdRewarded extends AdEvent {
  /// Creates an [AdRewarded] event.
  const AdRewarded({this.networkTransId});

  /// Optional transaction ID provided by the ad network.
  final String? networkTransId;
}

/// Emitted when the ad is dismissed from screen.
final class AdClosed extends AdEvent {
  /// Creates an [AdClosed] event.
  const AdClosed();
}

/// Emitted when a single ad source attempt fails during a session.
final class AdAttemptFailed extends AdEvent {
  /// Creates an [AdAttemptFailed] event.
  const AdAttemptFailed({required this.source, required this.error});

  /// The ad source that failed.
  final AdSourceInfo source;

  /// Normalized failure details.
  final AdError error;
}

/// Structured telemetry event emitted to the host's `onEvent` callback.
@immutable
class AdTelemetryEvent {
  /// Creates an [AdTelemetryEvent].
  const AdTelemetryEvent({
    required this.sessionId,
    required this.name,
    required this.timestamp,
    this.placement,
    this.network,
    this.unitId,
    this.tierIndex,
    this.latencyMs,
    this.errorCode,
    this.detail,
  });

  /// Unique identifier of the show session.
  final String sessionId;

  /// Event name (e.g. `sessionStart`, `attemptResult`, `adShown`, `sessionOutcome`).
  final String name;

  /// Timestamp when the event was recorded.
  final DateTime timestamp;

  /// Placement name for the session.
  final String? placement;

  /// Ad network name if applicable.
  final String? network;

  /// Ad unit ID if applicable.
  final String? unitId;

  /// Waterfall tier index if applicable.
  final int? tierIndex;

  /// Elapsed duration in milliseconds if applicable.
  final int? latencyMs;

  /// Normalized error code name if applicable.
  final String? errorCode;

  /// Additional non-sensitive metadata.
  final String? detail;

  /// Serializes this telemetry event into a JSON-compatible map.
  Map<String, Object?> toJson() => {
    'session_id': sessionId,
    'name': name,
    'timestamp': timestamp.toUtc().toIso8601String(),
    if (placement != null) 'placement': placement,
    if (network != null) 'network': network,
    if (unitId != null) 'unit_id': unitId,
    if (tierIndex != null) 'tier_index': tierIndex,
    if (latencyMs != null) 'latency_ms': latencyMs,
    if (errorCode != null) 'error_code': errorCode,
    if (detail != null) 'detail': detail,
  };
}
