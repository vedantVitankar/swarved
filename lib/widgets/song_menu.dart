import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../content/labels.dart';
import '../content/words.dart';
import '../models/track.dart';
import '../services/blocked_songs_service.dart';
import '../services/player_service.dart';
import '../services/playlist_service.dart';
import '../services/radio_service.dart';
import '../theme/colors.dart';
import '../theme/responsive.dart';
import '../theme/shape.dart';
import '../theme/swar_glyphs.dart';
import '../theme/typography.dart';
import 'playlist_picker.dart';
import 'swar_icon.dart';
import 'track_artwork.dart';

/// What she chose in the song menu.
enum SongMenuChoice {
  addToQueue,
  startRadio,
  addToPlaylist,
  like,
  block,
  allow,
}

/// Opens the menu for one song: a bottom sheet on phones and tablets, a
/// small dialog on wide windows, like the playlist popup. It is opened by
/// holding a song row (or right-clicking it), and by the "more" button on a
/// playlist row. The choice is carried out once the menu has closed.
///
/// [canQueue] is false where "Add to queue" makes no sense, such as inside
/// the Queue popup itself.
Future<void> showSongMenu(
  BuildContext context,
  Track track, {
  bool canQueue = true,
}) async {
  HapticFeedback.selectionClick();
  // Read now: the row this was opened from may be gone once it closes (a
  // song she blocks leaves a mix at once). The player and the block list are
  // always there in the app; they are optional only so the menu can be
  // tried on its own.
  final messenger = ScaffoldMessenger.of(context);
  final playlists = context.read<PlaylistService>();
  final player = context.read<PlayerService?>();
  final blocked = context.read<BlockedSongsService?>();

  final wide =
      Responsive.of(MediaQuery.sizeOf(context).width) == ScreenClass.expanded;
  final menu = SongMenu(
    track: track,
    canQueue: canQueue && player != null,
    canRadio: player != null,
    liked: playlists.isLiked(track),
    blocked: blocked?.isBlocked(track.id),
  );
  final SongMenuChoice? choice;
  if (wide) {
    choice = await showDialog<SongMenuChoice>(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppShape.card),
          side: const BorderSide(color: AppColors.hairline),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: menu,
        ),
      ),
    );
  } else {
    choice = await showModalBottomSheet<SongMenuChoice>(
      context: context,
      useSafeArea: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppShape.card),
        ),
        side: BorderSide(color: AppColors.hairline),
      ),
      constraints: const BoxConstraints(maxWidth: Responsive.contentMaxWidth),
      builder: (_) => menu,
    );
  }
  if (choice == null) return;

  void say(String message, {SnackBarAction? action}) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), action: action));
  }

  switch (choice) {
    case SongMenuChoice.addToQueue:
      if (player == null) return;
      final result = await player.addToQueue(track);
      if (result == QueueAdd.added) say(Words.addedToQueue);
    case SongMenuChoice.startRadio:
      if (player == null) return;
      final result = await player.startRadio(track);
      switch (result) {
        case RadioStart.started:
          break;
        case RadioStart.noneFound:
          say(Words.radioNone);
        case RadioStart.couldNotAsk:
          say(Words.radioFailed);
      }
    case SongMenuChoice.addToPlaylist:
      if (context.mounted) {
        await showPlaylistPicker(context, track, playlists);
      }
    case SongMenuChoice.like:
      final nowLiked = playlists.toggleLiked(track);
      say(nowLiked ? Words.likedAdded : Words.likedRemoved);
    case SongMenuChoice.block:
      if (blocked == null || !blocked.block(track)) return;
      HapticFeedback.mediumImpact();
      // The song she doesn't want is playing now: move on from it.
      if (player != null &&
          player.current?.id == track.id &&
          player.canGoNext) {
        unawaited(player.next());
      }
      say(
        Words.songBlocked,
        action: SnackBarAction(
          label: Labels.undo,
          onPressed: () => blocked.unblock(track.id),
        ),
      );
    case SongMenuChoice.allow:
      if (blocked != null && blocked.unblock(track.id)) {
        say(Words.songAllowed);
      }
  }
}

/// The inside of the song menu: the song, then what can be done with it.
/// A tap closes it with the choice.
class SongMenu extends StatelessWidget {
  final Track track;
  final bool canQueue;
  final bool canRadio;

  /// Whether the song is in Liked songs as the menu opens.
  final bool liked;

  /// Whether the song is on the "Don't play this" list; null hides that row.
  final bool? blocked;

  const SongMenu({
    super.key,
    required this.track,
    required this.liked,
    this.blocked,
    this.canQueue = true,
    this.canRadio = true,
  });

  @override
  Widget build(BuildContext context) {
    final youtube = BlockedSongsService.canBlock(track);
    final blocked = this.blocked;
    void choose(SongMenuChoice choice) => Navigator.of(context).pop(choice);

    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SongHeader(track: track),
          const Divider(height: 1, color: AppColors.hairline),
          const SizedBox(height: 4),
          if (canQueue && !track.isLetterRecording)
            _MenuRow(
              glyph: SwarGlyph.queue,
              label: Labels.addToQueue,
              onTap: () => choose(SongMenuChoice.addToQueue),
            ),
          if (youtube && canRadio)
            _MenuRow(
              glyph: SwarGlyph.disc,
              label: Labels.startRadio,
              onTap: () => choose(SongMenuChoice.startRadio),
            ),
          _MenuRow(
            glyph: SwarGlyph.add,
            label: Labels.addToPlaylist,
            onTap: () => choose(SongMenuChoice.addToPlaylist),
          ),
          _MenuRow(
            glyph: liked ? SwarGlyph.heartFilled : SwarGlyph.heart,
            label: liked ? Labels.removeFromLiked : Labels.addToLiked,
            onTap: () => choose(SongMenuChoice.like),
          ),
          if (youtube && blocked != null)
            _MenuRow(
              glyph: blocked ? SwarGlyph.check : SwarGlyph.close,
              label: blocked ? Labels.allowAgain : Labels.dontPlayThis,
              hint: blocked ? null : Labels.dontPlayThisHint,
              onTap: () =>
                  choose(blocked ? SongMenuChoice.allow : SongMenuChoice.block),
            ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

class _SongHeader extends StatelessWidget {
  final Track track;

  const _SongHeader({required this.track});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
      child: Row(
        children: [
          TrackArtwork(
            bytes: track.artworkBytes,
            url: track.artworkUrl,
            size: 44,
            radius: AppShape.thumbnail,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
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
        ],
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  final SwarGlyph glyph;
  final String label;
  final String? hint;
  final VoidCallback onTap;

  const _MenuRow({
    required this.glyph,
    required this.label,
    required this.onTap,
    this.hint,
  });

  @override
  Widget build(BuildContext context) {
    final hint = this.hint;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
        child: Row(
          children: [
            SwarIcon(glyph: glyph, size: 22, color: AppColors.textSecondary),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(label, style: AppType.body),
                  if (hint != null) Text(hint, style: AppType.caption),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
