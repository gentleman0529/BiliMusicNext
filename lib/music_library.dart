import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'track.dart';

class NamedPlaylist {
  const NamedPlaylist(this.id, this.name, this.tracks);
  final String id;
  final String name;
  final List<Track> tracks;

  Map<String, Object?> toJson() => {'id': id, 'name': name, 'tracks': tracks};
}

class LocalAudio {
  const LocalAudio(
    this.track,
    this.path,
    this.quality,
    this.bytes, {
    this.isDefaultPart = false,
  });
  factory LocalAudio.fromJson(Map<String, Object?> json) => LocalAudio(
    Track.fromJson(object(json['track'])),
    string(json['path']),
    number(json['quality']),
    number(json['bytes']),
    isDefaultPart: json['isDefaultPart'] == true,
  );

  final Track track;
  final String path;
  final int quality;
  final int bytes;
  final bool isDefaultPart;
  String? get availablePath => File(path).existsSync() ? path : null;
  Map<String, Object?> toJson() => {
    'track': track,
    'path': path,
    'quality': quality,
    'bytes': bytes,
    if (isDefaultPart) 'isDefaultPart': true,
  };
}

class LibraryData {
  const LibraryData({
    this.favorites = const [],
    this.history = const [],
    this.queue = const [],
    this.playlists = const [],
    this.playCounts = const {},
    this.lastPlayed = const {},
  });

  factory LibraryData.decode(String input) {
    final map = object(jsonDecode(input));
    if (map['format'] == 'android-music-library') {
      if (map['version'] != 1) throw const FormatException('备份版本不受支持');
      return LibraryData(
        favorites: _tracks(map['favorites']),
        history: _tracks(map['history']),
        queue: _tracks(map['queue']),
        playlists: [
          for (final row in array(map['playlists']).map(object))
            if (string(row['id']).isNotEmpty && string(row['name']).isNotEmpty)
              NamedPlaylist(
                string(row['id']),
                string(row['name']),
                _tracks(row['tracks']),
              ),
        ],
        playCounts: _counters(map['playCounts']),
        lastPlayed: _counters(map['lastPlayed']),
      );
    }
    if (![
      'favorites',
      'play_history',
      'current_queue',
      'user_playlists_enhanced',
    ].any(map.containsKey)) {
      throw const FormatException('无法识别此音乐备份');
    }
    final playlists = <NamedPlaylist>[];
    final entries = array(_unpack(map['user_playlists_enhanced'])).map(object);
    for (final info in entries) {
      final id = string(info['id']);
      final name = string(info['name']);
      if (name.isEmpty || id.isEmpty) continue;
      playlists.add(
        NamedPlaylist(id, name, _tracks(_unpack(map['playlist_songs_$id']))),
      );
    }
    return LibraryData(
      favorites: _tracks(_unpack(map['favorites'])),
      history: _tracks(_unpack(map['play_history'])),
      queue: _tracks(_unpack(map['current_queue'])),
      playlists: playlists,
    );
  }

  final List<Track> favorites;
  final List<Track> history;
  final List<Track> queue;
  final List<NamedPlaylist> playlists;
  final Map<String, int> playCounts;
  final Map<String, int> lastPlayed;

  String encode() => jsonEncode({
    'format': 'android-music-library',
    'version': 1,
    'favorites': favorites,
    'history': history,
    'queue': queue,
    'playlists': playlists,
    'playCounts': playCounts,
    'lastPlayed': lastPlayed,
  });

  static Object? _unpack(Object? raw) => raw is String ? jsonDecode(raw) : raw;
  static List<Track> _tracks(Object? value) =>
      array(value)
          .map((row) => Track.fromJson(object(row)))
          .where((track) => track.video.isNotEmpty && track.title.isNotEmpty)
          .toList();
  static Map<String, int> _counters(Object? value) =>
      object(value).map((key, count) => MapEntry(key, number(count)));
}

class MusicLibrary extends ChangeNotifier {
  MusicLibrary(this.preferences);
  final SharedPreferencesAsync preferences;
  static const _dataKey = 'music_library_v1';
  static const _cacheKey = 'music_cache_v1';

  LibraryData _data = const LibraryData();
  LibraryData get data => _data;
  List<LocalAudio> _cached = const [];
  List<LocalAudio> get cached => List.unmodifiable(_cached);
  Future<void> _pending = Future<void>.value();
  String? loadError;

  Future<void> initialize() async {
    final saved = await preferences.getString(_dataKey);
    final cache = await preferences.getString(_cacheKey);
    try {
      if (saved != null) _data = LibraryData.decode(saved);
      if (cache != null) {
        _cached = array(jsonDecode(cache))
            .map((row) => LocalAudio.fromJson(object(row)))
            .where((row) => row.availablePath != null)
            .toList();
      }
    } on FormatException catch (error) {
      loadError = error.message;
    }
  }

