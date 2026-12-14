import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../content/labels.dart';
import '../../content/words.dart';
import '../../models/play_source.dart';
import '../../models/playlist.dart';
import '../../models/track.dart';
import '../../services/blocked_songs_service.dart';
import '../../services/player_service.dart';
import '../../services/playlist_service.dart';
import '../../services/radio_service.dart';
import '../../services/skip_log_service.dart';
import '../../theme/colors.dart';
import '../../theme/shape.dart';
import '../../theme/swar_glyphs.dart';
import '../../theme/typography.dart';
import '../../utils/autoplay.dart';
import '../../utils/playlist_suggestions.dart';
import '../../widgets/compact_icon_button.dart';
import '../../widgets/track_artwork.dart';

/// "Suggested songs" at the foot of one of her own playlists: songs like the
/// ones in it, each with a plus that adds it. They come from YouTube Music's
/// radio, seeded by a few songs of the playlist picked at random, and Refresh
/// picks again. Nothing is drawn while there is nothing to suggest (no
/// YouTube song to start from, or the server could not be reached).
class PlaylistSuggestions extends StatefulWidget {
  final Playlist playlist;

  const PlaylistSuggestions({super.key, required this.playlist});

  @override
  State<PlaylistSuggestions> createState() => _PlaylistSuggestionsState();
}

class _PlaylistSuggestionsState extends State<PlaylistSuggestions> {
  List<Track> _found = const [];
  bool _loading = true;

  // Only the newest request may fill the list.
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final request = ++_request;
    final radio = context.read<RadioService>();
    final skipped = context.read<SkipLogService>().heavilySkipped();
    final blocked = context.read<BlockedSongsService>();
    final playlist = widget.playlist;

    final seeds = suggestionSeeds(playlist);
    final found = seeds.isEmpty
        ? null
        : await radio.similarTo(seeds, limit: autoplayAsk);
    if (!mounted || request != _request) return;

    setState(() {
      _loading = false;
      _found = found == null
          ? const []
          : chooseSuggestions(
              [
                for (final track in found)
                  if (!blocked.isArtistBlocked(track.artist)) track,
              ],
              inPlaylist: [
                for (final item in playlist.items) item.key,
                // Songs she keeps skipping are not suggested, nor songs she
                // said "Don't play this" to.
                ...skipped,
                ...blocked.ids,
              ],
            );
    });
  }

  void _refresh() {
    setState(() {
      _loading = true;
      _found = const [];
    });
    _load();
  }

  void _add(Track track) {
    final playlist = widget.playlist;
    final result = context.read<PlaylistService>().add(playlist.id, track);
    if (result == AddResult.added) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(Words.suggestionAdded(playlist.name))),
      );
    }
  }

  void _play(List<Track> shown, int index) {
    context.read<PlayerService>().playQueue(
          shown,
          startIndex: index,
          source: const PlaySource(Words.suggestedSource),
        );
  }

  @override
  Widget build(BuildContext context) {
    final shown = stillSuggested(_found, widget.playlist);
    if (!_loading && shown.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 8, 2),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  Words.suggestedHeader,
                  style: AppType.sectionLabel,
                ),
              ),
              TextButton(
                onPressed: _loading ? null : _refresh,
                child: Text(
                  Labels.suggestionsRefresh,
                  style: AppType.goldLabel.copyWith(
                    color: _loading ? AppColors.textFaint : null,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (_loading)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Text(Words.suggestedFinding, style: AppType.bodyMuted),
          )
        else
          for (var i = 0; i < shown.length; i++)
            _SuggestionRow(
              key: ValueKey(shown[i].id),
              track: shown[i],
              onTap: () => _play(shown, i),
              onAdd: () => _add(shown[i]),
            ),
      ],
    );
  }
}

/// One suggested song: the look of a result row, with a plus at the end.
class _SuggestionRow extends StatelessWidget {
  final Track track;
  final VoidCallback onTap;
  final VoidCallback onAdd;

  const _SuggestionRow({
    super.key,
    required this.track,
    required this.onTap,
    required this.onAdd,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(AppShape.tile),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            child: Row(
              children: [
                TrackArtwork(
                  bytes: track.artworkBytes,
                  url: track.artworkUrl,
                  radius: AppShape.thumbnail,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        track.title,
                        style: AppType.body,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        track.artist,
                        style: AppType.caption,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                CompactIconButton(
                  icon: SwarGlyph.add,
                  iconSize: 20,
                  boxSize: 36,
                  color: AppColors.accent,
                  tooltip: Labels.suggestionAdd,
                  onPressed: onAdd,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
