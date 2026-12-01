import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'bili_client.dart';
import 'music_library.dart';
import 'music_player.dart';
import 'music_screens.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  final preferences = SharedPreferencesAsync();
  final library = MusicLibrary(preferences);
  await library.initialize();
  final api = BiliClient()
    ..sessionCookie = await preferences.getString('bili_session') ?? '';
  final player = await AudioService.init<MusicPlayer>(
    builder: () => MusicPlayer(api: api, library: library),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'app.gentleman.bili_music_next.playback',
      androidNotificationChannelName: '音乐播放',
      androidStopForegroundOnPause: false,
      androidNotificationIcon: 'drawable/ic_music_mark',
    ),
  );
  await player.initialize();
  final app = AppModel(player, library, api);
  await app.restore();
  runApp(MusicApp(model: app));
}

class MusicApp extends StatelessWidget {
  const MusicApp({super.key, required this.model});
  final AppModel model;

  ThemeData _theme(Brightness brightness) {
    final seed = model.coral
        ? const Color(0xffd45e53)
        : model.systemSeed(brightness) ?? const Color(0xff42668a);
    final scheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: brightness,
    );
    return ThemeData(useMaterial3: true, colorScheme: scheme);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) => MaterialApp(
      title: '哔哩 Music Next',
      debugShowCheckedModeBanner: false,
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      home: MusicHome(model: model),
    ),
  );
}
