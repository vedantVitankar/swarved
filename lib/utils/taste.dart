import 'dart:math';

import '../models/daily_mix.dart';
import '../models/early_skip.dart';
import '../models/listen_entry.dart';
import '../models/playlist.dart';
import '../models/track.dart';
import 'artist_match.dart';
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
/// left out. [blocked] songs ("Don't play this") are rejected outright, and so
/// are all songs of an artist that [artistBlocked] says is blocked.
Taste buildTaste({
  required List<Playlist> playlists,
  required List<ListenEntry> log,
  required List<EarlySkip> skips,
  required DateTime now,
  Iterable<String> blocked = const [],
  bool Function(String artist)? artistBlocked,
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
  // Songs she keeps skipping, and songs she said "Don't play this" to.
  final rejected = <String>{...heavilySkippedIds(skips, now), ...blocked};
  for (final entry in byId.entries) {
    final acc = entry.value;
    final track = acc.track;
    final score = min(acc.playlists, _playlistCap) +
        min(acc.listens, _listenCap) -
        min(acc.skips, _skipCap);
    if (acc.skips > 0 && score <= 0) rejected.add(entry.key);
    if (track != null && artistBlocked != null && artistBlocked(track.artist)) {
      rejected.add(entry.key);
    }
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

/// How many Daily Mixes Home offers (and "New for you" besides).
const int dailyMixCount = 4;

/// A playlist needs at least this many YouTube songs she doesn't skip to make
/// a mix.
const int minPlaylistMixSongs = 5;

const _activityHalfLifeDays = 14.0;
const _activityWindowDays = 30.0;

/// The mixes to make from [taste], in the order they are shown: up to
/// [dailyMixCount] Daily Mixes, then "New for you". Empty when she doesn't
/// know enough songs yet.
///
/// Each Daily Mix comes from one of her playlists, so it stays in that
/// playlist's style. When fewer playlists qualify, the rest are made from her
/// artists. [playlists] and [log] are what the choice is made from, [now] the
/// moment; [random] is for tests.
List<MixPlan> planMixes(
  Taste taste, {
  List<Playlist> playlists = const [],
  List<ListenEntry> log = const [],
  DateTime? now,
  Random? random,
}) {
  if (taste.songs.length < minTasteSongs) return const [];

  final fromPlaylists = planPlaylistMixes(
    taste,
    playlists: playlists,
    log: log,
    now: now ?? DateTime.now(),
    count: dailyMixCount,
    random: random,
  );
  final missing = dailyMixCount - fromPlaylists.length;
  final fromArtists =
      missing > 0 ? planArtistMixes(taste, count: missing) : const <MixPlan>[];
  return [...fromPlaylists, ...fromArtists, planNewForYou(taste, random)];
}

/// Up to [count] mixes, each from one of her playlists (not Liked songs),
/// chosen at random with a lean towards the ones she has played lately. A
/// playlist is asked about six of its songs she likes best, and its own songs
/// are what the mix mixes in. Playlists with fewer than
/// [minPlaylistMixSongs] usable YouTube songs are left out.
List<MixPlan> planPlaylistMixes(
  Taste taste, {
  required List<Playlist> playlists,
  required List<ListenEntry> log,
  required DateTime now,
  int count = dailyMixCount,
  Random? random,
}) {
  final byId = {for (final song in taste.songs) song.track.id: song};

  // How much of each song she played lately: the lean towards a playlist.
  final lately = <String, double>{};
  for (final entry in log) {
    final age = _ageDays(entry.playedAt, now);
    if (age > _activityWindowDays || !byId.containsKey(entry.trackPath)) {
      continue;
    }
    final heard = (entry.listened.inSeconds / 180).clamp(0.0, 1.0);
    lately[entry.trackPath] = (lately[entry.trackPath] ?? 0) +
        (0.5 + heard) * _decay(age, _activityHalfLifeDays);
  }

  final candidates = <_PlaylistCandidate>[];
  for (final playlist in playlists) {
    if (playlist.deletedAt != null || playlist.id == Playlist.likedId) continue;
    final name = playlist.name.trim();
    if (name.isEmpty) continue;

    final songs = <TasteSong>[];
    final seen = <String>{};
    for (final item in playlist.items) {
      final song = byId[item.key];
      if (song != null && seen.add(item.key)) songs.add(song);
    }
    if (songs.length < minPlaylistMixSongs) continue;
    songs.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      return byScore != 0 ? byScore : a.track.id.compareTo(b.track.id);
    });
    final played = songs.fold(0.0, (sum, s) => sum + (lately[s.track.id] ?? 0));
    candidates.add(_PlaylistCandidate(
      id: playlist.id,
      name: name,
      songs: songs,
      weight: 1 + played,
    ));
  }
  if (candidates.isEmpty) return const [];

  // A random pick that leans towards the heavier ones, without repeats:
  // each gets a random key that is bigger for a bigger weight.
  final rng = random ?? Random();
  final keyed = [
    for (final candidate in candidates)
      (candidate, pow(1 - rng.nextDouble(), 1 / candidate.weight).toDouble()),
  ]..sort((a, b) => b.$2.compareTo(a.$2));

  return [
    for (final (candidate, _) in keyed.take(count))
      MixPlan(
        id: 'pl-${candidate.id}',
        title: 'Daily Mix · ${candidate.name}',
        subtitle: _artistsLine(candidate.songs),
        seeds: [
          for (final s in candidate.songs.take(autoplaySeedCount)) s.track,
        ],
        favourites: [for (final s in candidate.songs) s.track],
      ),
  ];
}

class _PlaylistCandidate {
  const _PlaylistCandidate({
    required this.id,
    required this.name,
    required this.songs,
    required this.weight,
  });

  final String id;
  final String name;
  final List<TasteSong> songs;
  final double weight;
}

/// "A, B, C and more": the artists that have the most songs among [songs].
String _artistsLine(List<TasteSong> songs) {
  final count = <String, int>{};
  final names = <String, String>{};
  for (final song in songs) {
    final name = primaryArtist(song.track.artist);
    if (name.isEmpty) continue;
    final key = name.toLowerCase();
    count[key] = (count[key] ?? 0) + 1;
    names.putIfAbsent(key, () => name);
  }
  final keys = count.keys.toList()
    ..sort((a, b) {
      final byCount = count[b]!.compareTo(count[a]!);
      return byCount != 0 ? byCount : a.compareTo(b);
    });
  final shown = [for (final key in keys.take(3)) names[key]!];
  return keys.length > 3 ? '${shown.join(', ')} and more' : shown.join(', ');
}

/// Up to [count] mixes made from her artists: her artists are dealt out to
/// the mixes in turn, so each has its own, and each is named after its best
/// artist. Used when she has too few playlists to make all the mixes from.
List<MixPlan> planArtistMixes(Taste taste, {required int count}) {
  final songs = taste.songs;
  if (songs.isEmpty || count < 1) return const [];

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

  final groups = List.generate(count, (_) => <String>[]);
  for (var i = 0; i < artists.length; i++) {
    groups[i % count].add(artists[i]);
  }

  final plans = <MixPlan>[];
  for (final group in groups) {
    if (group.isEmpty) continue;
    final mixSongs = [for (final key in group) ...byArtist[key]!]
      ..sort((a, b) => b.score.compareTo(a.score));
    final shown = [for (final key in group.take(3)) names[key]!];
    plans.add(MixPlan(
      id: 'mix${plans.length + 1}',
      title: 'Daily Mix · ${shown.first}',
      subtitle: group.length > 3 ? '${shown.join(', ')} and more' : shown.join(', '),
      seeds: [for (final s in mixSongs.take(autoplaySeedCount)) s.track],
      favourites: [for (final s in mixSongs) s.track],
    ));
  }
  return plans;
}

/// "New for you": a spread of her best songs, to look for what is new.
MixPlan planNewForYou(Taste taste, Random? random) {
  final pool = [for (final s in taste.songs.take(30)) s.track]..shuffle(random);
  return MixPlan(
    id: 'discover',
    title: 'New for you',
    subtitle: "Songs you haven't heard, from what you love",
    seeds: pool.take(autoplaySeedCount).toList(),
    favourites: const [],
    isDiscover: true,
  );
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

/// One artist as her taste shows them: the songs she likes by them, added up.
class TasteArtist {
  const TasteArtist({
    required this.name,
    required this.score,
    required this.songCount,
  });

  /// The name as YouTube Music spells it.
  final String name;
  final double score;
  final int songCount;
}

/// Her best artists, best first. A song counts for the artist named first on
/// it. Songs that are rejected (skipped, blocked) are not in [Taste.songs],
/// so they don't count.
List<TasteArtist> topArtists(Taste taste, {int limit = 10}) {
  final byKey = <String, _ArtistAcc>{};
  for (final song in taste.songs) {
    final name = primaryArtist(song.track.artist);
    final key = artistKey(name);
    if (key.isEmpty) continue;
    final acc = byKey.putIfAbsent(key, () => _ArtistAcc(name));
    acc.score += song.score;
    acc.songs++;
  }
  final artists = [
    for (final acc in byKey.values)
      TasteArtist(name: acc.name, score: acc.score, songCount: acc.songs),
  ]..sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      return byScore != 0 ? byScore : a.name.compareTo(b.name);
    });
  return artists.take(limit).toList();
}

