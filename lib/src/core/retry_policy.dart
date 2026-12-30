import 'dart:math' as math;

/// Defines automatic exponential-backoff retry behavior for a [Command].
///
/// Retries are collaborative with [CancellationToken]: if the command is
/// cancelled while waiting between attempts, the retry loop aborts immediately
/// with a [CancellationException].
class RetryPolicy {
  /// Maximum number of execution attempts (including the initial attempt).
  ///
  /// Must be at least `1`. Defaults to `3`.
  final int maxAttempts;

  /// Delay applied after the first failed attempt before retrying.
  ///
  /// Defaults to `200ms`.
  final Duration initialDelay;

  /// Multiplier applied exponentially to [initialDelay] for subsequent retries.
  ///
  /// Must be at least `1.0`. Defaults to `2.0`.
  final double backoffMultiplier;

  /// Optional upper bound for the computed retry delay.
  final Duration? maxDelay;

  /// Optional predicate determining whether an [error] thrown on [attempt]
  /// (1-indexed) should be retried.
  ///
  /// When omitted, all non-[CancellationException] errors are retried until
  /// [maxAttempts] is reached.
  final bool Function(Object error, int attempt)? shouldRetry;

  /// Creates a [RetryPolicy].
  const RetryPolicy({
    this.maxAttempts = 3,
    this.initialDelay = const Duration(milliseconds: 200),
    this.backoffMultiplier = 2.0,
    this.maxDelay,
    this.shouldRetry,
  })  : assert(maxAttempts >= 1, 'maxAttempts must be at least 1'),
        assert(
          backoffMultiplier >= 1.0,
          'backoffMultiplier must be at least 1.0',
        );

  /// Computes the delay to wait after the given 1-indexed [attempt] fails.
  ///
  /// Uses exponential backoff: `initialDelay * backoffMultiplier^(attempt - 1)`,
  /// capped at [maxDelay] when provided.
  Duration delayForAttempt(int attempt) {
    if (initialDelay <= Duration.zero) {
      return Duration.zero;
    }

    final exponent = attempt <= 1 ? 0 : attempt - 1;
    final scaledMicros =
        initialDelay.inMicroseconds * math.pow(backoffMultiplier, exponent);

    final capMicros = maxDelay?.inMicroseconds;
    if (!scaledMicros.isFinite) {
      return maxDelay ?? initialDelay;
    }
    if (capMicros != null && scaledMicros >= capMicros) {
      return maxDelay!;
    }

    const maxSafeMicros = 9007199254740991.0; // 2^53 - 1 (safe on VM & JS)
    if (scaledMicros >= maxSafeMicros) {
      return const Duration(microseconds: 9007199254740991);
    }

    return Duration(microseconds: scaledMicros.round());
  }
}
