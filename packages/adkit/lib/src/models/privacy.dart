import 'package:meta/meta.dart';

/// User privacy and consent preferences forwarded to ad network adapters.
@immutable
class AdPrivacy {
  /// Creates an [AdPrivacy] configuration.
  const AdPrivacy({
    this.trackingAuthorized,
    this.gdprConsent,
    this.ccpaDoNotSell,
    this.childDirected = false,
  });

  /// Whether iOS App Tracking Transparency (ATT) authorization was granted.
  ///
  /// `null` indicates that ATT status has not been determined or prompted yet.
  final bool? trackingAuthorized;

  /// Whether the user has granted GDPR consent for personalized ads.
  ///
  /// `null` indicates that GDPR consent is not applicable or not yet collected.
  final bool? gdprConsent;

  /// Whether the user opted out of data sale under CCPA.
  final bool? ccpaDoNotSell;

  /// Whether the app or current user is subject to COPPA child-directed rules.
  final bool childDirected;

  /// Returns a copy of this [AdPrivacy] with the given fields replaced.
  AdPrivacy copyWith({
    bool? trackingAuthorized,
    bool? gdprConsent,
    bool? ccpaDoNotSell,
    bool? childDirected,
  }) {
    return AdPrivacy(
      trackingAuthorized: trackingAuthorized ?? this.trackingAuthorized,
      gdprConsent: gdprConsent ?? this.gdprConsent,
      ccpaDoNotSell: ccpaDoNotSell ?? this.ccpaDoNotSell,
      childDirected: childDirected ?? this.childDirected,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is AdPrivacy &&
        other.trackingAuthorized == trackingAuthorized &&
        other.gdprConsent == gdprConsent &&
        other.ccpaDoNotSell == ccpaDoNotSell &&
        other.childDirected == childDirected;
  }

  @override
  int get hashCode => Object.hash(
    trackingAuthorized,
    gdprConsent,
    ccpaDoNotSell,
    childDirected,
  );
}
