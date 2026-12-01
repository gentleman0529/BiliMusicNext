import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'bili_client.dart';
import 'music_library.dart';
import 'music_panels.dart';
import 'music_player.dart';
import 'track.dart';

const _recentlyPlayed = '最近播放';
const wideLayoutWidth = 600.0;

enum MusicPalette {
  coral('珊瑚红', Color(0xffd45e53)),
  sky('天蓝', Color(0xff247cbc)),
  teal('松石绿', Color(0xff008675)),
  lavender('薰衣草紫', Color(0xff795bbd)),
  amber('琥珀金', Color(0xffaa6e12));

  const MusicPalette(this.label, this.seed);
  final String label;
  final Color seed;
}

class AppModel extends ChangeNotifier {
  AppModel(this.player, this.library, this.api);
  final MusicPlayer player;
  final MusicLibrary library;
  final BiliClient api;
  MusicPalette _palette = MusicPalette.coral;
  ThemeMode _themeMode = ThemeMode.dark;
  MusicPalette get palette => _palette;
  ThemeMode get themeMode => _themeMode;
  SharedPreferencesAsync get preferences => library.preferences;

  Future<void> restore() async {
    final paletteName = await preferences.getString('theme_palette');
    _palette =
        MusicPalette.values
            .where((item) => item.name == paletteName)
            .firstOrNull ??
        MusicPalette.coral;
    _themeMode = await preferences.getBool('theme_dark') == false
        ? ThemeMode.light
        : ThemeMode.dark;
  }

  Future<void> changePalette(MusicPalette value) async {
    if (_palette == value) return;
    _palette = value;
    notifyListeners();
    await preferences.setString('theme_palette', value.name);
  }

  Future<void> changeBrightness(bool dark) async {
    final mode = dark ? ThemeMode.dark : ThemeMode.light;
    if (_themeMode == mode) return;
    _themeMode = mode;
    notifyListeners();
    await preferences.setBool('theme_dark', dark);
  }

  Future<void> storeSession(String cookie) async {
    if (cookie.isEmpty) {
      await preferences.remove('bili_session');
    } else {
      await preferences.setString('bili_session', cookie);
    }
    api.sessionCookie = cookie;
    notifyListeners();
  }
}

void message(BuildContext context, String text) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

String timeLabel(int seconds) {
  final remainder = (seconds % 60).toString().padLeft(2, '0');
  return '${seconds ~/ 60}:$remainder';
}

Future<void> openTrack(
  BuildContext context,
  AppModel model,
  Track track,
) async {
  if (model.player.now?.matches(track) != true) {
    unawaited(model.player.playTrack(track));
  }
  await Navigator.of(context)
      .push<void>(MaterialPageRoute(builder: (_) => NowPlaying(model: model)));
}

Future<String?> textPrompt(
  BuildContext context,
  String title,
  String label, {
  String initial = '',
}) async {
  final result = await showDialog<String>(
    context: context,
    builder: (dialogContext) => _TextDialog(title, label, initial),
  );
  if (result == null || result.trim().isEmpty) return null;
  return result.trim();
}

class _TextDialog extends StatefulWidget {
  const _TextDialog(this.title, this.label, this.initial);
  final String title;
  final String label;
  final String initial;
  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  late final controller = TextEditingController(text: widget.initial);
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      controller: controller,
      autofocus: true,
      decoration: InputDecoration(labelText: widget.label),
      onSubmitted: (value) => Navigator.pop(context, value),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, controller.text),
        child: const Text('确定'),
      ),
    ],
  );
}

class MusicHome extends StatefulWidget {
  const MusicHome({super.key, required this.model});
  final AppModel model;
  @override
  State<MusicHome> createState() => _MusicHomeState();
}

class _MusicHomeState extends State<MusicHome> {
  int selected = 0;
  AppModel get model => widget.model;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= wideLayoutWidth;
    const destinations = [
      NavigationDestination(
        icon: Icon(Icons.library_music_outlined),
        selectedIcon: Icon(Icons.library_music_rounded),
        label: '音乐库',
      ),
      NavigationDestination(icon: Icon(Icons.search_rounded), label: '搜索'),
      NavigationDestination(
        icon: Icon(Icons.settings_outlined),
        selectedIcon: Icon(Icons.settings_rounded),
        label: '设置',
      ),
    ];
    void select(int index) => setState(() => selected = index);

