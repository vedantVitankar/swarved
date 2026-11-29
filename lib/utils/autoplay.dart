import 'dart:math';

import '../models/track.dart';

/// How many songs a radio is built from: the song playing and a few others
/// from the queue. Each is one lookup on the server, so not every song.
const int autoplaySeedCount = 6;

/// How many songs are asked for. More than are kept, so that after leaving
/// out what she already has there is still enough.
const int autoplayAsk = 40;

/// The most songs one autoplay or radio brings.
const int autoplayMaxSongs = 30;

/// Fewer than this and autoplay doesn't start: a queue of one or two songs
/// would just end again at once.
const int autoplayMinSongs = 3;

/// The songs a radio is built from: [current] first, then YouTube songs
/// picked at random from [queue], so that a long playlist is heard through
/// and a different part of it each time. Local songs can't seed a radio, and
/// each song is used once. At most [autoplaySeedCount]. [random] is for tests.
List<Track> autoplaySeeds({
  required List<Track> queue,
  required Track? current,
  Random? random,
}) {
  final seeds = <Track>[];
  final seen = <String>{};

  bool usable(Track? track) {
    if (track == null || track.isLocal) return false;
    final id = track.videoId;
    return id != null && id.isNotEmpty;
  }

  if (usable(current) && seen.add(current!.id)) seeds.add(current);

  final others = <Track>[];
  for (final track in queue) {
    if (usable(track) && seen.add(track.id)) others.add(track);
  }
  others.shuffle(random);
  seeds.addAll(others.take(autoplaySeedCount - seeds.length));
  return seeds;
}

/// The songs of [radio] worth queueing: in the radio's order, none that is in
/// [known] (what she was just listening to), each once, never a local song.
/// At most [max].
List<Track> freshRadioTracks(
  List<Track> radio, {
  required Iterable<String> known,
  int max = autoplayMaxSongs,
}) {
  final skip = {...known};
  final fresh = <Track>[];
  for (final track in radio) {
    if (fresh.length >= max) break;
    if (track.isLocal) continue;
    if (skip.add(track.id)) fresh.add(track);
  }
  return fresh;
}
