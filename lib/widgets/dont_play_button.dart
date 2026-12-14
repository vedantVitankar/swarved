import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../content/labels.dart';
import '../content/words.dart';
import '../models/track.dart';
import '../services/blocked_songs_service.dart';
import '../services/player_service.dart';
import '../theme/colors.dart';
import '../theme/typography.dart';

/// "Don't play this" on Now Playing, next to Start radio: the song is never
/// picked for her again (autoplay, radio, mixes, genre pages, suggestions),
/// and the player moves on from it. For a YouTube song only. When the song
/// is already on the list (she played it on purpose), it reads "Allow again".
class DontPlayButton extends StatelessWidget {
  final Track track;

  const DontPlayButton({super.key, required this.track});

  @override
  Widget build(BuildContext context) {
    if (!BlockedSongsService.canBlock(track)) return const SizedBox.shrink();
    final blocked = context.select<BlockedSongsService, bool>(
      (service) => service.isBlocked(track.id),
    );
    return TextButton(
      onPressed: () => blocked ? _allow(context) : _block(context),
      child: Text(
        blocked ? Labels.allowAgain : Labels.dontPlayThis,
        style: AppType.body.copyWith(color: AppColors.textSecondary),
      ),
    );
  }

  void _block(BuildContext context) {
    final service = context.read<BlockedSongsService>();
    final player = context.read<PlayerService>();
    final messenger = ScaffoldMessenger.of(context);
    if (!service.block(track)) return;
    HapticFeedback.mediumImpact();
    if (player.current?.id == track.id && player.canGoNext) {
      player.next();
    }
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text(Words.songBlocked),
          action: SnackBarAction(
            label: Labels.undo,
            onPressed: () => service.unblock(track.id),
          ),
        ),
      );
  }

  void _allow(BuildContext context) {
    final service = context.read<BlockedSongsService>();
    final messenger = ScaffoldMessenger.of(context);
    if (!service.unblock(track.id)) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text(Words.songAllowed)));
  }
}