    return Scaffold(
      appBar: AppBar(
        title: Text(destinations[selected].label),
        actions: [
          if (selected == 0)
            IconButton(
              tooltip: '新建歌单',
              icon: const Icon(Icons.playlist_add_rounded),
              onPressed: () async {
                final name = await textPrompt(context, '新建歌单', '歌单名称');
                if (name != null) await model.library.addPlaylist(name);
              },
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: Row(
          children: [
            if (wide)
              NavigationRail(
                selectedIndex: selected,
                onDestinationSelected: select,
                labelType: NavigationRailLabelType.all,
                scrollable: true,
                destinations: [
                  for (final destination in destinations)
                    NavigationRailDestination(
                      icon: destination.icon,
                      selectedIcon: destination.selectedIcon,
                      label: Text(destination.label),
                    ),
                ],
              ),
            Expanded(
              key: const ValueKey('music-tabs'),
              child: IndexedStack(
                index: selected,
                children: [
                  LibraryScreen(model: model, onSearch: () => select(1)),
                  TrackSearch(model: model),
                  SettingsScreen(model: model),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SafeArea(
            top: false,
            bottom: wide,
            child: MiniPlayer(model: model),
          ),
          if (!wide)
            NavigationBar(
              selectedIndex: selected,
              onDestinationSelected: select,
              destinations: destinations,
            ),
        ],
      ),
    );
  }
}

class LibraryScreen extends StatelessWidget {
  const LibraryScreen({super.key, required this.model, required this.onSearch});
  final AppModel model;
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model.library,
    builder: (context, _) {
      final library = model.library;
      final data = library.data;
      final colors = Theme.of(context).colorScheme;
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          if (library.loadError != null)
            ListTile(
              leading: const Icon(Icons.error_outline),
              title: Text(library.loadError!),
            ),
          if (data.history.isNotEmpty)
            Card.filled(
              color: colors.secondaryContainer,
              margin: const EdgeInsets.only(bottom: 16),
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                contentPadding: const EdgeInsets.all(12),
                leading: Cover(track: data.history.first, size: 60),
                title: const Text(_recentlyPlayed),
                subtitle: Text(
                  data.history.first.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: IconButton.filled(
                  tooltip: '继续播放',
                  onPressed: () => model.player.playTrack(data.history.first),
                  icon: const Icon(Icons.play_arrow_rounded),
                ),
                onTap: () => openTrack(context, model, data.history.first),
              ),
            ),
          Card(
            margin: EdgeInsets.zero,
            elevation: 0,
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                _entry(
                  context,
                  '我喜欢的音乐',
                  '${data.favorites.length} 首歌曲',
                  Icons.favorite_border_rounded,
                  LibraryList.favorites,
                ),
                _entry(
                  context,
                  _recentlyPlayed,
                  '${data.history.length} 首歌曲',
                  Icons.history_rounded,
                  LibraryList.history,
                ),
                _entry(
                  context,
                  '离线缓存',
                  '${library.cached.length} 首歌曲',
                  Icons.download_outlined,
                  LibraryList.downloads,
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: Text(
                  '歌单',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              TextButton.icon(
                onPressed: () async {
                  final result = await textPrompt(
                    context,
                    '导入 B 站收藏夹',
                    '收藏夹链接或 fid',
                  );
                  if (result == null || !context.mounted) return;
                  final uri = Uri.tryParse(result);
                  final id = uri?.queryParameters['fid'] ?? result;
                  if (int.tryParse(id) == null) {
                    message(context, '未找到收藏夹编号');
                    return;
                  }
                  message(context, '正在导入收藏夹');
                  try {
                    final tracks = await model.api.favoriteFolder(id);
                    if (tracks.isEmpty) {
                      if (context.mounted) message(context, '收藏夹里没有可导入的投稿');
                    } else {
                      await model.library.addPlaylist(
                        'B 站收藏夹 $id',
                        tracks: tracks,
                      );
                      if (context.mounted) {
                        message(context, '已导入 ${tracks.length} 首');
                      }
                    }
                  } catch (error) {
                    if (context.mounted) message(context, error.toString());
                  }
                },
                icon: const Icon(Icons.playlist_add),
                label: const Text('导入收藏夹'),
              ),
            ],
          ),
          if (data.playlists.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('还没有歌单'),
                  TextButton(
                    onPressed: onSearch,
                    child: const Text('搜索 B 站音乐'),
                  ),
                ],
              ),
            ),
          for (final playlist in data.playlists)
            ListTile(
              leading: const Icon(Icons.queue_music_rounded),
              title: Text(playlist.name),
              subtitle: Text('${playlist.tracks.length} 首歌曲'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => LibraryTracks(
                    model: model,
                    list: LibraryList.named,
                    id: playlist.id,
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );

  Widget _entry(
    BuildContext context,
    String label,
    String subtitle,
    IconData icon,
    LibraryList list,
  ) => ListTile(
    leading: Icon(icon),
    title: Text(label),
    subtitle: Text(subtitle),
    trailing: const Icon(Icons.chevron_right_rounded),
    onTap: () => Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => LibraryTracks(model: model, list: list),
      ),
    ),
  );
}

enum LibraryList { favorites, history, downloads, named }

class LibraryTracks extends StatefulWidget {
  const LibraryTracks({
    super.key,
    required this.model,
    required this.list,
    this.id,
  });
  final AppModel model;
  final LibraryList list;
  final String? id;
  @override
  State<LibraryTracks> createState() => _LibraryTracksState();
}

class _LibraryTracksState extends State<LibraryTracks> {
  final selected = <String>{};
  bool selection = false;
  AppModel get model => widget.model;

  @override
  Widget build(BuildContext context) {
    final library = model.library;
    return ListenableBuilder(
      listenable: Listenable.merge([library, model.player.changed]),
      builder: (context, _) {
        final data = library.data;
        final playlist = data.playlists
            .where((entry) => entry.id == widget.id)
            .firstOrNull;
        final (title, tracks) = switch (widget.list) {
          LibraryList.favorites => ('我喜欢的音乐', data.favorites),
          LibraryList.history => (_recentlyPlayed, data.history),
          LibraryList.downloads => (
            '离线缓存',
            library.cached.map((entry) => entry.track).toList(),
          ),
          LibraryList.named => (
            playlist?.name ?? '歌单',
            playlist?.tracks ?? <Track>[],
          ),
        };
        return Scaffold(
          appBar: AppBar(
            title: Text(selection ? '已选 ${selected.length} 首' : title),
            leading: selection
                ? IconButton(
                    tooltip: '退出多选',
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(() {
                      selection = false;
                      selected.clear();
                    }),
                  )
                : null,
            actions: selection
                ? [
                    IconButton(
                      tooltip: '全选',
                      onPressed: () => setState(() {
                        if (selected.length == tracks.length) {
                          selected.clear();
                        } else {
                          selected.addAll(tracks.map((track) => track.key));
                        }
                      }),
                      icon: const Icon(Icons.select_all_rounded),
                    ),
                    IconButton(
                      tooltip: '加入歌单',
                      onPressed: selected.isEmpty
                          ? null
                          : () => addTracksToPlaylist(
                              context,
                              model,
                              tracks
                                  .where(
                                    (track) => selected.contains(track.key),
                                  )
                                  .toList(),
                              ignoreId: playlist?.id,
                            ),
                      icon: const Icon(Icons.playlist_add_rounded),
                    ),
                    IconButton(
                      tooltip: '缓存所选',
                      onPressed: selected.isEmpty
                          ? null
                          : () async {
                              final requested = tracks.where(
                                (track) => selected.contains(track.key),
                              );
                              var count = 0;
                              for (final track in requested) {
                                if (library.localFile(track) != null) continue;
                                try {
                                  await model.player.download(track);
                                  count++;
                                } catch (error) {
                                  if (context.mounted) {
                                    message(
                                      context,
                                      '已缓存 $count 首，随后失败：$error',
                                    );
                                  }
                                  return;
                                }
                              }
                              if (context.mounted) {
                                message(context, '已缓存 $count 首');
                              }
                            },
                      icon: const Icon(Icons.download_rounded),
                    ),
                    if (playlist != null ||
                        widget.list == LibraryList.favorites)
                      IconButton(
                        tooltip: '移除所选',
                        onPressed: selected.isEmpty
                            ? null
                            : () => _removeSelected(context, playlist),
                        icon: const Icon(Icons.remove_circle_outline_rounded),
                      ),
                  ]
                : [
                    if (playlist != null)
                      PopupMenuButton<String>(
                        tooltip: '歌单选项',
                        onSelected: (action) async {
                          if (action == 'edit') {
                            final name = await textPrompt(
                              context,
                              '重命名歌单',
                              '歌单名称',
                              initial: playlist.name,
                            );
                            if (name != null) {
                              await library.savePlaylist(
                                NamedPlaylist(
                                  playlist.id,
                                  name,
                                  playlist.tracks,
                                ),
                              );
                            }
                          } else if (action == 'order') {
                            await Navigator.of(context).push<void>(
                              MaterialPageRoute(
                                builder: (_) =>
                                    _ReorderPlaylist(model, playlist),
                              ),
                            );
                          } else {
                            final confirmed = await showDialog<bool>(
                              context: context,
                              builder: (dialog) => AlertDialog(
                                title: const Text('删除歌单'),
                                content: Text('删除「${playlist.name}」？'),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(dialog),
                                    child: const Text('取消'),
                                  ),
                                  FilledButton(
                                    onPressed: () =>
                                        Navigator.pop(dialog, true),
                                    child: const Text('删除'),
                                  ),
                                ],
                              ),
                            );
                            if (confirmed == true && context.mounted) {
                              await library.removePlaylist(playlist.id);
                              if (context.mounted) Navigator.pop(context);
                            }
                          }
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'edit', child: Text('重命名')),
                          PopupMenuItem(value: 'order', child: Text('调整顺序')),
                          PopupMenuItem(value: 'delete', child: Text('删除歌单')),
                        ],
                      ),
                  ],
          ),
          body: CustomScrollView(
            slivers: [
              if (!selection && tracks.isNotEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        FilledButton.icon(
                          onPressed: () => model.player.playList(tracks),
                          icon: const Icon(Icons.play_arrow_rounded),
                          label: const Text('播放全部'),
                        ),
                        OutlinedButton.icon(
                          icon: Icon(modeIcon(model.player.mode)),
                          onPressed: () => model.player.changeMode(
                            model.player.mode == PlayMode.shuffle
                                ? PlayMode.sequence
                                : PlayMode.shuffle,
                          ),
                          label: Text(model.player.mode.label),
                        ),
                      ],
                    ),
                  ),
                ),
              if (tracks.isEmpty)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(child: Text('还没有歌曲')),
                ),
              SliverList.builder(
                itemCount: tracks.length,
                itemBuilder: (context, index) {
                  final track = tracks[index];
                  void toggle() => setState(() {
                    selection = true;
                    if (!selected.remove(track.key)) selected.add(track.key);
                  });
                  final Future<void> Function()? remove = switch (widget.list) {
                    LibraryList.named when playlist != null =>
                      () => library.savePlaylist(
                        NamedPlaylist(
                          playlist.id,
                          playlist.name,
                          playlist.tracks
                              .where((item) => !track.matches(item))
                              .toList(),
                        ),
                      ),
                    LibraryList.downloads => () async {
                      final file = library.localFile(track);
                      if (file != null) await library.removeFile(file);
                    },
                    _ => null,
                  };
                  return SongRow(
                    track: track,
                    index: index,
                    selected: selection ? selected.contains(track.key) : null,
                    onPlay: selection
                        ? toggle
                        : () => model.player.playTrack(track),
                    onDetails: selection
                        ? toggle
                        : () => openTrack(context, model, track),
                    onLongPress: toggle,
                    onActions: () => showTrackActions(
                      context,
                      model,
                      track,
                      onRemove: remove,
                    ),
                  );
                },
              ),
            ],
          ),
          bottomNavigationBar: SafeArea(
            top: false,
            child: MiniPlayer(model: model),
          ),
        );
      },
    );
  }

  Future<void> _removeSelected(
    BuildContext context,
    NamedPlaylist? playlist,
  ) async {
    final keys = Set.of(selected);
    final accept = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('移除所选歌曲'),
        content: Text('移除已选的 ${keys.length} 首歌曲？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('移除'),
          ),
        ],
      ),
    );
    if (!mounted || accept != true) return;
    final library = model.library;
    if (playlist == null) {
      await library.update(
        favorites: library.data.favorites
            .where((item) => !keys.contains(item.key))
            .toList(),
      );
    } else {
      final latest = library.data.playlists
          .where((entry) => entry.id == playlist.id)
          .firstOrNull;
      if (latest == null) return;
      await library.savePlaylist(
        NamedPlaylist(
          latest.id,
          latest.name,
          latest.tracks.where((item) => !keys.contains(item.key)).toList(),
        ),
      );
    }
    if (mounted) {
      setState(() {
        selected.clear();
        selection = false;
      });
    }
  }
}

