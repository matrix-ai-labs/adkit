import '../models/events.dart';
import '../models/privacy.dart';
import '../models/source.dart';

/// Contract implemented by each ad network adapter package (e.g. `adkit_gdt`).
abstract interface class RewardedAdapter {
  /// Canonical network identifier (e.g. `'gdt'`, `'csj'`, `'ks'`, `'pangle'`, `'admob'`, `'fake'`).
  String get network;

  /// Initializes the underlying ad SDK idempotently with the given [privacy] settings.
  Future<void> initialize(AdPrivacy privacy);

  /// Updates privacy preferences after initialization (e.g. after an iOS ATT prompt).
  Future<void> updatePrivacy(AdPrivacy privacy);

  /// Loads a rewarded video ad for [request].
  ///
  /// Server-side verification parameters ([RewardedLoadRequest.verification])
  /// are bound at load time. Implementations must throw [AdLoadException] on
  /// failure.
  Future<LoadedRewardedAd> load(RewardedLoadRequest request);
}

/// Represents a single loaded rewarded video ad ready for immediate presentation.
abstract interface class LoadedRewardedAd {
  /// Source metadata for this loaded ad.
  AdSourceInfo get source;

  /// Positive real-time bidding eCPM reported by the SDK in unified currency
  /// **cents**, or `null` for fixed-floor waterfall / mediation units or when
  /// eCPM is unavailable.
  double? get ecpm;

  /// Presents the ad on screen and emits lifecycle [AdEvent]s.
  ///
  /// Implementations must either:
  /// - fail before presentation by emitting an error on the stream without
  ///   emitting [AdShown], or
  /// - emit [AdShown], optionally [AdClicked], optionally [AdRewarded], and
  ///   strictly pair [AdShown] with a final [AdClosed] once the user closes
  ///   the ad.
  Stream<AdEvent> show();

  /// Reports client-side auction win/loss to the ad SDK when [ecpm] is non-null.
  ///
  /// [secondPrice] is expressed in unified currency **cents**. Non-bidding and
  /// mediation units treat this as a no-op.
  Future<void> reportBidResult({required bool win, double? secondPrice});

  /// Releases native resources held by this ad instance.
  Future<void> dispose();
}
