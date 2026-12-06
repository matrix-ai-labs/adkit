import 'events.dart';
import 'source.dart';

/// Reasons why no ad could be presented during a `showRewarded` session.
enum UnavailableReason {
  /// All configured sources failed or returned no fill.
  noFill,

  /// The session exceeded its total timeout budget.
  timeout,

  /// Ads are globally disabled by configuration.
  disabled,

  /// `AdKit.initialize` has not completed yet.
  notInitialized,

  /// Another `showRewarded` session is already active.
  busy,

  /// No route matched the current platform or placement.
  noMatchingRoute,
}

/// Exhaustive terminal result of a `showRewarded` session.
sealed class RewardedOutcome {
  /// Creates a [RewardedOutcome].
  const RewardedOutcome();

  /// The ad source involved in the outcome, if any.
  AdSourceInfo? get source;

  /// Total time elapsed from `showRewarded` invocation until this outcome.
  Duration get waited;
}

/// The user watched the rewarded video and earned a client-side reward callback.
///
/// Hosts using S2S verification should confirm the reward ticket on their
/// backend before granting permanent entitlements.
final class RewardEarned extends RewardedOutcome {
  /// Creates a [RewardEarned] outcome.
  const RewardEarned({
    required this.source,
    required this.waited,
    this.networkTransId,
  });

  @override
  final AdSourceInfo source;

  @override
  final Duration waited;

  /// Optional transaction ID reported by the ad network SDK.
  final String? networkTransId;
}

/// The ad was shown and dismissed by the user without earning a reward.
final class AdDismissed extends RewardedOutcome {
  /// Creates an [AdDismissed] outcome.
  const AdDismissed({required this.source, required this.waited});

  @override
  final AdSourceInfo source;

  @override
  final Duration waited;
}

/// No ad could be shown due to fill, timeout, state, or routing constraints.
final class AdUnavailable extends RewardedOutcome {
  /// Creates an [AdUnavailable] outcome.
  const AdUnavailable({
    required this.reason,
    required this.waited,
    this.attempts = const [],
  });

  @override
  AdSourceInfo? get source => null;

  @override
  final Duration waited;

  /// Specific reason why an ad was unavailable.
  final UnavailableReason reason;

  /// Attempts executed before giving up.
  final List<AdAttempt> attempts;
}

/// Presenting a loaded ad failed or an unexpected SDK error occurred.
final class AdFailed extends RewardedOutcome {
  /// Creates an [AdFailed] outcome.
  const AdFailed({required this.error, required this.waited, this.source});

  @override
  final AdSourceInfo? source;

  @override
  final Duration waited;

  /// Failure details.
  final AdError error;
}

/// Handle returned immediately by `AdKit.instance.showRewarded`.
class AdSession {
  /// Creates an [AdSession].
  const AdSession({
    required this.sessionId,
    required this.events,
    required this.outcome,
  });

  /// Unique identifier for this show session.
  final String sessionId;

  /// Broadcast stream of lifecycle [AdEvent]s emitted during this session.
  ///
  /// Automatically closes after [outcome] completes.
  final Stream<AdEvent> events;

  /// Future completing exactly once with the terminal [RewardedOutcome].
  final Future<RewardedOutcome> outcome;
}