class _ArtistAcc {
  _ArtistAcc(this.name);
  final String name;
  double score = 0;
  int songs = 0;
}

/// A song's name and artist, as far as the app has seen them.
class SongName {
  const SongName({required this.title, required this.artist});
  final String title;
  final String artist;
}

/// The title and artist of every YouTube song in her playlists and listening
/// log, by id ("yt:<videoId>"). The skip log keeps only ids, so this is how
/// a song she keeps skipping gets a name on the taste page. A playlist's own
/// line wins over the log's.
Map<String, SongName> knownSongNames({
  required List<Playlist> playlists,
  required List<ListenEntry> log,
}) {
  final names = <String, SongName>{};
  for (final entry in log) {
    if (_youtubeId(entry.trackPath) == null || entry.title.isEmpty) continue;
    names[entry.trackPath] = SongName(title: entry.title, artist: entry.artist);
  }
  for (final playlist in playlists) {
    if (playlist.deletedAt != null) continue;
    for (final item in playlist.items) {
      if (_youtubeId(item.key) == null || item.title.isEmpty) continue;
      names[item.key] = SongName(title: item.title, artist: item.artist);
    }
  }
  return names;
}

// ---------------------------------------------------------------------------
// On repeat, Throwback and the mix for her usual hour. They are made from her
// listening log alone.

