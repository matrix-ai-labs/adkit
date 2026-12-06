import 'package:meta/meta.dart';

/// Identifies a single ad unit from a specific ad network.
@immutable
class AdSourceInfo {
  /// Creates an [AdSourceInfo].
  const AdSourceInfo({
    required this.network,
    required this.unitId,
    this.tierIndex = 0,
    this.floorEcpm,
  });

  /// Canonical network identifier (for example `'gdt'`, `'pangle'`, `'admob'`).
  final String network;

  /// Ad unit / placement identifier assigned by the ad network.
  final String unitId;

  /// Zero-based waterfall tier index in which this source was configured.
  final int tierIndex;

  /// Optional configured eCPM floor in unified currency **cents** (e.g. `26000`
  /// for 260 CNY). `null` or `<= 0` indicates a no-floor fallback unit.
  final double? floorEcpm;

  /// Unique circuit-breaker key for this ad source.
  String get key => '$network:$unitId';

  @override
  bool operator ==(Object other) {
    return other is AdSourceInfo &&
        other.network == network &&
        other.unitId == unitId &&
        other.tierIndex == tierIndex &&
        other.floorEcpm == floorEcpm;
  }

  @override
  int get hashCode => Object.hash(network, unitId, tierIndex, floorEcpm);

  @override
  String toString() => 'AdSourceInfo($network:$unitId, tier=$tierIndex)';
}

/// Normalized error categories across all ad network adapters.
enum AdErrorCode {
  /// The ad network returned no fill for the request.
  noFill,

  /// A network or connectivity error occurred.
  network,

  /// The request or presentation exceeded its timeout budget.
  timeout,

  /// The adapter or unit configuration is invalid or missing.
  invalidConfig,

  /// The loaded ad failed to present on screen.
  showFailed,

  /// An unexpected internal or SDK error occurred.
  internal,
}

/// Structured error information produced by an adapter or the scheduler.
@immutable
class AdError {
  /// Creates an [AdError].
  const AdError({required this.code, required this.message, this.networkCode});

  /// Normalized error category.
  final AdErrorCode code;

  /// Human-readable error description.
  final String message;

  /// Optional raw error code reported by the underlying ad SDK.
  final String? networkCode;

  @override
  String toString() =>
      'AdError(code=$code, networkCode=$networkCode, message=$message)';
}

/// Exception thrown by a [RewardedAdapter] when loading an ad fails.
class AdLoadException implements Exception {
  /// Creates an [AdLoadException] wrapping an [AdError].
  const AdLoadException(this.error);

  /// The normalized error describing why the load failed.
  final AdError error;

  @override
  String toString() => 'AdLoadException($error)';
}

/// Summary of a single ad source load or show attempt during a session.
@immutable
class AdAttempt {
  /// Creates an [AdAttempt].
  const AdAttempt({
    required this.source,
    required this.succeeded,
    required this.latency,
    this.error,
  });

  /// The ad source that was attempted.
  final AdSourceInfo source;

  /// Whether this attempt succeeded in loading (or showing).
  final bool succeeded;

  /// Elapsed duration of the attempt.
  final Duration latency;

  /// Error details if [succeeded] is `false`.
  final AdError? error;
}

/// Parameters passed to ad networks for server-side verification (SSV).
///
/// Sensitive values ([userId], [customData]) are never included in default
/// log output.
@immutable
class ServerSideVerification {
  /// Creates a [ServerSideVerification] payload.
  const ServerSideVerification({this.userId, this.customData});

  /// Host application user identifier.
  final String? userId;

  /// Opaque payload (such as a one-time reward ticket ID) forwarded to S2S
  /// callbacks.
  final String? customData;
}

/// Request passed to a [RewardedAdapter] when loading a rewarded video ad.
@immutable
class RewardedLoadRequest {
  /// Creates a [RewardedLoadRequest].
  const RewardedLoadRequest({
    required this.source,
    required this.timeout,
    this.verification,
  });

  /// Target ad source to load.
  final AdSourceInfo source;

  /// Maximum time allowed for this load request.
  final Duration timeout;

  /// Optional SSV parameters for networks that bind SSV at load time.
  final ServerSideVerification? verification;
}
