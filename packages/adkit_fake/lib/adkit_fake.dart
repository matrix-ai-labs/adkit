/// Programmable fake [RewardedAdapter] for unit testing `adkit`.
library;

import 'dart:async';

import 'package:adkit/adkit.dart';

/// Describes how a [FakeRewardedAdapter] should behave for a load/show cycle.
class FakeAdBehavior {
  /// Creates a [FakeAdBehavior].
  const FakeAdBehavior({
    this.loadDelay = Duration.zero,
    this.loadError,
    this.ecpm,
    this.bidReportDelay = Duration.zero,
    this.showDelay = Duration.zero,
    this.closeDelay = Duration.zero,
    this.showError,
    this.midPlayError,
    this.hangBeforeShow = false,
    this.earnReward = true,
    this.emitClick = false,
    this.omitClosedEvent = false,
    this.prematureCloseBeforeShow = false,
    this.rewardBeforeShow = false,
    this.networkTransId = 'fake_tx_001',
  });

  /// Simulated network latency before `load` completes or fails.
  final Duration loadDelay;

  /// If non-null, `load` throws `AdLoadException(loadError!)`.
  final AdError? loadError;

  /// Optional positive real-time bidding eCPM in cents reported on the loaded ad.
  final double? ecpm;

  /// Simulated async delay inside `reportBidResult`.
  final Duration bidReportDelay;

  /// Delay before emitting [AdShown] after `show()` is called.
  final Duration showDelay;

  /// Delay between [AdShown] (and optional click/reward/midPlayError) and [AdClosed].
  final Duration closeDelay;

  /// If non-null, `show()` emits this error before [AdShown].
  final AdError? showError;

  /// If non-null, `show()` emits this error *after* [AdShown] and before [AdClosed]
  /// to simulate a mid-playback stream failure while the native ad VC is visible.
  final AdError? midPlayError;

  /// If `true`, `show()` never emits [AdShown] (useful for testing show timeout).
  final bool hangBeforeShow;

  /// Whether to emit [AdRewarded] before [AdClosed].
  final bool earnReward;

  /// Whether to emit [AdClicked] between [AdShown] and [AdClosed].
  final bool emitClick;

  /// If `true`, closes the stream after [AdShown] without emitting [AdClosed].
  final bool omitClosedEvent;

  /// If `true`, emits [AdClosed] before [AdShown] to simulate a buggy adapter.
  final bool prematureCloseBeforeShow;

  /// If `true`, emits [AdRewarded] without emitting [AdShown] first.
  final bool rewardBeforeShow;

  /// Transaction ID emitted with [AdRewarded].
  final String? networkTransId;
}

/// Recorded bid notification received by a [FakeLoadedRewardedAd].
class FakeBidReport {
  /// Creates a [FakeBidReport].
  const FakeBidReport({required this.win, this.secondPrice});

  /// Whether this ad won the auction.
  final bool win;

  /// Optional second-highest price in cents passed to `reportBidResult`.
  final double? secondPrice;
}

/// Programmable [RewardedAdapter] for tests and offline development.
class FakeRewardedAdapter implements RewardedAdapter {
  /// Creates a [FakeRewardedAdapter] for [network].
  FakeRewardedAdapter({
    this.network = 'fake',
    this.initDelay = Duration.zero,
    this.initError,
    FakeAdBehavior defaultBehavior = const FakeAdBehavior(),
    this.eventTrace,
  }) : _defaultBehavior = defaultBehavior;

  @override
  final String network;

  /// Simulated latency during [initialize].
  final Duration initDelay;

  /// Optional error thrown during [initialize].
  final Object? initError;

  /// Optional shared trace sink recording ordered adapter/ad actions.
  final List<String>? eventTrace;

  final FakeAdBehavior _defaultBehavior;
  final Map<String, List<FakeAdBehavior>> _queuedBehaviors = {};

  /// Number of times [initialize] was called.
  int initCount = 0;

  /// Latest [AdPrivacy] received via [initialize] or [updatePrivacy].
  AdPrivacy? lastPrivacy;

  /// All [RewardedLoadRequest]s received by [load].
  final List<RewardedLoadRequest> loadRequests = [];

  /// All [FakeLoadedRewardedAd]s created by [load].
  final List<FakeLoadedRewardedAd> loadedAds = [];

  /// Queues a sequence of [behaviors] for [unitId] (consumed FIFO).
  void enqueue(String unitId, List<FakeAdBehavior> behaviors) {
    _queuedBehaviors.putIfAbsent(unitId, () => []).addAll(behaviors);
  }

