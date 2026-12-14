import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../content/labels.dart';
import '../../content/words.dart';
import '../../models/daily_mix.dart';
import '../../models/play_source.dart';
import '../../models/track.dart';
import '../../services/blocked_songs_service.dart';
import '../../services/daily_mix_service.dart';
import '../../services/player_service.dart';
import '../../services/playlist_service.dart';
import '../../theme/colors.dart';
import '../../theme/responsive.dart';
import '../../theme/shape.dart';
import '../../theme/swar_glyphs.dart';
import '../../theme/typography.dart';
import '../../widgets/mini_player_bar.dart';
import '../../widgets/mix_cover.dart';
import '../../widgets/swar_icon.dart';
import '../../widgets/swar_outlined_button.dart';
import '../../widgets/track_tile.dart';

/// One mix's page: its songs, Play and Shuffle, and "Save as playlist" to
/// keep it as one of her own playlists. Opened from a Home card.
class MixScreen extends StatelessWidget {
  final String mixId;

  const MixScreen({super.key, required this.mixId});

  static void open(BuildContext context, String mixId) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => MixScreen(mixId: mixId),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final mix = context.watch<DailyMixService>().byId(mixId);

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
          child: mix == null
              ? Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(Words.mixGone, style: AppType.bodyMuted),
                )
              : _MixBody(mix: mix),
        ),
      ),
    );
  }
}

class _MixBody extends StatelessWidget {
  final DailyMix mix;

  const _MixBody({required this.mix});

  @override
  Widget build(BuildContext context) {
    // Only methods are called on these, so this page does not rebuild with
    // every position tick.
    final player = context.read<PlayerService>();
    final source = PlaySource(mix.title);
    // A song she said "Don't play this" to leaves the mix at once.
    final blocked = context.watch<BlockedSongsService>().ids;
    final tracks = [
      for (final track in mix.tracks)
        if (!blocked.contains(track.id)) track,
    ];

    return ListView.builder(
      itemCount: tracks.length + 1,
      itemBuilder: (context, i) {
        if (i == 0) {
          return _Header(
            mix: mix,
            tracks: tracks,
            onPlay: () => player.playQueue(tracks, source: source),
            onShuffle: () => player.playShuffled(tracks, source: source),
            onSave: () => _save(context, tracks),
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
    );
  }

  void _save(BuildContext context, List<Track> tracks) {
    final created =
        context.read<PlaylistService>().createWith(mix.title, tracks);
    if (created == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(Words.mixSaved(created.name))),
    );
  }
}

class _Header extends StatelessWidget {
  final DailyMix mix;
  final VoidCallback onPlay;
  final VoidCallback onShuffle;
  final VoidCallback onSave;

  /// The mix's songs as shown: without the ones she blocked.
  final List<Track> tracks;

  const _Header({
    required this.mix,
    required this.tracks,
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
          Row(
            children: [
              MixCover(tracks: tracks, size: 64, radius: AppShape.panel),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      mix.title,
                      style: AppType.display,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      mix.subtitle,
                      style: AppType.caption,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(Labels.songCount(tracks.length), style: AppType.caption),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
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