/// "Lately" is this many days.
const int onRepeatDays = 30;

/// How many songs On repeat and Throwback hold, at most.
const int personalMixSongs = 30;

/// A personal mix needs at least this many songs to be worth showing.
const int minPersonalMixSongs = 5;

/// A song needs this many plays to count as "on repeat" or "a throwback".
const int minPlaysForPersonalMix = 2;

/// Throwback is drawn at random from this many of her best older songs, so
/// pressing Refresh brings a different set.
const int _throwbackPool = 60;

/// How far back her usual hour is looked for, and how much listening that
/// needs before it is trusted.
const int timeMixWindowDays = 60;
const int minTimeMixPlays = 20;

/// The part of the day with the most listening must hold at least this share
/// of it for the pattern to count as clear.
const double timeMixMinShare = 0.4;

/// The parts of her day.
enum DayPart { morning, afternoon, evening, night }

/// 5 to 11 is morning, 12 to 16 afternoon, 17 to 21 evening, the rest night.
DayPart dayPartOf(int hour) {
  if (hour >= 5 && hour < 12) return DayPart.morning;
  if (hour >= 12 && hour < 17) return DayPart.afternoon;
  if (hour >= 17 && hour < 22) return DayPart.evening;
  return DayPart.night;
}

double _heardWeight(ListenEntry entry) =>
    0.5 + (entry.listened.inSeconds / 180).clamp(0.0, 1.0);

class _Plays {
  double weight = 0;
  int count = 0;
}

/// The songs of [plays] that were played at least [minPlaysForPersonalMix]
/// times, most listened first.
List<Track> _rankedByPlays(Map<String, _Plays> plays, Map<String, Track> byId) {
  final ids = [
    for (final entry in plays.entries)
      if (entry.value.count >= minPlaysForPersonalMix) entry.key,
  ]..sort((a, b) {
      final byWeight = plays[b]!.weight.compareTo(plays[a]!.weight);
      return byWeight != 0 ? byWeight : a.compareTo(b);
    });
  return [for (final id in ids) byId[id]!];
}

