import 'dart:math';

import '../models/early_skip.dart';
import '../models/listen_entry.dart';
import '../models/playlist.dart';
import '../models/track.dart';
import 'autoplay.dart';

/// The fewest songs she needs to know before there are mixes to make.
const int minTasteSongs = 8;

/// How many new songs a mix brings, and Discover's size.
const int mixNewSongs = 24;
const int discoverSongs = 30;

/// How many of her own favourites are mixed into a Daily Mix.
const int mixFavouriteSongs = 6;

/// A song she skipped this many times in [heavySkipDays] is "less like this".
const int heavySkipCount = 3;
const int heavySkipDays = 30;

const _likedWeight = 3.0;
const _playlistWeight = 1.5;
const _playlistCap = 6.0;
const _listenCap = 5.0;
const _skipWeight = 0.75;
const _skipCap = 3.0;
const _listenHalfLifeDays = 30.0;
const _skipHalfLifeDays = 14.0;

/// A YouTube song she knows, with how much she likes it.
class TasteSong {
  const TasteSong({required this.track, required this.score});

  final Track track;

  /// More is better. Always above 0: a song she skips more than she plays
  /// leaves the list.
  final double score;
}

/// What the app can tell about her taste in YouTube songs.
class Taste {
  const Taste({
    required this.songs,
    required this.rejected,
    required this.known,
  });

  /// Best first.
  final List<TasteSong> songs;

  /// Songs she keeps skipping: kept out of her mixes and of autoplay.
  final Set<String> rejected;

  /// Every YouTube song she has liked, put in a playlist or played.
  final Set<String> known;
}

/// A song's id ("yt:<videoId>") when it is a YouTube song, else null.
String? _youtubeId(String id) => id.startsWith('yt:') && id.length > 3 ? id : null;

double _ageDays(DateTime then, DateTime now) {
  final days = now.difference(then).inMinutes / (60 * 24);
  return days < 0 ? 0 : days;
}

double _decay(double ageDays, double halfLifeDays) =>
    pow(0.5, ageDays / halfLifeDays).toDouble();

/// Songs skipped within seconds, [heavySkipCount] times or more in the last
/// [heavySkipDays] days.
Set<String> heavilySkippedIds(List<EarlySkip> skips, DateTime now) {
  final counts = <String, int>{};
  for (final skip in skips) {
    if (_ageDays(skip.at, now) > heavySkipDays) continue;
    counts[skip.trackId] = (counts[skip.trackId] ?? 0) + 1;
  }
  return {
    for (final entry in counts.entries)
      if (entry.value >= heavySkipCount) entry.key,
  };
}

class _Acc {
  Track? track;
  double playlists = 0;
  double listens = 0;
  double skips = 0;
}

/// How much she likes each YouTube song she knows.
///
/// A liked song counts most, then a place in her playlists, then plays: by
/// how long she listened, and less the older they are. An early skip counts
/// against a song, fading faster. Local songs can't seed a radio, so they are
/// left out.
Taste buildTaste({
  required List<Playlist> playlists,
  required List<ListenEntry> log,
  required List<EarlySkip> skips,
  required DateTime now,
}) {
  final byId = <String, _Acc>{};
  _Acc of(String id) => byId.putIfAbsent(id, _Acc.new);

  for (final playlist in playlists) {
    if (playlist.deletedAt != null) continue;
    final weight =
        playlist.id == Playlist.likedId ? _likedWeight : _playlistWeight;
    for (final item in playlist.items) {
      final id = _youtubeId(item.key);
      if (id == null) continue;
      final acc = of(id);
      acc.playlists += weight;
      acc.track ??= item.toYoutubeTrack();
    }
  }

  for (final entry in log) {
    final id = _youtubeId(entry.trackPath);
    if (id == null) continue;
    final acc = of(id);
    final heard = (entry.listened.inSeconds / 180).clamp(0.0, 1.0);
    acc.listens +=
        (0.5 + heard) * _decay(_ageDays(entry.playedAt, now), _listenHalfLifeDays);
    acc.track ??= Track.youtube(
      videoId: id.substring(3),
      title: entry.title,
      artist: entry.artist,
      duration: Duration.zero,
      artworkUrl: 'https://i.ytimg.com/vi/${id.substring(3)}/mqdefault.jpg',
    );
  }

  for (final skip in skips) {
    final id = _youtubeId(skip.trackId);
    if (id == null) continue;
    of(id).skips +=
        _skipWeight * _decay(_ageDays(skip.at, now), _skipHalfLifeDays);
  }

  final songs = <TasteSong>[];
  final rejected = <String>{...heavilySkippedIds(skips, now)};
  for (final entry in byId.entries) {
    final acc = entry.value;
    final track = acc.track;
    final score = min(acc.playlists, _playlistCap) +
        min(acc.listens, _listenCap) -
        min(acc.skips, _skipCap);
    if (acc.skips > 0 && score <= 0) rejected.add(entry.key);
    if (track == null || score <= 0 || rejected.contains(entry.key)) continue;
    songs.add(TasteSong(track: track, score: score));
  }
  songs.sort((a, b) {
    final byScore = b.score.compareTo(a.score);
    return byScore != 0 ? byScore : a.track.id.compareTo(b.track.id);
  });

  return Taste(songs: songs, rejected: rejected, known: byId.keys.toSet());
}

