/// Walks a decoded JSON tree by map key and list index. Returns null on any
/// miss, so callers never need to guard each step.
dynamic ytAt(dynamic node, List<Object> path) {
  var current = node;
  for (final step in path) {
    if (current is Map && step is String) {
      current = current[step];
    } else if (current is List && step is int && step >= 0 && step < current.length) {
      current = current[step];
    } else {
      return null;
    }
    if (current == null) return null;
  }
  return current;
}
