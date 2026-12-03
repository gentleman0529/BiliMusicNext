import 'package:flutter/material.dart';

import 'bili_client.dart';
import 'music_panels.dart';
import 'music_screens.dart';
import 'track.dart';

class BiliSyncScreen extends StatefulWidget {
  const BiliSyncScreen({super.key, required this.model});
  final AppModel model;

  @override
  State<BiliSyncScreen> createState() => _BiliSyncScreenState();
}

class _BiliSyncScreenState extends State<BiliSyncScreen> {
  AppModel get model => widget.model;
  late Future<BiliFavoriteCatalog> catalog = model.api.favoriteCatalog();
  bool busy = false;

  Future<void> _signIn() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => BiliLoginScreen(model: model, closeAfterLogin: true),
      ),
    );
    if (mounted) _reload();
  }

  void _reload() => setState(() => catalog = model.api.favoriteCatalog());

  bool _linked(BiliFavoriteCatalog account, BiliFavoriteFolder folder) => model
      .library
      .data
      .playlists
      .any((playlist) => playlist.id == folder.playlistId(account.accountId));

  Future<void> _sync(
    BiliFavoriteCatalog account,
    List<BiliFavoriteFolder> folders,
  ) async {
    if (busy || folders.isEmpty) return;
    final model = widget.model;
    setState(() => busy = true);
    final session = model.api.sessionCookie;
    try {
      final profile = await model.api.account();
      if (profile['isLogin'] != true ||
          string(profile['mid']) != account.accountId ||
          session != model.api.sessionCookie) {
        throw const BiliLoginRequired();
      }
      var completed = 0;
      var added = 0;
      final failed = <String>[];
      for (final folder in folders) {
        if (session != model.api.sessionCookie) throw const BiliLoginRequired();
        try {
          final tracks = await model.api.favoriteFolder(folder.id);
          if (session != model.api.sessionCookie) {
            throw const BiliLoginRequired();
          }
          added += await model.library.mergeRemotePlaylist(
            folder.playlistId(account.accountId),
            folder.title,
            tracks,
          );
          completed++;
        } on BiliLoginRequired {
          rethrow;
        } on Exception catch (failure) {
          failed.add('${folder.title}（$failure）');
        }
      }
      if (!mounted) return;
      if (failed.isEmpty) {
        message(context, '已同步 $completed 个收藏夹，新增 $added 首');
      } else {
        await showDialog<void>(
          context: context,
          builder: (dialog) => AlertDialog(
            title: Text('已同步 $completed 个收藏夹，新增 $added 首'),
            content: SingleChildScrollView(child: Text(failed.join('\n'))),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: const Text('关闭'),
              ),
            ],
          ),
        );
      }
    } on BiliLoginRequired {
      if (mounted) _reload();
    } catch (failure) {
      if (mounted) message(context, failure.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _importLink() async {
    final result = await textPrompt(context, '按链接导入', 'B 站收藏夹链接或 fid');
    if (result == null || !mounted || busy) return;
    final uri = Uri.tryParse(result);
    final id =
        uri?.queryParameters['fid'] ??
        uri?.queryParameters['media_id'] ??
        result;
    if (number(id) <= 0) {
      message(context, '未找到收藏夹编号');
      return;
    }
    setState(() => busy = true);
    try {
      final tracks = await model.api.favoriteFolder(id);
      if (!mounted) return;
      if (tracks.isEmpty) {
        message(context, '收藏夹里没有可导入的投稿');
        return;
      }
      await model.library.addPlaylist('B 站收藏夹 $id', tracks: tracks);
      if (mounted) message(context, '已导入 ${tracks.length} 首');
    } catch (failure) {
      if (mounted) message(context, failure.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('B 站同步'),
      actions: [
        IconButton(
          tooltip: '刷新收藏夹',
          onPressed: busy ? null : _reload,
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
    ),
    body: SafeArea(
      top: false,
      child: Column(
        children: [
          if (busy) const LinearProgressIndicator(),
          Expanded(
            child: FutureBuilder<BiliFavoriteCatalog>(
              future: catalog,
              builder: (context, result) {
                if (result.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (result.error is BiliLoginRequired) {
                  return Padding(
                    padding: const EdgeInsets.all(24),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.account_circle_outlined, size: 44),
                          const SizedBox(height: 12),
                          const Text('登录后可导入并同步 B 站账号的收藏夹'),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: busy ? null : _signIn,
                            child: const Text('登录 B 站'),
                          ),
                          TextButton(
                            onPressed: busy ? null : _importLink,
                            child: const Text('按链接导入'),
                          ),
                        ],
                      ),
                    ),
                  );
                }
                if (result.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            result.error.toString(),
                            textAlign: TextAlign.center,
                          ),
                          TextButton(
                            onPressed: _reload,
                            child: const Text('重试'),
                          ),
                          TextButton(
                            onPressed: busy ? null : _importLink,
                            child: const Text('按链接导入'),
                          ),
                        ],
                      ),
                    ),
                  );
                }
                if (!result.hasData) return const SizedBox.shrink();
                final account = result.requireData;
                return ListenableBuilder(
                  listenable: model.library,
                  builder: (context, _) {
                    final imported = account.folders
                        .where((folder) => _linked(account, folder))
                        .toList();
                    return ListView(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(8, 4, 8, 10),
                          child: Wrap(
                            spacing: 10,
                            runSpacing: 8,
                            children: [
                              FilledButton.tonalIcon(
                                onPressed: busy || imported.isEmpty
                                    ? null
                                    : () => _sync(account, imported),
                                icon: const Icon(Icons.sync_rounded),
                                label: const Text('同步已导入'),
                              ),
                              TextButton.icon(
                                onPressed: busy ? null : _importLink,
                                icon: const Icon(Icons.link),
                                label: const Text('按链接导入'),
                              ),
                            ],
                          ),
                        ),
                        if (account.followedError != null)
                          ListTile(
                            leading: const Icon(Icons.info_outline),
                            title: Text(account.followedError!),
                          ),
                        if (account.folders.isEmpty)
                          const ListTile(title: Text('这个账号还没有可导入的收藏夹')),
                        for (final folder in account.folders)
                          ListTile(
                            leading: Icon(
                              folder.followed
                                  ? Icons.bookmarks_outlined
                                  : Icons.folder_outlined,
                            ),
                            title: Text(
                              folder.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              '${folder.followed ? '已收藏' : '我创建'} · ${folder.count} 项'
                              '${_linked(account, folder) ? ' · 已导入' : ''}',
                            ),
                            trailing: TextButton(
                              onPressed: busy
                                  ? null
                                  : () => _sync(account, [folder]),
                              child: Text(
                                _linked(account, folder) ? '同步' : '导入',
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    ),
  );
}
