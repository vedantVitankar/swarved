import 'dart:async';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'root_shell.dart';
import 'screens/welcome/welcome_gate.dart';
import 'services/library_service.dart';
import 'models/genre.dart';
import 'services/autoplay_service.dart';
import 'services/blocked_songs_service.dart';
import 'services/daily_mix_service.dart';
import 'services/genre_service.dart';
import 'services/playlist_queue_follower.dart';
import 'services/playlist_service.dart';
import 'services/player_media_session.dart';
import 'services/player_service.dart';
import 'services/radio_service.dart';
import 'services/playback_keeper.dart';
import 'services/saved_queue_store.dart';
import 'services/search_history_service.dart';
import 'services/search_history_store.dart';
import 'services/search_history_watcher.dart';
import 'services/search_service.dart';
import 'services/settings_service.dart';
import 'services/skip_log_service.dart';
import 'services/stats_service.dart';
import 'services/system_media_controls.dart';
import 'services/server_api.dart';
import 'services/server_config.dart';
import 'theme/app_theme.dart';
import 'widgets/autoplay_notice_host.dart';
import 'widgets/text_scale_scope.dart';
import 'services/connection_service.dart';
import 'services/stream_endpoint.dart';
import 'services/queue_prefetcher.dart';
import 'services/playlist_downloader.dart';
import 'services/save_controller.dart';
import 'services/saved_songs_index.dart';
import 'services/song_saver.dart';
import 'services/letter_service.dart';
import 'services/update_service.dart';
import 'services/content_service.dart';
import 'services/media_cache.dart';
import 'services/voice_service.dart';
import 'services/welcome_service.dart';
import 'utils/app_profile.dart';
import 'utils/autoplay.dart';

class SwarVedApp extends StatelessWidget {
  final StatsService statsService;
  final LibraryService libraryService;
  final ServerConfig serverConfig;
  final ServerApi serverApi;
  final ConnectionService connectionService;
  final StreamEndpoint streamEndpoint;
  final SavedSongsIndex savedSongsIndex;
  final SongSaver songSaver;
  final PlaylistService playlistService;
  final ContentService contentService;
  final WelcomeService welcomeService;
  final MediaCache mediaCache;

  /// Looks for a newer version of the app and installs it.
  final UpdateService updateService;

  /// Which of his letters she has opened.
  final LetterService letterService;

  /// Plays his recordings between songs. Optional, so the app also runs
  /// without it.
  final VoiceInterludeService? voiceService;

  /// Shows the song and its buttons in the operating system's media overlay
  /// (Windows). Optional, so the app also runs without it.
  final SystemMediaControls? systemControls;

