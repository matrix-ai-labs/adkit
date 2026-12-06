import 'package:meta/meta.dart';

import '../models/source.dart';

/// Persistence interface for caching the last known valid remote config.
abstract interface class AdConfigCache {
  /// Reads a previously cached JSON map, or `null` if unavailable.
  Future<Map<String, Object?>?> read();

  /// Persists the raw JSON map of a validated remote config.
  Future<void> write(Map<String, Object?> json);
}

/// Circuit breaker settings applied per `(network, unitId)`.
@immutable
class CircuitBreakerConfig {
  /// Creates a [CircuitBreakerConfig].
  const CircuitBreakerConfig({
    this.failureThreshold = 4,
    this.cooldown = const Duration(minutes: 5),
  });

  /// Parses [CircuitBreakerConfig] from a JSON map.
  factory CircuitBreakerConfig.fromJson(Map<String, Object?> json) {
    final threshold = _readInt(json['failure_threshold'], fallback: 4);
    final cooldownSec = _readInt(json['cooldown_seconds'], fallback: 300);
    return CircuitBreakerConfig(
      failureThreshold: threshold < 1 ? 1 : threshold,
      cooldown: Duration(seconds: cooldownSec < 1 ? 1 : cooldownSec),
    );
  }

  /// Consecutive failures required to trip the circuit breaker.
  final int failureThreshold;

  /// Duration to skip a tripped source before allowing a retry.
  final Duration cooldown;
}

/// Configuration for a single ad unit source inside a [TierConfig].
@immutable
class AdSourceConfig {
  /// Creates an [AdSourceConfig].
  const AdSourceConfig({
    required this.network,
    required this.unitId,
    this.floorEcpm,
  });

  /// Parses an [AdSourceConfig] from JSON.
  factory AdSourceConfig.fromJson(Map<String, Object?> json) {
    final network = json['network'];
    final unitId = json['unit_id'];
    if (network is! String || network.isEmpty) {
      throw const FormatException('Missing or invalid source.network');
    }
    if (unitId is! String || unitId.isEmpty) {
      throw const FormatException('Missing or invalid source.unit_id');
    }
    final rawFloor = json['floor_ecpm'];
    final floorEcpm =
        rawFloor is num && rawFloor.isFinite ? rawFloor.toDouble() : null;
    return AdSourceConfig(
      network: network,
      unitId: unitId,
      floorEcpm: floorEcpm,
    );
  }

  /// Ad network identifier.
  final String network;

  /// Network ad unit identifier.
  final String unitId;

  /// Optional floor eCPM in unified currency **cents** (e.g. `26000` for 260 CNY).
  ///
  /// Sources with `floorEcpm == null || floorEcpm <= 0` are treated as fallback
  /// units and are never skipped by the circuit breaker.
  final double? floorEcpm;

  /// Converts this config into an [AdSourceInfo] for [tierIndex].
  AdSourceInfo toSourceInfo(int tierIndex) => AdSourceInfo(
    network: network,
    unitId: unitId,
    tierIndex: tierIndex,
    floorEcpm: floorEcpm,
  );
}

/// A single waterfall tier containing one or more [sources].
@immutable
class TierConfig {
  /// Creates a [TierConfig].
  const TierConfig({
    required this.sources,
    this.parallel = false,
    this.loadTimeout = const Duration(milliseconds: 3000),
  });

  /// Parses a [TierConfig] from JSON.
  factory TierConfig.fromJson(Map<String, Object?> json) {
    final rawSources = json['sources'];
    if (rawSources is! List) {
      throw const FormatException('tier.sources must be a list');
    }
    final sources = <AdSourceConfig>[
      for (final item in rawSources)
        AdSourceConfig.fromJson(
          _requireStringMap(item, 'tier.sources item must be an object'),
        ),
    ];
    final timeoutMs = _readInt(json['load_timeout_ms'], fallback: 3000);
    return TierConfig(
      sources: List.unmodifiable(sources),
      parallel: json['parallel'] == true,
      loadTimeout: Duration(milliseconds: timeoutMs < 100 ? 100 : timeoutMs),
    );
  }