/// "On repeat": the songs she has played most in the last [onRepeatDays]
/// days, each at least [minPlaysForPersonalMix] times. Null when fewer than
/// [minPersonalMixSongs] qualify. No server is asked: these are her own songs.
DailyMix? planOnRepeat(
  Taste taste, {
  required List<ListenEntry> log,
  required DateTime now,
}) {
  final byId = {for (final s in taste.songs) s.track.id: s.track};
  final plays = <String, _Plays>{};
  for (final entry in log) {
    if (!byId.containsKey(entry.trackPath)) continue;
    if (_ageDays(entry.playedAt, now) > onRepeatDays) continue;
    final p = plays.putIfAbsent(entry.trackPath, _Plays.new);
    p.weight += _heardWeight(entry);
    p.count++;
  }
  final ranked = _rankedByPlays(plays, byId);
  if (ranked.length < minPersonalMixSongs) return null;
  return DailyMix(
    id: 'on-repeat',
    title: 'On repeat',
    subtitle: 'What you have played the most lately',
    tracks: ranked.take(personalMixSongs).toList(),
  );
}

/// "Throwback": songs she played a lot before the last [onRepeatDays] days
/// and has not played since. A random set from her [_throwbackPool] best, so
/// Refresh brings another. Null when fewer than [minPersonalMixSongs] qualify.
DailyMix? planThrowback(
  Taste taste, {
  required List<ListenEntry> log,
  required DateTime now,
  Random? random,
}) {
  final byId = {for (final s in taste.songs) s.track.id: s.track};
  final lately = <String>{};
  final older = <String, _Plays>{};
  for (final entry in log) {
    if (!byId.containsKey(entry.trackPath)) continue;
    if (_ageDays(entry.playedAt, now) <= onRepeatDays) {
      lately.add(entry.trackPath);
      continue;
    }
    final p = older.putIfAbsent(entry.trackPath, _Plays.new);
    p.weight += _heardWeight(entry);
    p.count++;
  }
  older.removeWhere((id, _) => lately.contains(id));
  final ranked = _rankedByPlays(older, byId);
  if (ranked.length < minPersonalMixSongs) return null;
  final pool = ranked.take(_throwbackPool).toList()..shuffle(random);
  return DailyMix(
    id: 'throwback',
    title: 'Throwback',
    subtitle: 'Songs you loved, from a while back',
    tracks: pool.take(personalMixSongs).toList(),
  );
}

/// The mix for her usual hour: when most of her listening in the last
/// [timeMixWindowDays] days falls in one part of the day (at least
/// [timeMixMinShare] of it), the songs she plays then, plus what YouTube
/// Music's radio finds like them. Named "Your evening mix" and so on. Null
/// without enough listening, without a clear part of the day, or with fewer
/// than [minPersonalMixSongs] songs in it.
MixPlan? planTimeMix(
  Taste taste, {
  required List<ListenEntry> log,
  required DateTime now,
}) {
  final byId = {for (final s in taste.songs) s.track.id: s};
  final weight = {for (final part in DayPart.values) part: 0.0};
  final perPart = {
    for (final part in DayPart.values) part: <String, _Plays>{},
  };
  var total = 0.0;
  var plays = 0;
  for (final entry in log) {
    if (!byId.containsKey(entry.trackPath)) continue;
    if (_ageDays(entry.playedAt, now) > timeMixWindowDays) continue;
    final part = dayPartOf(entry.playedAt.toLocal().hour);
    final w = _heardWeight(entry);
    weight[part] = weight[part]! + w;
    total += w;
    plays++;
    final p = perPart[part]!.putIfAbsent(entry.trackPath, _Plays.new);
    p.weight += w;
    p.count++;
  }
  if (plays < minTimeMixPlays || total <= 0) return null;

  var best = DayPart.values.first;
  for (final part in DayPart.values) {
    if (weight[part]! > weight[best]!) best = part;
  }
  if (weight[best]! / total < timeMixMinShare) return null;

  final inPart = perPart[best]!;
  final ids = inPart.keys.toList()
    ..sort((a, b) {
      final byWeight = inPart[b]!.weight.compareTo(inPart[a]!.weight);
      return byWeight != 0 ? byWeight : a.compareTo(b);
    });
  if (ids.length < minPersonalMixSongs) return null;
  final songs = [for (final id in ids) byId[id]!];
  return MixPlan(
    id: 'time-${best.name}',
    title: 'Your ${best.name} mix',
    subtitle: _artistsLine(songs),
    seeds: [for (final s in songs.take(autoplaySeedCount)) s.track],
    favourites: [for (final s in songs) s.track],
  );
}