class _ReorderPlaylist extends StatefulWidget {
  const _ReorderPlaylist(this.model, this.playlist);
  final AppModel model;
  final NamedPlaylist playlist;
  @override
  State<_ReorderPlaylist> createState() => _ReorderPlaylistState();
}

class _ReorderPlaylistState extends State<_ReorderPlaylist> {
  late final tracks = List.of(widget.playlist.tracks);
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('调整顺序'),
      actions: [
        TextButton(
          onPressed: () async {
            await widget.model.library.savePlaylist(
              NamedPlaylist(widget.playlist.id, widget.playlist.name, tracks),
            );
            if (context.mounted) Navigator.pop(context);
          },
          child: const Text('保存'),
        ),
      ],
    ),
    body: ReorderableListView.builder(
      itemCount: tracks.length,
      onReorderItem: (from, to) =>
          setState(() => tracks.insert(to, tracks.removeAt(from))),
      itemBuilder: (context, index) {
        final track = tracks[index];
        return ListTile(
          key: ValueKey('${track.key}-$index'),
          title: Text(
            track.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(track.author),
          trailing: const Icon(Icons.drag_handle_rounded),
        );
      },
    ),
  );
}

class TrackSearch extends StatefulWidget {
  const TrackSearch({super.key, required this.model});
  final AppModel model;
  @override
  State<TrackSearch> createState() => _TrackSearchState();
}