  /// Whether [sources] in this tier are loaded concurrently.
  final bool parallel;

  /// Timeout budget for loading this tier.
  final Duration loadTimeout;

  /// Candidate ad sources in priority order.
  final List<AdSourceConfig> sources;
}

/// Matching condition for selecting a [RouteConfig].
@immutable
class RouteMatcher {
  /// Creates a [RouteMatcher].
  const RouteMatcher({this.platforms = const ['*']});

  /// Parses a [RouteMatcher] from JSON.
  factory RouteMatcher.fromJson(Map<String, Object?>? json) {
    if (json == null) return const RouteMatcher();
    return RouteMatcher(
      platforms: _readStringList(json['platform'], fallback: const ['*']),
    );
  }

  /// Allowed platforms (e.g. `['ios']`, `['*']`).
  final List<String> platforms;

  /// Returns `true` if [platform] satisfies this matcher.
  bool matches({required String platform}) {
    final normalizedPlatform = platform.toLowerCase();
    return platforms.any(
      (p) => p == '*' || p.toLowerCase() == normalizedPlatform,
    );
  }
}

/// A platform-specific waterfall route within a [PlacementConfig].
@immutable
class RouteConfig {
  /// Creates a [RouteConfig].
  const RouteConfig({required this.when, required this.tiers});

  /// Parses a [RouteConfig] from JSON.
  factory RouteConfig.fromJson(Map<String, Object?> json) {
    final rawWhen = _tryStringMap(json['when']);
    final rawTiers = json['tiers'];
    if (rawTiers is! List) {
      throw const FormatException('route.tiers must be a list');
    }
    final tiers = <TierConfig>[
      for (final item in rawTiers)
        TierConfig.fromJson(
          _requireStringMap(item, 'route.tiers item must be an object'),
        ),
    ];
    return RouteConfig(
      when: RouteMatcher.fromJson(rawWhen),
      tiers: List.unmodifiable(tiers),
    );
  }

  /// Condition controlling when this route applies.
  final RouteMatcher when;

  /// Ordered waterfall tiers for this route.
  final List<TierConfig> tiers;
}

/// Configuration for a single logical ad placement.
@immutable
class PlacementConfig {
  /// Creates a [PlacementConfig].
  const PlacementConfig({
    required this.routes,
    this.totalTimeout = const Duration(milliseconds: 30000),
    this.showTimeout = const Duration(milliseconds: 5000),
  });

  /// Parses a [PlacementConfig] from JSON.
  factory PlacementConfig.fromJson(Map<String, Object?> json) {
    final rawRoutes = json['routes'];
    if (rawRoutes is! List) {
      throw const FormatException('placement.routes must be a list');
    }
    final routes = <RouteConfig>[
      for (final item in rawRoutes)
        RouteConfig.fromJson(
          _requireStringMap(item, 'placement.routes item must be an object'),
        ),
    ];
    final totalMs = _readInt(json['total_timeout_ms'], fallback: 30000);
    final showMs = _readInt(json['show_timeout_ms'], fallback: 5000);
    return PlacementConfig(
      totalTimeout: Duration(milliseconds: totalMs < 200 ? 200 : totalMs),
      showTimeout: Duration(milliseconds: showMs < 200 ? 200 : showMs),
      routes: List.unmodifiable(routes),
    );
  }

  /// Total loading and pre-show fallback timeout budget across all tiers.
  final Duration totalTimeout;

  /// Maximum time to wait for `AdShown` after calling native `show()`.
  final Duration showTimeout;

  /// Ordered routes evaluated top-to-bottom.
  final List<RouteConfig> routes;

  /// Returns the first [RouteConfig] matching [platform], or `null`.
  RouteConfig? matchRoute({required String platform}) {
    for (final route in routes) {
      if (route.when.matches(platform: platform)) {
        return route;
      }
    }
    return null;
  }
}