  Future<void> _write(Future<void> Function() task) {
    final next = _pending.then((_) => task());
    _pending = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  Future<void> update({
    List<Track>? favorites,
    List<Track>? history,
    List<Track>? queue,
    List<NamedPlaylist>? playlists,
    Map<String, int>? playCounts,
    Map<String, int>? lastPlayed,
  }) {
    _data = LibraryData(
      favorites: favorites ?? _data.favorites,
      history: history ?? _data.history,
      queue: queue ?? _data.queue,
      playlists: playlists ?? _data.playlists,
      playCounts: playCounts ?? _data.playCounts,
      lastPlayed: lastPlayed ?? _data.lastPlayed,
    );
    final encoded = _data.encode();
    final saved = _write(() => preferences.setString(_dataKey, encoded));
    notifyListeners();
    return saved;
  }

  bool isFavorite(Track track) => _data.favorites.any(track.matches);

  Future<void> toggleFavorite(Track track) {
    if (isFavorite(track)) {
      return update(
        favorites: _data.favorites
            .where((item) => !track.matches(item))
            .toList(),
      );
    }
    return update(favorites: [track, ..._data.favorites]);
  }

  Future<void> recordPlay(Track track, {List<Track>? queue}) => update(
    queue: queue,
    history: [
      track,
      ..._data.history.where((entry) => !track.matches(entry)).take(199),
    ],
    playCounts: {
      ..._data.playCounts,
      track.key: (_data.playCounts[track.key] ?? 0) + 1,
    },
    lastPlayed: {
      ..._data.lastPlayed,
      track.key: DateTime.now().millisecondsSinceEpoch,
    },
  );

  Future<void> addPlaylist(String name, {List<Track> tracks = const []}) =>
      update(
        playlists: [
          NamedPlaylist(
            DateTime.now().microsecondsSinceEpoch.toString(),
            name,
            tracks,
          ),
          ..._data.playlists,
        ],
      );

  Future<int> mergeRemotePlaylist(
    String id,
    String title,
    List<Track> tracks,
  ) async {
    final existing = _data.playlists.where((item) => item.id == id).firstOrNull;
    final seen =
        existing?.tracks.map((track) => track.video).toSet() ?? <String>{};
    final added = tracks.where((track) => seen.add(track.video)).toList();
    if (existing == null) {
      await update(
        playlists: [NamedPlaylist(id, title, added), ..._data.playlists],
      );
    } else if (added.isNotEmpty) {
      await savePlaylist(
        NamedPlaylist(id, existing.name, [...existing.tracks, ...added]),
      );
    }
    return added.length;
  }

  Future<void> savePlaylist(NamedPlaylist value) => update(
    playlists: [
      for (final item in _data.playlists) item.id == value.id ? value : item,
    ],
  );

  Future<void> removePlaylist(String id) => update(
    playlists: _data.playlists.where((item) => item.id != id).toList(),
  );

  LocalAudio? localFile(Track track) {
    for (final file in _cached) {
      final matchesDefault =
          track.part.isEmpty &&
          file.isDefaultPart &&
          file.track.video == track.video;
      if ((track.key == file.track.key || matchesDefault) &&
          file.availablePath != null) {
        return file;
      }
    }
    return null;
  }

  Future<void> storeFile(LocalAudio file) async {
    final previous = _cached
        .where((item) => item.track.key == file.track.key)
        .firstOrNull;
    final entry = previous?.isDefaultPart == true && !file.isDefaultPart
        ? LocalAudio(
            file.track,
            file.path,
            file.quality,
            file.bytes,
            isDefaultPart: true,
          )
        : file;
    _cached = [
      entry,
      ..._cached.where((item) => item.track.key != file.track.key),
    ];
    final encoded = jsonEncode(_cached);
    notifyListeners();
    await _write(() => preferences.setString(_cacheKey, encoded));
    if (previous != null &&
        previous.path != file.path &&
        previous.availablePath != null) {
      await File(previous.path).delete();
    }
  }

  Future<void> removeFile(LocalAudio file) async {
    _cached = _cached.where((item) => item.path != file.path).toList();
    final encoded = jsonEncode(_cached);
    notifyListeners();
    await _write(() => preferences.setString(_cacheKey, encoded));
    if (file.availablePath != null) await File(file.path).delete();
  }

  Future<void> import(LibraryData backup) => update(
    favorites: backup.favorites,
    history: backup.history,
    queue: backup.queue,
    playlists: backup.playlists,
    playCounts: backup.playCounts,
    lastPlayed: backup.lastPlayed,
  );
}
