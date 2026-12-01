import 'dart:math';

import 'track.dart';

/// Samples without replacement inside each round, favoring tracks with fewer
/// plays and those that have not been heard recently.
class ShuffleCycle {
  ShuffleCycle({Random? random}) : _random = random ?? Random();
  final Random _random;
  final Set<String> _heard = {};

  void reset() => _heard.clear();

  int choose(
    List<Track> tracks, {
    int current = -1,
    required Map<String, int> counts,
    required Map<String, int> lastPlayed,
    required DateTime now,
  }) {
    if (tracks.length < 2) return tracks.isEmpty ? -1 : 0;
    if (current >= 0 && current < tracks.length) {
      _heard.add(tracks[current].key);
    }
    var candidates = [
      for (final (index, track) in tracks.indexed)
        if (index != current && !_heard.contains(track.key)) index,
    ];
    if (candidates.isEmpty) {
      _heard.clear();
      candidates = [
        for (var i = 0; i < tracks.length; i++)
          if (i != current) i,
      ];
    }
    final weights = candidates.map((index) {
      final key = tracks[index].key;
      final timestamp = lastPlayed[key];
      final hours = timestamp == null
          ? 168
          : ((now.millisecondsSinceEpoch - timestamp) ~/ 3600000).clamp(0, 168);
      return (0.35 + 0.65 * hours / 168) / (1 + (counts[key] ?? 0));
    }).toList();
    var roll = _random.nextDouble() * weights.fold<double>(0, (a, b) => a + b);
    for (final (position, weight) in weights.indexed) {
      roll -= weight;
      if (roll <= 0) {
        final index = candidates[position];
        _heard.add(tracks[index].key);
        return index;
      }
    }
    final last = candidates.last;
    _heard.add(tracks[last].key);
    return last;
  }
}
