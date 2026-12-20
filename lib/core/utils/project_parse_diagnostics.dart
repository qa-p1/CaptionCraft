import 'dart:async';

final Object _projectParseLossesKey = Object();

/// Records content omitted by tolerant model readers when checking a durable
/// recovery candidate. Normal model parsing can still salvage valid siblings.
void recordProjectParseLoss(String reason) {
  final losses = Zone.current[_projectParseLossesKey] as List<String>?;
  losses?.add(reason);
}

/// Reads a recovery snapshot only if no nested content had to be discarded.
T parseIntactProjectSnapshot<T>(T Function() parse) {
  final losses = <String>[];
  final result = runZoned(parse, zoneValues: {_projectParseLossesKey: losses});
  if (losses.isNotEmpty) {
    throw FormatException('Damaged project snapshot: ${losses.first}');
  }
  return result;
}
