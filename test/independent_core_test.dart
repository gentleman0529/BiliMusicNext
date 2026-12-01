import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:bili_music_next/bili_client.dart';
import 'package:bili_music_next/lyrics.dart';
import 'package:bili_music_next/music_library.dart';
import 'package:bili_music_next/music_screens.dart';
import 'package:bili_music_next/shuffle_cycle.dart';
import 'package:bili_music_next/track.dart';

const track = Track(
  video: 'BV17x411w7KC',
  part: '1700',
  aid: 170001,
  title: '第一首',
);

void main() {
  test('旧版导入保留收藏顺序及分 P，导出不携带账号凭据', () {
    final first = {
      'id': track.video,
      'cid': '1700',
      'title': '最近收藏',
      'artist': {'name': 'UP 主'},
    };
    final second = {'id': track.video, 'cid': '1701', 'title': '更早收藏'};
    final legacy = jsonEncode({
      'favorites': jsonEncode([first, second]),
      'current_queue': jsonEncode([second, first]),
      'play_history': jsonEncode([second]),
      'user_playlists_enhanced': jsonEncode([
        {'id': 'a', 'name': '歌单'},
      ]),
      'playlist_songs_a': jsonEncode([first, second]),
      'cookies': 'ignored credential',
    });
    final data = LibraryData.decode(legacy);
    expect(data.favorites.map((item) => item.title), ['最近收藏', '更早收藏']);
    expect(data.favorites.map((item) => item.part), ['1700', '1701']);
    expect(data.queue.map((item) => item.part), ['1701', '1700']);
    expect(data.history.single.part, '1701');
    expect(data.playlists.single.tracks.map((item) => item.part), [
      '1700',
      '1701',
    ]);
    final portable = data.encode();
    expect(portable, isNot(contains('ignored credential')));
    expect(LibraryData.decode(portable).favorites.first.author, 'UP 主');
    expect(() => LibraryData.decode('{}'), throwsFormatException);
  });

  test('随机一轮不重复，新轮首曲避开上一首', () {
    final mix = ShuffleCycle(random: Random(42));
    final tracks = List.generate(8, (i) => Track(video: 'v$i', title: '曲目 $i'));
    int next(int current) => mix.choose(
      tracks,
      current: current,
      counts: {},
      lastPlayed: {},
      now: DateTime(2026, 12, 1),
    );
    var last = -1;
    final round = <int>[];
    for (var i = 0; i < tracks.length; i++) {
      last = next(last);
      round.add(last);
    }
    expect(round.toSet().length, tracks.length);
    expect(next(last), isNot(last));
  });

  test('歌词支持多重时间标签、偏移和毫秒', () {
    final rows = TrackLyrics.parse('[offset:-200]\n[00:03.30][00:09.8]合唱');
    expect(rows.map((item) => item.start.inMilliseconds), [3100, 9600]);
    expect(rows.map((item) => item.text), ['合唱', '合唱']);
  });

  test('B 站 API 保留分 P 并按设置选音质', () async {
    final api = BiliClient(
      client: MockClient((request) async {
        final json = switch (request.url.path) {
          '/x/web-interface/view' => {
            'bvid': track.video,
            'aid': track.aid,
            'title': '多 P 投稿',
            'owner': {'name': 'UP'},
            'pages': [
              {'cid': 1700, 'part': '第一段', 'duration': 50},
              {'cid': 1701, 'part': '第二段', 'duration': 60},
            ],
          },
          '/x/player/playurl' => {
            'dash': {
              'audio': [
                {'id': 30280, 'baseUrl': 'https://audio.test/high'},
                {'id': 30232, 'baseUrl': 'https://audio.test/standard'},
              ],
            },
          },
          _ => throw StateError(request.url.toString()),
        };
        return http.Response.bytes(
          utf8.encode(jsonEncode({'code': 0, 'data': json})),
          200,
        );
      }),
    );
    final pages = await api.search(track.video);
    expect(pages.map((section) => section.part), ['1700', '1701']);
    final audio = await api.audio(pages.last, quality: 30232);
    expect(audio, (Uri.parse('https://audio.test/standard'), 30232));
  });

  testWidgets('Material 歌曲行分开播放和详情触发区', (tester) async {
    final events = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SongRow(
            track: track,
            index: 0,
            onActions: () => events.add('actions'),
            onPlay: () => events.add('play'),
            onDetails: () => events.add('detail'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('1'));
    await tester.tap(find.text('第一首'));
    expect(events, ['play', 'detail']);
  });
}
