import 'dart:io';

import 'package:bili_music_next/bili_client.dart';
import 'package:http/http.dart' as http;

Future<void> main() async {
  final api = BiliClient();
  final sections = await api.pages('BV17x411w7KC');
  stdout.writeln('Video lookup: ${sections.length} parts');
  final source = await api.audio(sections.first, quality: 30280);
  stdout.writeln(
    'Audio lookup: HTTPS=${source.$1.scheme == 'https'}, quality=${source.$2}',
  );
  final client = http.Client();
  try {
    final audio = await client
        .send(
          http.Request('GET', source.$1)
            ..headers.addAll({...api.audioHeaders, 'Range': 'bytes=0-2047'}),
        )
        .timeout(const Duration(seconds: 12));
    if (audio.statusCode != 206 && audio.statusCode != 200) {
      throw StateError('Audio CDN returned ${audio.statusCode}');
    }
    final chunk = await audio.stream.first.timeout(const Duration(seconds: 12));
    if (chunk.isEmpty) throw StateError('Empty audio response');
    stdout.writeln('Audio CDN: HTTP ${audio.statusCode}, audio bytes received');
  } finally {
    client.close();
  }
  final comments = await api.comments(sections.first);
  stdout.writeln(
    'Comments: ${comments.rows.length} entries, next=${comments.next.isNotEmpty}',
  );
  final search = await api.search('周杰伦');
  stdout.writeln('Keyword search: ${search.length} entries');
  if (search.isEmpty || comments.rows.isEmpty || source.$1.scheme != 'https') {
    throw StateError('Public Bilibili endpoints returned incomplete results');
  }
}
