import 'package:flutter/material.dart';
import '../models/track.dart';
import 'track_artwork.dart';

/// A mix's picture: four of its songs' art in a square, or the first one's
/// when it has fewer than four.
class MixCover extends StatelessWidget {
  final List<Track> tracks;
  final double size;
  final double radius;

  const MixCover({
    super.key,
    required this.tracks,
    required this.size,
    this.radius = 0,
  });

  @override
  Widget build(BuildContext context) {
    final shown = tracks.take(4).toList();
    final half = size / 2;

    Widget tile(Track track, double side) => TrackArtwork(
          bytes: null,
          url: track.artworkUrl,
          size: side,
        );

    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: size,
        height: size,
        child: shown.length < 4
            ? (shown.isEmpty
                ? const SizedBox.shrink()
                : tile(shown.first, size))
            : Column(
                children: [
                  Row(children: [tile(shown[0], half), tile(shown[1], half)]),
                  Row(children: [tile(shown[2], half), tile(shown[3], half)]),
                ],
              ),
      ),
    );
  }
}
