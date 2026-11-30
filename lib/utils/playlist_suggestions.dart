import 'dart:math';

import '../models/playlist.dart';
import '../models/track.dart';
import 'autoplay.dart';
import 'track_key.dart';

/// How many suggested songs a playlist's page shows.
const int suggestionCount = 10;

/// The songs a playlist's suggestions are built from: up to
/// [autoplaySeedCount] of its YouTube songs, picked at random so that a
/// different part of a long playlist leads each time. Local songs can't seed
/// a radio. [random] is for tests.
List<Track> suggestionSeeds(Playlist playlist, {Random? random}) {
  final songs = <Track>[
    for (final item in playlist.items)
      if (item.toYoutubeTrack() case final track?) track,
  ];
  return autoplaySeeds(queue: songs, current: null, random: random);
}

/// The suggestions worth showing from a radio's [found] songs: in the radio's
/// order, none that is already in the playlist ([inPlaylist] holds the keys of
/// its songs), each once, at most [suggestionCount].
List<Track> chooseSuggestions(
  List<Track> found, {
  required Iterable<String> inPlaylist,
}) {
  return freshRadioTracks(found, known: inPlaylist, max: suggestionCount);
}

/// [suggestions] without the songs that have since been added to [playlist],
/// so a song disappears from the list the moment it is added.
List<Track> stillSuggested(List<Track> suggestions, Playlist playlist) {
  return [
    for (final track in suggestions)
      if (!playlist.contains(track.playlistKey)) track,
  ];
}
