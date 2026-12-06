import '../config/adkit_config.dart';
import '../models/source.dart';

/// Tracks consecutive load failures per `(network, unitId)` and temporarily
/// skips non-fallback sources that exceed [CircuitBreakerConfig.failureThreshold].
class CircuitBreaker {
  /// Creates a [CircuitBreaker] with an optional injectable clock for testing.
  CircuitBreaker({DateTime Function()? now}) : _now = now ?? DateTime.now;

  final DateTime Function() _now;
  final Map<String, _SourceState> _states = {};

  /// Returns `true` if [source] should be skipped due to an open circuit.
  ///
  /// Fallback units with `floorEcpm == null || floorEcpm <= 0` are exempt and
  /// never skipped, ensuring the bottom safety-net tier remains reachable.
  bool shouldSkip(AdSourceInfo source) {
    final floor = source.floorEcpm;
    if (floor == null || floor <= 0) {
      return false;
    }
    return isOpen(source.key);
  }

  /// Returns `true` if [sourceKey] is currently tripped and within cooldown.
  bool isOpen(String sourceKey) {
    final state = _states[sourceKey];
    if (state == null || state.openUntil == null) return false;
    if (!_now().isBefore(state.openUntil!)) {
      // Cooldown expired: reset state so the source gets a fresh chance.
      _states.remove(sourceKey);
      return false;
    }
    return true;
  }

  /// Resets failure count for [sourceKey] after a successful load.
  void recordSuccess(String sourceKey) {
    _states.remove(sourceKey);
  }

  /// Records a load failure for [sourceKey] and trips the circuit if the
  /// consecutive failure threshold is reached.
  ///
  /// Local connectivity ([AdErrorCode.network]) and configuration
  /// ([AdErrorCode.invalidConfig]) errors are exempt and do not increment the
  /// consecutive failure counter.
  void recordFailure(
    String sourceKey,
    AdErrorCode errorCode,
    CircuitBreakerConfig config,
  ) {
    if (errorCode == AdErrorCode.network ||
        errorCode == AdErrorCode.invalidConfig) {
      return;
    }
    final state = _states.putIfAbsent(sourceKey, _SourceState.new);
    state.consecutiveFailures += 1;
    if (state.consecutiveFailures >= config.failureThreshold) {
      state.openUntil = _now().add(config.cooldown);
    }
  }

  /// Clears all tracked failure state.
  void clear() => _states.clear();
}

class _SourceState {
  int consecutiveFailures = 0;
  DateTime? openUntil;
}
