import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../content/labels.dart';
import '../../content/words.dart';
import '../../models/genre.dart';
import '../../models/genre_songs.dart';
import '../../models/play_source.dart';
import '../../models/track.dart';
import '../../services/blocked_songs_service.dart';
import '../../services/player_service.dart';
import '../../services/playlist_service.dart';
import '../../services/server_api.dart';
import '../../services/settings_service.dart';
import '../../theme/colors.dart';
import '../../theme/responsive.dart';
import '../../theme/shape.dart';
import '../../theme/swar_glyphs.dart';
import '../../theme/typography.dart';
import '../../widgets/mini_player_bar.dart';
import '../../widgets/swar_icon.dart';
import '../../widgets/swar_outlined_button.dart';
import '../../widgets/track_tile.dart';

/// The songs of one genre, or of words she typed in the genre bar: found by
/// the server when the page opens, with Play, Shuffle and "Save as playlist".
class GenreScreen extends StatefulWidget {
  const GenreScreen._({required this.title, this.genreId, this.query});

  final String title;

  /// Set for a genre card.
  final String? genreId;

  /// Set for words she typed.
  final String? query;

  static void openGenre(BuildContext context, Genre genre) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => GenreScreen._(title: genre.name, genreId: genre.id),
    ));
  }

  static void openSearch(BuildContext context, String text) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => GenreScreen._(title: text, query: text),
    ));
  }

  @override
  State<GenreScreen> createState() => _GenreScreenState();
}

class _GenreScreenState extends State<GenreScreen> {
  bool _loading = true;
  String? _message;
  List<Track> _tracks = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _message = null;
    });
    final api = context.read<ServerApi>();
    final languages = context.read<SettingsService>().languages;
    final result = widget.genreId != null
        ? await api.genreSongs(widget.genreId!, languages)
        : await api.genreSearch(widget.query!, languages);
    if (!mounted) return;

    switch (result) {
      case ServerOk(:final value):
        final found = value.found;
        if (found == null) {
          _fail(value.problem == GenreProblem.badQuery
              ? Words.genreBadQuery
              : Words.genreGone);
        } else if (found.songs.isEmpty) {
          _fail(Words.genreEmpty);
        } else {
          setState(() {
            _tracks = [for (final song in found.songs) song.toTrack()];
            _loading = false;
          });
        }
      case ServerUnauthorized():
        _fail(Words.importUnauthorized);
      case ServerUnavailable():
        _fail(Words.importUnreachable);
      case ServerUnexpected():
        _fail(Words.importFailed);
    }
  }

  void _fail(String message) {
    setState(() {
      _loading = false;
      _message = message;
      _tracks = const [];
    });
  }

  void _save(List<Track> tracks) {
    final created =
        context.read<PlaylistService>().createWith(widget.title, tracks);
    if (created == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(Words.mixSaved(created.name))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final player = context.read<PlayerService>();
    final source = PlaySource(widget.title);
    // A song she said "Don't play this" to is left out, at once.
    final blocked = context.watch<BlockedSongsService>().ids;
    final tracks = [
      for (final track in _tracks)
        if (!blocked.contains(track.id)) track,
    ];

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
          child: ListView.builder(
            itemCount: tracks.length + 1,
            itemBuilder: (context, i) {
              if (i == 0) {
                return _Header(
                  title: widget.title,
                  loading: _loading,
                  message: _message,
                  count: tracks.length,
                  onRetry: _load,
                  onPlay: () => player.playQueue(tracks, source: source),
                  onShuffle: () => player.playShuffled(tracks, source: source),
                  onSave: () => _save(tracks),
                );
              }
              final index = i - 1;
              final track = tracks[index];
              return Selector<PlayerService, String?>(
                selector: (_, p) => p.current?.id,
                builder: (context, activeId, _) => TrackTile(
                  track: track,
                  isActive: activeId == track.id,
                  onTap: () => player.playQueue(
                    tracks,
                    startIndex: index,
                    source: source,
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  final String title;
  final bool loading;
  final String? message;
  final int count;
  final VoidCallback onRetry;
  final VoidCallback onPlay;
  final VoidCallback onShuffle;
  final VoidCallback onSave;

  const _Header({
    required this.title,
    required this.loading,
    required this.message,
    required this.count,
    required this.onRetry,
    required this.onPlay,
    required this.onShuffle,
    required this.onSave,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: AppType.display, maxLines: 3, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 8),
          if (loading)
            Row(
              children: [
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.accent,
                  ),
                ),
                const SizedBox(width: 12),
                Text(Words.genreFinding, style: AppType.bodyMuted),
              ],
            )
          else if (message != null) ...[
            Text(message!, style: AppType.bodyMuted),
            const SizedBox(height: 8),
            SwarOutlinedButton(label: Labels.tryAgain, onPressed: onRetry),
          ] else ...[
            Text(Labels.songCount(count), style: AppType.caption),
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _PlayButton(onPressed: onPlay),
                SwarOutlinedButton(label: Labels.shuffleAll, onPressed: onShuffle),
                SwarOutlinedButton(
                  label: Labels.saveMixAsPlaylist,
                  onPressed: onSave,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// The filled rose Play button, like the playlist page's.
class _PlayButton extends StatelessWidget {
  final VoidCallback onPressed;

  const _PlayButton({required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.accent,
      borderRadius: BorderRadius.circular(AppShape.button),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 40),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SwarIcon(
                  glyph: SwarGlyph.play,
                  size: 16,
                  color: AppColors.onAccent,
                ),
                const SizedBox(width: 8),
                Text(
                  Labels.playAll,
                  style: AppType.bodyMuted.copyWith(color: AppColors.onAccent),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