  const SwarVedApp({
    super.key,
    required this.statsService,
    required this.libraryService,
    required this.serverConfig,
    required this.serverApi,
    required this.connectionService,
    required this.streamEndpoint,
    required this.savedSongsIndex,
    required this.songSaver,
    required this.playlistService,
    required this.contentService,
    required this.welcomeService,
    required this.mediaCache,
    required this.updateService,
    required this.letterService,
    this.voiceService,
    this.systemControls,
  });

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: statsService),
        ChangeNotifierProvider.value(value: libraryService),
        ChangeNotifierProvider(
          create: (_) {
            final autoplay = AutoplayService(store: SharedPrefsAutoplayStore());
            unawaited(autoplay.load());
            return autoplay;
          },
        ),
        // Her settings: for now the languages new music comes in.
        ChangeNotifierProvider(
          create: (_) {
            final settings = SettingsService(store: SharedPrefsSettingsStore());
            unawaited(settings.load());
            return settings;
          },
        ),
        // The eight genres Home offers to discover, picked each day.
        ChangeNotifierProvider(
          create: (context) {
            final settings = context.read<SettingsService>();
            final playlists = playlistService;
            final genres = GenreService(
              store: SharedPrefsGenreStore(),
              fetch: () async {
                final result = await serverApi.genres();
                return result is ServerOk<GenreCatalog> ? result.value : null;
              },
              languages: () => settings.languages,
              playlistNames: () => [
                for (final playlist in playlists.playlists) playlist.name,
              ],
            );
            unawaited(genres.load());
            return genres;
          },
        ),
        // The songs she moves on from within seconds, for "less like this".
        Provider<SkipLogService>(
          create: (_) {
            final skips = SkipLogService(store: SharedPrefsSkipLogStore());
            unawaited(skips.load());
            return skips;
          },
        ),
        // The songs she said "Don't play this" to. Each profile keeps its
        // own list, so the test copy never touches hers.
        ChangeNotifierProvider(
          create: (_) {
            final blocked = BlockedSongsService(
              store: SharedPrefsBlockedSongsStore(
                profile: AppProfile.current,
                defaultProfile: AppProfile.swarnima,
              ),
            );
            unawaited(blocked.load());
            return blocked;
          },
        ),
        ChangeNotifierProvider(
          create: (context) {
            final player = PlayerService(
              statsService,
              streamEndpoint,
              prefetcher: QueuePrefetcher(api: serverApi),
              voices: voiceService,
              autoplay: context.read<AutoplayService>(),
              radio: RadioService(api: serverApi),
              skips: context.read<SkipLogService>(),
              blocked: context.read<BlockedSongsService>(),
            );
            systemControls?.attach(PlayerMediaSession(player));
            // Put back what was playing last time (paused), and keep it saved.
            unawaited(
              PlaybackKeeper(
                player: player,
                store: FileSavedQueueStore(
                  directory: getApplicationSupportDirectory,
                  profile: AppProfile.current,
                  defaultProfile: AppProfile.swarnima,
                ),
                libraryTracks: () => libraryService.tracks,
              ).start(),
            );
            // A song added to the playlist that is playing joins its queue.
            PlaylistQueueFollower(
              player: player,
              playlists: playlistService,
              libraryTracks: () => libraryService.tracks,
            ).start();
            return player;
          },
        ),
        ChangeNotifierProvider.value(value: playlistService),
        // Daily Mix 1-3 and Discover, made once a day from what she likes.
        ChangeNotifierProvider(
          create: (context) {
            final radio = RadioService(api: serverApi);
            final skips = context.read<SkipLogService>();
            final blocked = context.read<BlockedSongsService>();
            final mixes = DailyMixService(
              store: SharedPrefsDailyMixStore(),
              similar: (seeds) => radio.similarTo(seeds, limit: autoplayAsk),
              sources: () => (
                playlists: playlistService.playlists,
                log: statsService.entries,
                skips: skips.skips,
              ),
              blocked: () => blocked.ids,
              artistBlocked: blocked.isArtistBlocked,
            );
            unawaited(mixes.load());
            return mixes;
          },
        ),
        ChangeNotifierProvider.value(value: contentService),
        ChangeNotifierProvider.value(value: welcomeService),
        ChangeNotifierProvider.value(value: mediaCache),
        Provider.value(value: serverConfig),
        Provider.value(value: serverApi),
        Provider(create: (_) => RadioService(api: serverApi)),
        ChangeNotifierProvider.value(value: connectionService),
        ChangeNotifierProvider.value(value: updateService),
        ChangeNotifierProvider.value(value: letterService),
        ChangeNotifierProvider(create: (_) => SearchService(api: serverApi)),
        ChangeNotifierProvider(
          create: (_) {
            final history = SearchHistoryService(
              store: FileSearchHistoryStore(
                directory: getApplicationSupportDirectory,
                profile: AppProfile.current,
                defaultProfile: AppProfile.swarnima,
              ),
            );
            unawaited(history.load());
            // A song added to a playlist from the search is remembered too.
            SearchHistoryWatcher(history: history, playlists: playlistService)
                .start();
            return history;
          },
        ),
        ChangeNotifierProvider(
          create: (_) => SaveController(
            save: songSaver.save,
            index: savedSongsIndex,
            folderPath: () => libraryService.rootPath,
            chooseFolder: libraryService.chooseFolder,
            onSaved: libraryService.addSavedFile,
          ),
        ),
        ChangeNotifierProvider(
          create: (context) => PlaylistDownloader(
            saves: context.read<SaveController>(),
            index: savedSongsIndex,
          ),
        ),
      ],
      child: MaterialApp(
        title: 'SwarVed',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.dark,
        builder: (context, child) => TextScaleScope(
          child: AutoplayNoticeHost(child: child!),
        ),
        home: const WelcomeGate(child: RootShell()),
      ),
    );
  }
}