/// Top-level configuration parsed from JSON or provided locally.
@immutable
class AdKitConfig {
  /// Creates an [AdKitConfig].
  const AdKitConfig({
    required this.version,
    required this.enabled,
    required this.placements,
    this.circuitBreaker = const CircuitBreakerConfig(),
    this.aliases = const {},
  });

  /// Parses and validates an [AdKitConfig] from a JSON map.
  ///
  /// Throws [FormatException] if required fields are invalid or `alias_of`
  /// references a missing or chained target.
  factory AdKitConfig.fromJson(Map<String, Object?> json) {
    final version = _readInt(json['version'], fallback: 1);
    final enabled = json['enabled'] != false;
    final rawCb = _tryStringMap(json['circuit_breaker']);
    final circuitBreaker =
        rawCb != null
            ? CircuitBreakerConfig.fromJson(rawCb)
            : const CircuitBreakerConfig();

    final rawPlacements = _tryStringMap(json['placements']);
    if (rawPlacements == null) {
      throw const FormatException('placements must be an object');
    }

    final placements = <String, PlacementConfig>{};
    final aliases = <String, String>{};

    for (final entry in rawPlacements.entries) {
      final value = _tryStringMap(entry.value);
      if (value == null) {
        throw FormatException('placement "${entry.key}" must be an object');
      }
      final aliasOf = value['alias_of'];
      if (aliasOf != null) {
        if (aliasOf is! String || aliasOf.isEmpty) {
          throw FormatException(
            'placement "${entry.key}" has invalid alias_of',
          );
        }
        aliases[entry.key] = aliasOf;
      } else {
        placements[entry.key] = PlacementConfig.fromJson(value);
      }
    }

    // Validate aliases: must point directly to a concrete placement (no cycles).
    for (final entry in aliases.entries) {
      if (entry.key == entry.value || !placements.containsKey(entry.value)) {
        throw FormatException(
          'placement "${entry.key}" alias_of "${entry.value}" must reference '
          'a concrete placement',
        );
      }
    }

    return AdKitConfig(
      version: version,
      enabled: enabled,
      circuitBreaker: circuitBreaker,
      placements: Map.unmodifiable(placements),
      aliases: Map.unmodifiable(aliases),
    );
  }

  /// Monotonically non-decreasing configuration version.
  final int version;

  /// Global kill-switch for ad serving.
  final bool enabled;

  /// Circuit breaker thresholds.
  final CircuitBreakerConfig circuitBreaker;

  /// Concrete placements keyed by placement name.
  final Map<String, PlacementConfig> placements;

  /// Alias map from secondary placement name to concrete placement name.
  final Map<String, String> aliases;

  /// Resolves [placement] (including `alias_of`) to a concrete [PlacementConfig].
  PlacementConfig? resolvePlacement(String placement) {
    final target = aliases[placement] ?? placement;
    return placements[target];
  }
}

Map<String, Object?>? _tryStringMap(Object? raw) {
  if (raw is Map<String, Object?>) return raw;
  if (raw is Map) {
    final converted = <String, Object?>{};
    for (final entry in raw.entries) {
      final key = entry.key;
      if (key is! String) return null;
      converted[key] = entry.value;
    }
    return converted;
  }
  return null;
}

Map<String, Object?> _requireStringMap(Object? raw, String errorMessage) {
  final map = _tryStringMap(raw);
  if (map == null) {
    throw FormatException(errorMessage);
  }
  return map;
}

int _readInt(Object? raw, {required int fallback}) {
  if (raw is int) return raw;
  if (raw is num && raw.isFinite) return raw.toInt();
  return fallback;
}

List<String> _readStringList(Object? raw, {required List<String> fallback}) {
  if (raw is! List) return fallback;
  final result = <String>[
    for (final item in raw)
      if (item is String && item.isNotEmpty) item,
  ];
  return result.isEmpty ? fallback : List.unmodifiable(result);
}
