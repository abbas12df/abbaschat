/// Lightweight sliding-window rate limiter to protect against message flooding
/// and repeated cryptographic/decryption abuse.
class RateLimiter {
  final int maxEvents;
  final Duration window;
  final Map<String, List<DateTime>> _events = {};

  RateLimiter({required this.maxEvents, required this.window});

  /// Returns true if the event for [key] is allowed, or false if rate-limited.
  bool allow([String key = 'default']) {
    final now = DateTime.now();
    final cutoff = now.subtract(window);
    final timestamps = _events.putIfAbsent(key, () => []);

    timestamps.removeWhere((t) => t.isBefore(cutoff));
    if (timestamps.length >= maxEvents) {
      return false;
    }

    timestamps.add(now);
    return true;
  }

  /// Clears tracked timestamps for [key], or all keys if omitted.
  void reset([String? key]) {
    if (key == null) {
      _events.clear();
    } else {
      _events.remove(key);
    }
  }
}