  @override
  Future<void> initialize(AdPrivacy privacy) async {
    initCount += 1;
    lastPrivacy = privacy;
    eventTrace?.add('$network:init');
    if (initDelay > Duration.zero) {
      await Future<void>.delayed(initDelay);
    }
    if (initError != null) {
      throw initError!;
    }
  }

  @override
  Future<void> updatePrivacy(AdPrivacy privacy) async {
    lastPrivacy = privacy;
    eventTrace?.add('$network:updatePrivacy');
  }

  @override
  Future<LoadedRewardedAd> load(RewardedLoadRequest request) async {
    loadRequests.add(request);
    eventTrace?.add('${request.source.unitId}:load');
    final queue = _queuedBehaviors[request.source.unitId];
    final behavior =
        (queue != null && queue.isNotEmpty)
            ? queue.removeAt(0)
            : _defaultBehavior;

    if (behavior.loadDelay > Duration.zero) {
      await Future<void>.delayed(behavior.loadDelay);
    }

    if (behavior.loadError != null) {
      throw AdLoadException(behavior.loadError!);
    }

    final ad = FakeLoadedRewardedAd(
      source: request.source,
      behavior: behavior,
      verification: request.verification,
      eventTrace: eventTrace,
    );
    loadedAds.add(ad);
    return ad;
  }
}

/// Fake [LoadedRewardedAd] created by [FakeRewardedAdapter].
class FakeLoadedRewardedAd implements LoadedRewardedAd {
  /// Creates a [FakeLoadedRewardedAd].
  FakeLoadedRewardedAd({
    required this.source,
    required this.behavior,
    this.verification,
    List<String>? eventTrace,
  }) : _eventTrace = eventTrace;

  @override
  final AdSourceInfo source;

  /// Behavior driving this ad's lifecycle.
  final FakeAdBehavior behavior;

  /// [ServerSideVerification] bound when this ad was loaded.
  final ServerSideVerification? verification;

  final List<String>? _eventTrace;

  /// Bid reports received via [reportBidResult].
  final List<FakeBidReport> bidReports = [];

  /// Whether [dispose] has been called.
  bool disposed = false;

  bool _shown = false;

  @override
  double? get ecpm => behavior.ecpm;

  @override
  Stream<AdEvent> show() {
    if (disposed || _shown) {
      return Stream<AdEvent>.error(
        AdError(
          code: AdErrorCode.showFailed,
          message:
              disposed
                  ? 'Fake ad has already been disposed'
                  : 'Fake ad has already been shown',
        ),
      );
    }
    _shown = true;
    _eventTrace?.add('${source.unitId}:show');
    final controller = StreamController<AdEvent>();

    () async {
      if (behavior.showDelay > Duration.zero) {
        await Future<void>.delayed(behavior.showDelay);
      }
      if (behavior.hangBeforeShow || controller.isClosed) {
        return;
      }
      if (behavior.showError != null) {
        controller.addError(behavior.showError!);
        await controller.close();
        return;
      }
      if (behavior.prematureCloseBeforeShow) {
        controller.add(const AdClosed());
        await controller.close();
        return;
      }
      if (!behavior.rewardBeforeShow) {
        controller.add(AdShown(source));
      }
      if (behavior.emitClick) {
        controller.add(AdClicked(source));
      }
      if (behavior.midPlayError != null) {
        controller.addError(behavior.midPlayError!);
      }
      if (behavior.earnReward) {
        controller.add(AdRewarded(networkTransId: behavior.networkTransId));
      }
      if (behavior.closeDelay > Duration.zero) {
        await Future<void>.delayed(behavior.closeDelay);
      }
      if (controller.isClosed) return;
      if (!behavior.omitClosedEvent) {
        controller.add(const AdClosed());
      }
      await controller.close();
    }();

    return controller.stream;
  }

  @override
  Future<void> reportBidResult({required bool win, double? secondPrice}) async {
    _eventTrace?.add(
      '${source.unitId}:bid_${win ? 'win' : 'loss'}_start:$secondPrice',
    );
    if (behavior.bidReportDelay > Duration.zero) {
      await Future<void>.delayed(behavior.bidReportDelay);
    }
    bidReports.add(FakeBidReport(win: win, secondPrice: secondPrice));
    _eventTrace?.add(
      '${source.unitId}:bid_${win ? 'win' : 'loss'}_done:$secondPrice',
    );
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    _eventTrace?.add('${source.unitId}:dispose');
  }
}
