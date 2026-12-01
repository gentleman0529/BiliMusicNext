import 'dart:convert';

import 'package:http/http.dart' as http;

import 'track.dart';

class LyricLine {
  const LyricLine(this.start, this.text);
  final Duration start;
  final String text;
}

class TrackLyrics {
  const TrackLyrics(this.timed, this.plain);
  final List<LyricLine> timed;
  final String plain;

  static List<LyricLine> parse(String value) {
    final tag = RegExp(r'\[(\d+):(\d{2})(?:[.:](\d{1,3}))?\]');
    final offset = RegExp(r'\[offset:([+-]?\d+)\]').firstMatch(value);
    final delay = int.tryParse(offset?.group(1) ?? '') ?? 0;
    final lines = <LyricLine>[];
    for (final row in const LineSplitter().convert(value)) {
      final tags = tag.allMatches(row).toList();
      if (tags.isEmpty) continue;
      final content = row.substring(tags.last.end).trim();
      for (final value in tags) {
        final base = (int.parse(value[1]!) * 60 + int.parse(value[2]!)) * 1000;
        final fraction = int.parse((value[3] ?? '').padRight(3, '0'));
        lines.add(
          LyricLine(
            Duration(
              milliseconds: (base + fraction + delay).clamp(0, 86400000),
            ),
            content,
          ),
        );
      }
    }
    return lines..sort((a, b) => a.start.compareTo(b.start));
  }

  static Future<TrackLyrics> fetch(Track track) async {
    final query = {
      'track_name': track.title,
      if (track.author.isNotEmpty) 'artist_name': track.author,
    };
    final endpoint = Uri.https('lrclib.net', '/api/search', query);
    final response = await http
        .get(
          endpoint,
          headers: {'User-Agent': 'BiliMusicNext/0.1 (Android music player)'},
        )
        .timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) throw const FormatException('歌词服务暂不可用');
    final title = track.title.trim().toLowerCase();
    final alternatives = array(jsonDecode(utf8.decode(response.bodyBytes)))
        .map(object);
    final matches = alternatives.where((row) {
      if (string(row['trackName']).trim().toLowerCase() != title) return false;
      final seconds = (row['duration'] as num?)?.round() ?? 0;
      return seconds == 0 ||
          track.seconds == 0 ||
          (track.seconds - seconds).abs() <= 12;
    });
    final best = matches.firstOrNull ?? const <String, Object?>{};
    return TrackLyrics(
      parse(string(best['syncedLyrics'])),
      string(best['plainLyrics']),
    );
  }
}
