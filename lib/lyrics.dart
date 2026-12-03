import 'dart:convert';

import 'package:http/http.dart' as http;

import 'bili_client.dart';
import 'track.dart';

class LyricLine {
  const LyricLine(this.start, this.text);
  final Duration start;
  final String text;
}

class TrackLyrics {
  const TrackLyrics(this.timed, this.plain, {this.source = ''});
  final List<LyricLine> timed;
  final String plain;
  final String source;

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

  static Future<TrackLyrics> fetch(
    Track track,
    BiliClient bili, {
    http.Client? client,
  }) async {
    try {
      final subtitles = await bili.subtitles(track);
      final lines = <LyricLine>[];
      for (final row in subtitles) {
        final start = double.tryParse(string(row['from']));
        final text = string(row['content']).trim();
        if (start == null || !start.isFinite || start < 0 || text.isEmpty) {
          continue;
        }
        lines.add(
          LyricLine(Duration(milliseconds: (start * 1000).round()), text),
        );
      }
      if (lines.isNotEmpty) {
        lines.sort((a, b) => a.start.compareTo(b.start));
        return TrackLyrics(lines, '', source: 'B 站投稿字幕');
      }
    } on Exception {
      // A missing or unavailable subtitle does not prevent the lyrics lookup.
    }
    final title = track.title.trim().replaceFirst(
      RegExp(r'^《[^》]+》[^|｜]*EP\s*[|｜]\s*', caseSensitive: false),
      '',
    );
    if (title.isEmpty) return const TrackLyrics([], '');
    final endpoint = Uri.https('lrclib.net', '/api/search', {
      'track_name': title,
    });
    final lyricsClient = client ?? http.Client();
    final http.Response response;
    try {
      response = await lyricsClient
          .get(
            endpoint,
            headers: {'User-Agent': 'BiliMusicNext/0.1 (Android music player)'},
          )
          .timeout(const Duration(seconds: 12));
    } finally {
      if (client == null) lyricsClient.close();
    }
    if (response.statusCode != 200) throw const FormatException('歌词服务暂不可用');
    String normalize(String value) =>
        value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    final titleKey = normalize(title);
    final author = normalize(track.author);
    final alternatives = array(jsonDecode(utf8.decode(response.bodyBytes)))
        .map(object);
    final candidates =
        <
          ({
            TrackLyrics lyrics,
            String artist,
            bool exactArtist,
            double difference,
          })
        >[];
    for (final row in alternatives) {
      if (normalize(string(row['trackName'])) != titleKey) continue;
      final artist = normalize(string(row['artistName']));
      final exactArtist = author.isNotEmpty && author == artist;
      final seconds = double.tryParse(string(row['duration'])) ?? 0;
      final difference = seconds > 0 && track.seconds > 0
          ? (track.seconds - seconds).abs()
          : double.infinity;
      if (difference > (exactArtist ? 12 : 5) &&
          !(exactArtist && difference == double.infinity)) {
        continue;
      }
      final timed = parse(string(row['syncedLyrics']));
      final plain = string(row['plainLyrics']).trim();
      if (timed.isEmpty && plain.isEmpty) continue;
      candidates.add((
        lyrics: TrackLyrics(timed, plain, source: 'LRCLIB'),
        artist: artist,
        exactArtist: exactArtist,
        difference: difference,
      ));
    }
    if (candidates.any((candidate) => candidate.exactArtist)) {
      candidates.removeWhere((candidate) => !candidate.exactArtist);
    } else if (candidates.map((candidate) => candidate.artist).toSet().length >
        1) {
      return const TrackLyrics([], '');
    }
    candidates.sort((a, b) {
      final byDuration = a.difference.compareTo(b.difference);
      if (byDuration != 0) return byDuration;
      return (a.lyrics.timed.isEmpty ? 1 : 0).compareTo(
        b.lyrics.timed.isEmpty ? 1 : 0,
      );
    });
    return candidates.firstOrNull?.lyrics ?? const TrackLyrics([], '');
  }
}