/// One mix to make: the songs to ask YouTube Music about, and her own
/// favourites to mix in.
class MixPlan {
  const MixPlan({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.seeds,
    required this.favourites,
    this.isDiscover = false,
  });

  final String id;
  final String title;

  /// "Arijit Singh, Pritam and more".
  final String subtitle;
  final List<Track> seeds;

  /// Her own songs of this mix, best first. Empty for Discover.
  final List<Track> favourites;
  final bool isDiscover;
}

/// The first artist of "A, B, C": who the song is by.
String primaryArtist(String artist) => artist.split(',').first.trim();

/// The mixes to make from [taste]: up to three Daily Mixes, each with its
/// own artists, and Discover. Empty when she doesn't know enough songs yet.
/// [random] is for tests.
List<MixPlan> planMixes(Taste taste, {Random? random}) {
  final songs = taste.songs;
  if (songs.length < minTasteSongs) return const [];

  // Her artists, best first, by the score of their songs.
  final byArtist = <String, List<TasteSong>>{};
  final names = <String, String>{};
  for (final song in songs) {
    final name = primaryArtist(song.track.artist);
    final key = name.toLowerCase();
    byArtist.putIfAbsent(key, () => []).add(song);
    names.putIfAbsent(key, () => name);
  }
  final artists = byArtist.keys.toList()
    ..sort((a, b) {
      double total(String k) => byArtist[k]!.fold(0.0, (sum, s) => sum + s.score);
      final byTotal = total(b).compareTo(total(a));
      return byTotal != 0 ? byTotal : a.compareTo(b);
    });

  // Artists are dealt out to the mixes in turn, so each mix has its own.
  final groups = List.generate(3, (_) => <String>[]);
  for (var i = 0; i < artists.length; i++) {
    groups[i % 3].add(artists[i]);
  }

  final plans = <MixPlan>[];
  for (final group in groups) {
    if (group.isEmpty) continue;
    final mixSongs = [for (final key in group) ...byArtist[key]!]
      ..sort((a, b) => b.score.compareTo(a.score));
    final shown = [for (final key in group.take(3)) names[key]!];
    plans.add(MixPlan(
      id: 'mix${plans.length + 1}',
      title: 'Daily Mix ${plans.length + 1}',
      subtitle: group.length > 3 ? '${shown.join(', ')} and more' : shown.join(', '),
      seeds: [for (final s in mixSongs.take(autoplaySeedCount)) s.track],
      favourites: [for (final s in mixSongs) s.track],
    ));
  }

  // Discover: a spread of her best songs, to look for what is new.
  final pool = [for (final s in songs.take(30)) s.track]..shuffle(random);
  plans.add(MixPlan(
    id: 'discover',
    title: 'Discover',
    subtitle: 'New songs, picked from what you love',
    seeds: pool.take(autoplaySeedCount).toList(),
    favourites: const [],
    isDiscover: true,
  ));
  return plans;
}

/// The songs of a finished mix, from what YouTube Music's radio answered.
///
/// A Daily Mix is new songs like hers with one of her own favourites after
/// every four. Discover is only songs she doesn't know. Songs she keeps
/// skipping ([taste.rejected]) are never in either.
List<Track> assembleMix(MixPlan plan, List<Track> radio, Taste taste) {
  if (plan.isDiscover) {
    return freshRadioTracks(
      radio,
      known: {...taste.known, ...taste.rejected},
      max: discoverSongs,
    );
  }

  final fresh = freshRadioTracks(
    radio,
    known: taste.rejected,
    max: mixNewSongs,
  );
  final used = {for (final t in fresh) t.id};
  final favourites = <Track>[
    for (final t in plan.favourites)
      if (!taste.rejected.contains(t.id) && used.add(t.id)) t,
  ].take(mixFavouriteSongs).toList();

  final mixed = <Track>[];
  var next = 0;
  for (var i = 0; i < fresh.length; i++) {
    mixed.add(fresh[i]);
    if ((i + 1) % 4 == 0 && next < favourites.length) {
      mixed.add(favourites[next++]);
    }
  }
  // Left-over favourites (when there are few new songs) go to the end.
  mixed.addAll(favourites.skip(next));
  return mixed;
}
