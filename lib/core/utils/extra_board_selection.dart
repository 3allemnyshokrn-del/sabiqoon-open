Set<int> officialBoardIdsExcludingExtra({
  required Set<int> selected,
  required Set<int> extra,
}) {
  return Set<int>.of(selected)..removeAll(extra);
}

Set<int> resizeExtraBoardSelection({
  required Set<int> current,
  required int desired,
  required Iterable<int> candidates,
  required Set<int> blocked,
}) {
  if (desired <= 0) return <int>{};

  final result = <int>{};
  for (final id in current) {
    if (result.length >= desired) break;
    result.add(id);
  }
  if (result.length < desired) {
    for (final id in candidates) {
      if (result.length >= desired) break;
      if (!blocked.contains(id)) result.add(id);
    }
  }
  return result;
}
