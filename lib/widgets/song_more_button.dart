import 'package:flutter/material.dart';

import '../content/labels.dart';
import '../models/track.dart';
import '../theme/colors.dart';
import '../theme/swar_glyphs.dart';
import 'compact_icon_button.dart';
import 'song_menu.dart';

/// The small "more" button (three dots) at the end of a song's row. It opens
/// the same song menu as holding or right-clicking the row, so the menu can
/// be found without knowing about either.
class SongMoreButton extends StatelessWidget {
  final Track track;

  /// False where "Add to queue" makes no sense, such as in the Queue popup.
  final bool canQueue;

  const SongMoreButton({super.key, required this.track, this.canQueue = true});

  /// The room the button takes in a row.
  static const double box = 32;

  @override
  Widget build(BuildContext context) {
    return CompactIconButton(
      icon: SwarGlyph.more,
      tooltip: Labels.songOptions,
      color: AppColors.textSecondary,
      iconSize: 18,
      boxSize: box,
      onPressed: () => showSongMenu(context, track, canQueue: canQueue),
    );
  }
}