class _TrackSearchState extends State<TrackSearch> {
  final text = TextEditingController();
  List<Track> results = [];
  bool loading = false;
  bool searched = false;
  String? error;
  int request = 0;

  Future<void> _search(String input) async {
    final query = input.trim();
    if (query.isEmpty) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final run = ++request;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final tracks = await widget.model.api.search(query);
      if (!mounted || request != run) return;
      setState(() {
        results = tracks;
        loading = false;
        searched = true;
      });
    } catch (failure) {
      if (!mounted || request != run) return;
      setState(() {
        error = failure.toString();
        loading = false;
      });
    }
  }

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        child: SearchBar(
          hintText: '搜索歌曲、UP 主、BV / AV 号',
          controller: text,
          onSubmitted: _search,
          leading: IconButton(
            tooltip: '搜索',
            onPressed: () => _search(text.text),
            icon: const Icon(Icons.search_rounded),
          ),
          trailing: [
            IconButton(
              tooltip: '清空输入',
              onPressed: text.clear,
              icon: const Icon(Icons.clear_rounded),
            ),
          ],
        ),
      ),
      if (loading) const LinearProgressIndicator(),
      Expanded(
        child: error != null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(error!, textAlign: TextAlign.center),
                      TextButton(
                        onPressed: () => _search(text.text),
                        child: const Text('重试'),
                      ),
                    ],
                  ),
                ),
              )
            : results.isEmpty
            ? Center(child: Text(searched ? '没有找到歌曲' : '输入关键词或 B 站投稿编号'))
            : ListView.builder(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.only(bottom: 12),
                itemCount: results.length,
                itemBuilder: (context, index) => SongRow(
                  track: results[index],
                  index: index,
                  onActions: () =>
                      showTrackActions(context, widget.model, results[index]),
                  onPlay: () => widget.model.player.playTrack(results[index]),
                  onDetails: () =>
                      openTrack(context, widget.model, results[index]),
                ),
              ),
      ),
    ],
  );
}

