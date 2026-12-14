import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../content/labels.dart';
import '../../content/words.dart';
import '../../models/play_source.dart';
import '../../models/track.dart';
import '../../services/blocked_songs_service.dart';
import '../../services/player_service.dart';
import '../../services/playlist_service.dart';
import '../../services/skip_log_service.dart';
import '../../services/stats_service.dart';
import '../../theme/colors.dart';
import '../../theme/responsive.dart';
import '../../theme/swar_glyphs.dart';
import '../../theme/typography.dart';
import '../../utils/artist_match.dart';
import '../../utils/taste.dart';
import '../../widgets/mini_player_bar.dart';
import '../../widgets/swar_icon.dart';
import '../../widgets/track_tile.dart';

/// How many artists and songs the page lists.
const int _artistsShown = 10;
const int _songsShown = 15;

/// What the app thinks she likes, and what she has asked it to leave out.
/// This is the same taste the Daily mixes, autoplay and radio are made from,
/// so she can see it and correct it: block an artist or a song, or let one
/// back.
class TasteScreen extends StatefulWidget {
  const TasteScreen({super.key});

  static void open(BuildContext context) {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const TasteScreen()));
  }

  @override
  State<TasteScreen> createState() => _TasteScreenState();
}

class _TasteScreenState extends State<TasteScreen> {
  void _say(String message, {SnackBarAction? action}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), action: action));
  }

  void _blockArtist(BlockedSongsService blocked, String name) {
    if (!blocked.blockArtist(name)) return;
    _say(
      Words.artistBlocked,
      action: SnackBarAction(
        label: Labels.undo,
        onPressed: () => blocked.unblockArtist(artistKey(name)),
      ),
    );
  }

  void _allowArtist(BlockedSongsService blocked, String key) {
    if (blocked.unblockArtist(key)) _say(Words.artistAllowed);
  }

  void _allowSong(BlockedSongsService blocked, String id) {
    if (blocked.unblock(id)) _say(Words.songAllowed);
  }

  void _forgetSkips(String id) {
    if (!context.read<SkipLogService>().forget(id)) return;
    setState(() {}); // the skip log does not announce changes
    _say(Words.skipsForgotten);
  }

  @override
  Widget build(BuildContext context) {
    final blocked = context.watch<BlockedSongsService>();
    final playlists = context.watch<PlaylistService>();
    final stats = context.watch<StatsService>();
    final skipLog = context.read<SkipLogService>();
    final now = DateTime.now();

    final taste = buildTaste(
      playlists: playlists.playlists,
      log: stats.entries,
      skips: skipLog.skips,
      now: now,
      blocked: blocked.ids,
      artistBlocked: blocked.isArtistBlocked,
    );
    final artists = topArtists(taste, limit: _artistsShown);
    final songs = taste.songs.take(_songsShown).map((s) => s.track).toList();

    // Songs she keeps skipping, with a name where the app has seen one.
    final names = knownSongNames(
      playlists: playlists.playlists,
      log: stats.entries,
    );
    final skipped = [
      for (final id in heavilySkippedIds(skipLog.skips, now))
        if (!blocked.isBlocked(id) && names[id] != null) (id, names[id]!),
    ]..sort((a, b) => a.$2.title.compareTo(b.$2.title));

    return Scaffold(
      backgroundColor: AppColors.base,
      appBar: AppBar(
        backgroundColor: AppColors.base,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: const SwarIcon(
            glyph: SwarGlyph.back,
            size: 24,
            color: AppColors.textPrimary,
          ),
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ),
      bottomNavigationBar: const MiniPlayerBar(padBottom: true),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: Responsive.contentMaxWidth,
          ),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            children: [
              Text(Labels.yourTaste, style: AppType.display),
              const SizedBox(height: 6),
              Text(Words.tasteHelp, style: AppType.bodyMuted),
              const SizedBox(height: 24),
              _Heading(Labels.topArtists),
              if (artists.isEmpty) const _Empty(Words.tasteEmpty),
              for (final artist in artists)
                _TextRow(
                  title: artist.name,
                  subtitle: Words.songCountOf(artist.songCount),
                  action: Labels.blockArtist,
                  onAction: () => _blockArtist(blocked, artist.name),
                ),
              const SizedBox(height: 24),
              _Heading(Labels.topSongs),
              if (songs.isEmpty) const _Empty(Words.tasteEmpty),
              _TopSongs(songs: songs),
              const SizedBox(height: 24),
              _Heading(Labels.blockedSection),
              if (blocked.artists.isEmpty && blocked.songs.isEmpty)
                const _Empty(Words.tasteNothingBlocked),
              for (final artist in blocked.artists)
                _TextRow(
                  title: artist.name,
                  subtitle: Labels.artistKind,
                  action: Labels.allowAgain,
                  onAction: () => _allowArtist(blocked, artist.key),
                ),
              for (final song in blocked.songs)
                _TextRow(
                  title: song.title.isEmpty ? song.id : song.title,
                  subtitle: song.artist,
                  action: Labels.allowAgain,
                  onAction: () => _allowSong(blocked, song.id),
                ),
              const SizedBox(height: 24),
              _Heading(Labels.keepsSkipping),
              if (skipped.isEmpty) const _Empty(Words.tasteNothingSkipped),
              for (final (id, name) in skipped)
                _TextRow(
                  title: name.title,
                  subtitle: name.artist,
                  action: Labels.allowAgain,
                  onAction: () => _forgetSkips(id),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Her best songs, played as one queue from the one she taps. The three dots
/// on each row open the song menu, where one can be blocked.
class _TopSongs extends StatelessWidget {
  final List<Track> songs;

  const _TopSongs({required this.songs});

  @override
  Widget build(BuildContext context) {
    final player = context.read<PlayerService>();
    final activeId = context.select<PlayerService, String?>(
      (player) => player.current?.id,
    );
    return Column(
      children: [
        for (var i = 0; i < songs.length; i++)
          TrackTile(
            track: songs[i],
            isActive: songs[i].id == activeId,
            onTap: () => player.playQueue(
              songs,
              startIndex: i,
              source: PlaySource(Words.topSongsSource),
            ),
          ),
      ],
    );
  }
}

class _Heading extends StatelessWidget {
  final String text;

  const _Heading(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(text, style: AppType.sectionLabel),
    );
  }
}

class _Empty extends StatelessWidget {
  final String text;

  const _Empty(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Text(text, style: AppType.bodyMuted),
    );
  }
}

/// A name, a line under it, and one text button at the end.
class _TextRow extends StatelessWidget {
  final String title;
  final String subtitle;
  final String action;
  final VoidCallback onAction;

  const _TextRow({
    required this.title,
    required this.subtitle,
    required this.action,
    required this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: AppType.body,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (subtitle.isNotEmpty)
                  Text(
                    subtitle,
                    style: AppType.caption,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
          TextButton(
            onPressed: onAction,
            child: Text(
              action,
              style: AppType.body.copyWith(color: AppColors.accent),
            ),
          ),
        ],
      ),
    );
  }
}
