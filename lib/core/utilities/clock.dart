import 'dart:math';

/// Source of "now"; injected so time is deterministic in tests.
abstract interface class Clock {
  /// Current instant.
  DateTime now();
}

/// Real wall clock.
class SystemClock implements Clock {
  /// Creates the system clock.
  const SystemClock();

  @override
  DateTime now() => DateTime.now().toUtc();
}

/// Generates stable unique identifiers.
abstract interface class IdGenerator {
  /// Returns a new unique id (UUID v4 format).
  String next();
}

/// UUID v4 generator backed by a secure random source.
class UuidV4Generator implements IdGenerator {
  /// Creates a generator; pass [random] only in tests.
  UuidV4Generator([Random? random]) : _random = random ?? Random.secure();

  final Random _random;

  @override
  String next() {
    final b = List<int>.generate(16, (_) => _random.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    String hex(int from, int to) => b
        .sublist(from, to)
        .map((v) => v.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex(0, 4)}-${hex(4, 6)}-${hex(6, 8)}-${hex(8, 10)}-${hex(10, 16)}';
  }
}