IconData modeIcon(PlayMode mode) => switch (mode) {
  PlayMode.sequence => Icons.repeat_rounded,
  PlayMode.shuffle => Icons.shuffle_rounded,
  PlayMode.repeat => Icons.repeat_one_rounded,
};

class Cover extends StatelessWidget {
  const Cover({
    super.key,
    required this.track,
    this.size = 48,
    this.radius = 12,
  });
  final Track? track;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme;
    final url = track?.cover ?? '';
    final placeholder = ColoredBox(
      color: color.surfaceContainerHighest,
      child: Center(
        child: Icon(
          Icons.music_note_rounded,
          color: color.onSurfaceVariant,
          size: size * .42,
        ),
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox.square(
        dimension: size,
        child: url.isEmpty
            ? placeholder
            : Image.network(
                url,
                headers: const {'Referer': BiliClient.referer},
                fit: BoxFit.cover,
                cacheWidth: (size * MediaQuery.devicePixelRatioOf(context))
                    .round(),
                errorBuilder: (_, _, _) => placeholder,
                frameBuilder: (_, child, frame, synchronous) =>
                    synchronous || frame != null ? child : placeholder,
              ),
      ),
    );
  }
}

class SongRow extends StatelessWidget {
  const SongRow({
    super.key,
    required this.track,
    required this.index,
    required this.onPlay,
    required this.onDetails,
    required this.onActions,
    this.selected,
    this.onLongPress,
  });
  final Track track;
  final int index;
  final VoidCallback onPlay;
  final VoidCallback onDetails;
  final VoidCallback onActions;
  final VoidCallback? onLongPress;
  final bool? selected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: selected == true ? colors.secondaryContainer : Colors.transparent,
      child: Row(
        children: [
          Semantics(
            button: true,
            label: selected == null ? '播放 ${track.title}' : '选择 ${track.title}',
            child: InkWell(
              onTap: onPlay,
              onLongPress: onLongPress,
              child: SizedBox(
                width: 48,
                height: 64,
                child: Center(
                  child: selected == null
                      ? Text(
                          '${index + 1}',
                          style: TextStyle(color: colors.onSurfaceVariant),
                        )
                      : Icon(
                          selected!
                              ? Icons.check_circle
                              : Icons.radio_button_unchecked,
                        ),
                ),
              ),
            ),
          ),
          Expanded(
            child: InkWell(
              onTap: onDetails,
              onLongPress: onLongPress ?? onActions,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                child: Row(
                  children: [
                    Cover(track: track),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          if (track.author.isNotEmpty)
                            Text(
                              track.author,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: colors.onSurfaceVariant),
                            ),
                        ],
                      ),
                    ),
                    if (track.seconds > 0)
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: Text(
                          timeLabel(track.seconds),
                          style: Theme.of(context).textTheme.labelMedium,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (selected == null)
            IconButton(
              onPressed: onActions,
              icon: const Icon(Icons.more_vert_rounded),
              tooltip: '歌曲选项',
            ),
        ],
      ),
    );
  }
}

class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key, required this.model});
  final AppModel model;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model.player.changed,
    builder: (context, _) {
      final player = model.player;
      final track = player.now;
      if (track == null) return const SizedBox.shrink();
      return Material(
        color: Theme.of(context).colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: () => openTrack(context, model, track),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 0, 8),
                  child: Row(
                    children: [
                      Cover(track: track, size: 42),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              track.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                            if (track.author.isNotEmpty)
                              Text(
                                track.author,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.labelMedium,
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: '上一首',
              onPressed: player.skipToPrevious,
              icon: const Icon(Icons.skip_previous_rounded),
            ),
            IconButton(
              tooltip: player.playing ? '暂停' : '播放',
              onPressed: player.toggle,
              icon: Icon(
                player.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              ),
            ),
            IconButton(
              tooltip: '下一首',
              onPressed: player.skipToNext,
              icon: const Icon(Icons.skip_next_rounded),
            ),
            const SizedBox(width: 4),
          ],
        ),
      );
    },
  );
}

Future<void> launchOriginal(Track track) async {
  final video = track.video;
  if (video.isEmpty) return;
  await launchUrl(
    Uri.https('www.bilibili.com', '/video/$video'),
    mode: LaunchMode.externalApplication,
  );
}
