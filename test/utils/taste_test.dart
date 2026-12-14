import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:swarved/models/early_skip.dart';
import 'package:swarved/models/listen_entry.dart';
import 'package:swarved/models/playlist.dart';
import 'package:swarved/models/playlist_item.dart';
import 'package:swarved/models/track.dart';
import 'package:swarved/utils/autoplay.dart';
import 'package:swarved/utils/taste.dart';

final _now = DateTime.utc(2026, 12, 1, 12);

Track _yt(String id, {String artist = 'Artist'}) => Track.youtube(
      videoId: id,
      title: 'Song $id',
      artist: artist,
      duration: const Duration(seconds: 200),
    );

Track _local(String path) => Track(
      filePath: path,
      title: 'Local',
      artist: 'Her',
      album: '',
      duration: const Duration(seconds: 200),
      folder: 'Music',
    );

Playlist _playlist(String id, List<Track> tracks, {PlaylistKind? kind, DateTime? deletedAt}) {
  return Playlist(
    id: id,
    name: id,
    kind: kind ?? (id == Playlist.likedId ? PlaylistKind.liked : PlaylistKind.user),
    items: [for (final t in tracks) PlaylistItem.fromTrack(t, addedAt: _now)],
    createdAt: _now,
    updatedAt: _now,
    deletedAt: deletedAt,
  );
}

ListenEntry _listen(String id, int seconds, {int daysAgo = 0, String artist = 'Artist'}) =>
    ListenEntry(
      trackPath: 'yt:$id',
      title: 'Song $id',
      artist: artist,
      playedAt: _now.subtract(Duration(days: daysAgo)),
      listened: Duration(seconds: seconds),
    );

EarlySkip _skip(String id, {int daysAgo = 0}) =>
    EarlySkip(trackId: 'yt:$id', at: _now.subtract(Duration(days: daysAgo)));

Taste _taste({
  List<Playlist> playlists = const [],
  List<ListenEntry> log = const [],
  List<EarlySkip> skips = const [],
}) =>
    buildTaste(playlists: playlists, log: log, skips: skips, now: _now);

List<String> _ids(Iterable<Track> tracks) => [for (final t in tracks) t.id];

double _scoreOf(Taste taste, String id) =>
    taste.songs.firstWhere((s) => s.track.id == 'yt:$id').score;

void main() {
  group('buildTaste', () {
    test('a liked song scores more than one in a playlist, more than one played once', () {
      final taste = _taste(
        playlists: [
          _playlist(Playlist.likedId, [_yt('liked00001')]),
          _playlist('pl_1', [_yt('inlist0001')]),
        ],
        log: [_listen('played0001', 120)],
      );
      final liked = _scoreOf(taste, 'liked00001');
      final listed = _scoreOf(taste, 'inlist0001');
      final played = _scoreOf(taste, 'played0001');
      expect(liked > listed, isTrue);
      expect(listed > played, isTrue);
      expect(_ids(taste.songs.map((s) => s.track)).first, 'yt:liked00001');
    });

    test('a song in several playlists counts more, up to a limit', () {
      final one = _taste(playlists: [_playlist('a', [_yt('song0000001')])]);
      final many = _taste(playlists: [
        for (var i = 0; i < 10; i++) _playlist('p$i', [_yt('song0000001')]),
      ]);
      expect(_scoreOf(many, 'song0000001') > _scoreOf(one, 'song0000001'), isTrue);
      expect(_scoreOf(many, 'song0000001') <= 6.0 + 1e-9, isTrue);
    });

    test('listening longer counts more, and an old play counts less than a new one', () {
      final taste = _taste(log: [
        _listen('short000001', 35),
        _listen('long0000001', 200),
        _listen('old00000001', 200, daysAgo: 90),
      ]);
      expect(_scoreOf(taste, 'long0000001') > _scoreOf(taste, 'short000001'), isTrue);
      expect(_scoreOf(taste, 'long0000001') > _scoreOf(taste, 'old00000001'), isTrue);
    });

    test('plays of one song add up, up to a limit', () {
      final taste = _taste(log: [for (var i = 0; i < 40; i++) _listen('song0000001', 200)]);
      expect(_scoreOf(taste, 'song0000001') <= 5.0 + 1e-9, isTrue);
    });

    test('an early skip counts against a song', () {
      final plain = _taste(playlists: [_playlist('a', [_yt('song0000001')])]);
      final skipped = _taste(
        playlists: [_playlist('a', [_yt('song0000001')])],
        skips: [_skip('song0000001')],
      );
      expect(_scoreOf(skipped, 'song0000001') < _scoreOf(plain, 'song0000001'), isTrue);
    });

    test('a song she skips more than she likes leaves the list and is rejected', () {
      final taste = _taste(
        log: [_listen('song0000001', 40)],
        skips: [for (var i = 0; i < 4; i++) _skip('song0000001')],
      );
      expect(taste.songs, isEmpty);
      expect(taste.rejected.contains('yt:song0000001'), isTrue);
      expect(taste.known.contains('yt:song0000001'), isTrue);
    });

    test('a liked song survives one early skip', () {
      final taste = _taste(
        playlists: [_playlist(Playlist.likedId, [_yt('song0000001')])],
        skips: [_skip('song0000001')],
      );
      expect(_ids(taste.songs.map((s) => s.track)), ['yt:song0000001']);
    });

    test('an old skip fades', () {
      final recent = _taste(
        playlists: [_playlist('a', [_yt('song0000001')])],
        skips: [_skip('song0000001')],
      );
      final old = _taste(
        playlists: [_playlist('a', [_yt('song0000001')])],
        skips: [_skip('song0000001', daysAgo: 100)],
      );
      expect(_scoreOf(old, 'song0000001') > _scoreOf(recent, 'song0000001'), isTrue);
    });

    test('local songs and deleted playlists are left out', () {
      final taste = _taste(
        playlists: [
          _playlist('a', [_local('/m/x.mp3'), _yt('keep0000001')]),
          _playlist('gone', [_yt('gone0000001')], deletedAt: _now),
        ],
        log: [
          ListenEntry(
            trackPath: '/m/x.mp3',
            title: 'Local',
            artist: 'Her',
            playedAt: _now,
            listened: const Duration(seconds: 100),
          ),
        ],
      );
      expect(_ids(taste.songs.map((s) => s.track)), ['yt:keep0000001']);
      expect(taste.known, {'yt:keep0000001'});
    });

    test('a song only in the log is still a song she can be offered', () {
      final taste = _taste(log: [_listen('played0001', 100, artist: 'Someone')]);
      final track = taste.songs.single.track;
      expect(track.id, 'yt:played0001');
      expect(track.title, 'Song played0001');
      expect(track.artist, 'Someone');
      expect(track.artworkUrl, startsWith('https://i.ytimg.com/vi/played0001'));
    });

    test('the best song comes first, and ties are in a fixed order', () {
      final a = _taste(playlists: [_playlist('a', [_yt('bbbbbbbbbbb'), _yt('aaaaaaaaaaa')])]);
      expect(_ids(a.songs.map((s) => s.track)), ['yt:aaaaaaaaaaa', 'yt:bbbbbbbbbbb']);
    });

    test('with nothing there is no taste', () {
      final taste = _taste();
      expect(taste.songs, isEmpty);
      expect(taste.rejected, isEmpty);
      expect(taste.known, isEmpty);
    });
  });

  group('heavilySkippedIds', () {
    test('three early skips in a month is "less like this"', () {
      final skips = [for (var i = 0; i < 3; i++) _skip('song0000001', daysAgo: i)];
      expect(heavilySkippedIds(skips, _now), {'yt:song0000001'});
    });

    test('two is not enough', () {
      final skips = [_skip('song0000001'), _skip('song0000001')];
      expect(heavilySkippedIds(skips, _now), isEmpty);
    });

    test('skips older than a month do not count', () {
      final skips = [for (var i = 0; i < 5; i++) _skip('song0000001', daysAgo: 40 + i)];
      expect(heavilySkippedIds(skips, _now), isEmpty);
    });

    test('songs are counted separately', () {
      final skips = [
        _skip('aaaaaaaaaaa'),
        _skip('bbbbbbbbbbb'),
        _skip('aaaaaaaaaaa'),
        _skip('bbbbbbbbbbb'),
      ];
      expect(heavilySkippedIds(skips, _now), isEmpty);
    });
  });

  // Twelve YouTube songs by four artists, best first.
  Taste twelve() {
    final tracks = <Track>[];
    for (var i = 0; i < 12; i++) {
      tracks.add(_yt('song${i.toString().padLeft(7, '0')}', artist: 'Artist ${i % 4}'));
    }
    return _taste(playlists: [_playlist(Playlist.likedId, tracks)]);
  }

  group('planMixes', () {
    test('too few songs means no mixes', () {
      final few = _taste(playlists: [
        _playlist(Playlist.likedId, [for (var i = 0; i < 7; i++) _yt('song${i.toString().padLeft(7, '0')}')]),
      ]);
      expect(planMixes(few), isEmpty);
    });

    test('with no playlists the Daily Mixes come from her artists, and New for you follows', () {
      final plans = planMixes(twelve(), random: Random(1));
      expect(plans.map((p) => p.id), ['mix1', 'mix2', 'mix3', 'mix4', 'discover']);
      expect(plans.take(4).every((p) => p.title.startsWith('Daily Mix · Artist ')), isTrue);
      expect(plans.last.title, 'New for you');

      final artistsOf = [
        for (final plan in plans.take(4))
          {for (final t in plan.favourites) primaryArtist(t.artist)},
      ];
      // No artist is in two mixes.
      final all = artistsOf.expand((a) => a).toList();
      expect(all.toSet().length, all.length);
    });

    test('a mix is asked about at most six of its songs, and keeps them all as favourites', () {
      final plans = planMixes(twelve(), random: Random(1));
      for (final plan in plans.take(4)) {
        expect(plan.seeds.length <= 6, isTrue);
        expect(plan.favourites.length >= plan.seeds.length, isTrue);
      }
    });

    test('New for you is asked about six of her best songs and has no favourites', () {
      final discover = planMixes(twelve(), random: Random(1)).last;
      expect(discover.isDiscover, isTrue);
      expect(discover.seeds.length, 6);
      expect(discover.favourites, isEmpty);
    });

    test('with only two artists and no playlists there are two Daily Mixes', () {
      final tracks = [
        for (var i = 0; i < 10; i++) _yt('song${i.toString().padLeft(7, '0')}', artist: 'Artist ${i % 2}'),
      ];
      final plans = planMixes(
        _taste(playlists: [_playlist(Playlist.likedId, tracks)]),
        random: Random(1),
      );
      expect(plans.map((p) => p.id), ['mix1', 'mix2', 'discover']);
    });

    test('the subtitle names the artists, with "and more" for many', () {
      final tracks = [
        for (var i = 0; i < 40; i++) _yt('song${i.toString().padLeft(7, '0')}', artist: 'Artist ${i % 20}'),
      ];
      final plans = planMixes(
        _taste(playlists: [_playlist(Playlist.likedId, tracks)]),
        random: Random(1),
      );
      expect(plans.first.subtitle.endsWith(' and more'), isTrue);
    });

    test('the first of several artists is who the song is by', () {
      expect(primaryArtist('Max Winfield, Jessica Hammond'), 'Max Winfield');
      expect(primaryArtist('  Solo  '), 'Solo');
    });
  });

  // Playlists of YouTube songs by different artists: [id], [name], [count].
  Playlist userList(String id, String name, int count, {String artistBase = 'Band', int offset = 0}) =>
      Playlist(
        id: id,
        name: name,
        kind: PlaylistKind.user,
        items: [
          for (var i = 0; i < count; i++)
            PlaylistItem.fromTrack(
              _yt('${id.padRight(4, 'x')}${(i + offset).toString().padLeft(7, '0')}',
                  artist: '$artistBase ${i % 3}'),
              addedAt: _now,
            ),
        ],
        createdAt: _now,
        updatedAt: _now,
      );

  Taste tasteOf(List<Playlist> lists, {List<ListenEntry> log = const [], List<EarlySkip> skips = const []}) =>
      _taste(playlists: lists, log: log, skips: skips);

  List<MixPlan> playlistPlans(List<Playlist> lists,
          {List<ListenEntry> log = const [], int seed = 1, int count = 4, List<EarlySkip> skips = const []}) =>
      planPlaylistMixes(
        tasteOf(lists, log: log, skips: skips),
        playlists: lists,
        log: log,
        now: _now,
        count: count,
        random: Random(seed),
      );

  group('planPlaylistMixes', () {
    test('a mix comes from one of her playlists and is named after it', () {
      final lists = [userList('spnh', 'Spanish', 8), userList('hhop', 'Hip hop', 8, artistBase: 'MC')];
      final plans = playlistPlans(lists);
      expect(plans.map((p) => p.id).toSet(), {'pl-spnh', 'pl-hhop'});
      for (final plan in plans) {
        expect(plan.title, 'Daily Mix · ${plan.id == 'pl-spnh' ? 'Spanish' : 'Hip hop'}');
      }
    });

    test('a mix keeps to its own playlist: its seeds and favourites are only that playlist\'s songs', () {
      final spanish = userList('spnh', 'Spanish', 8);
      final hiphop = userList('hhop', 'Hip hop', 8, artistBase: 'MC');
      final plans = playlistPlans([spanish, hiphop]);
      final mine = {for (final i in spanish.items) i.key};
      final plan = plans.firstWhere((p) => p.id == 'pl-spnh');
      expect(plan.favourites.every((t) => mine.contains(t.id)), isTrue);
      expect(plan.seeds.every((t) => mine.contains(t.id)), isTrue);
      expect(plan.favourites.length, 8);
      expect(plan.seeds.length, 6);
      expect(plan.isDiscover, isFalse);
    });

    test('the seeds are the songs of the playlist she likes best', () {
      final list = userList('spnh', 'Spanish', 8);
      final best = list.items.last.key;
      final log = [for (var i = 0; i < 6; i++) _listen(best.substring(3), 200)];
      final plan = playlistPlans([list], log: log).single;
      expect(plan.seeds.first.id, best);
      expect(plan.favourites.first.id, best);
    });

    test('at most four are made, from more playlists, and Liked songs is never one', () {
      final lists = [
        _playlist(Playlist.likedId, [for (var i = 0; i < 10; i++) _yt('likd${i.toString().padLeft(7, '0')}')]),
        for (var n = 0; n < 6; n++) userList('pl$n', 'List $n', 6, offset: n * 20),
      ];
      final plans = playlistPlans(lists);
      expect(plans.length, 4);
      expect(plans.every((p) => p.id != 'pl-liked'), isTrue);
      expect(plans.map((p) => p.id).toSet().length, 4);
    });

    test('a playlist with too few songs, a deleted one and one with only local songs are left out', () {
      final lists = [
        userList('tiny', 'Tiny', 4),
        _playlist('gone', [for (var i = 0; i < 8; i++) _yt('gone${i.toString().padLeft(7, '0')}')], deletedAt: _now),
        _playlist('locl', [for (var i = 0; i < 8; i++) _local('/m/$i.mp3')]),
        userList('good', 'Good', 6, offset: 50),
      ];
      expect(playlistPlans(lists).map((p) => p.id), ['pl-good']);
    });

    test('songs she keeps skipping do not count towards the five a playlist needs, nor seed it', () {
      final list = userList('spnh', 'Spanish', 6);
      final bad = list.items.first.key;
      final skips = [for (var i = 0; i < 4; i++) EarlySkip(trackId: bad, at: _now)];
      final plan = playlistPlans([list], skips: skips).single;
      expect(plan.favourites.any((t) => t.id == bad), isFalse);
      expect(plan.seeds.any((t) => t.id == bad), isFalse);
      expect(plan.favourites.length, 5);

      final two = [for (var i = 0; i < 2; i++) list.items[i + 1].key];
      final more = [for (final id in two) for (var i = 0; i < 4; i++) EarlySkip(trackId: id, at: _now)];
      expect(playlistPlans([list], skips: [...skips, ...more]), isEmpty);
    });

    test('the subtitle names the artists with the most songs, with "and more" for many', () {
      final few = userList('spnh', 'Spanish', 6);
      expect(playlistPlans([few]).single.subtitle, 'Band 0, Band 1, Band 2');
      final many = _playlist('many', [
        for (var i = 0; i < 10; i++) _yt('many${i.toString().padLeft(7, '0')}', artist: 'Singer $i'),
      ]);
      expect(playlistPlans([many]).single.subtitle.endsWith(' and more'), isTrue);
    });

    test('a playlist she has played lately comes up more often than one she has not', () {
      final a = userList('plaa', 'Often', 6);
      final b = userList('plbb', 'Rarely', 6, offset: 50);
      final log = [
        for (final item in a.items) for (var i = 0; i < 4; i++) _listen(item.key.substring(3), 180),
      ];
      var aPicked = 0, bPicked = 0;
      for (var seed = 0; seed < 200; seed++) {
        final plan = playlistPlans([a, b], log: log, seed: seed, count: 1).single;
        if (plan.id == 'pl-plaa') aPicked++;
        if (plan.id == 'pl-plbb') bPicked++;
      }
      expect(aPicked > bPicked * 3, isTrue, reason: '$aPicked vs $bPicked');
      expect(bPicked > 0, isTrue, reason: 'a playlist she has not played still comes up');
    });

    test('plays long ago lean less than plays this week', () {
      final recent = userList('plrc', 'Recent', 6);
      final old = userList('plol', 'Old', 6, offset: 50);
      final log = [
        for (final item in recent.items) _listen(item.key.substring(3), 180),
        for (final item in old.items) _listen(item.key.substring(3), 180, daysAgo: 25),
      ];
      var recentPicked = 0;
      for (var seed = 0; seed < 300; seed++) {
        final plan = playlistPlans([recent, old], log: log, seed: seed, count: 1).single;
        if (plan.id == 'pl-plrc') recentPicked++;
      }
      expect(recentPicked > 150, isTrue, reason: '$recentPicked of 300');
    });

    test('no playlists means no playlist mixes', () {
      expect(playlistPlans(const []), isEmpty);
    });
  });

  group('planMixes with playlists', () {
    test('four playlists make four Daily Mixes and New for you, with no artist mixes', () {
      final lists = [
        for (var n = 0; n < 4; n++) userList('pl$n', 'List $n', 6, offset: n * 20),
      ];
      final plans = planMixes(tasteOf(lists), playlists: lists, now: _now, random: Random(1));
      expect(plans.length, 5);
      expect(plans.take(4).every((p) => p.id.startsWith('pl-')), isTrue);
      expect(plans.last.id, 'discover');
      expect(plans.last.title, 'New for you');
    });

    test('with two playlists the other two come from her artists', () {
      final lists = [
        userList('plaa', 'Spanish', 6),
        userList('plbb', 'Hip hop', 6, artistBase: 'MC', offset: 50),
      ];
      final plans = planMixes(tasteOf(lists), playlists: lists, now: _now, random: Random(1));
      expect(plans.map((p) => p.id.startsWith('pl-') ? 'playlist' : p.id).toList(),
          ['playlist', 'playlist', 'mix1', 'mix2', 'discover']);
      expect(plans[2].title, startsWith('Daily Mix · '));
    });

    test('too few songs known means no mixes at all, whatever the playlists', () {
      final lists = [userList('plaa', 'Spanish', 6)];
      expect(planMixes(tasteOf(lists), playlists: lists, now: _now), isEmpty);
    });
  });

  group('assembleMix', () {
    MixPlan plan({bool discover = false, List<Track>? favourites}) => MixPlan(
          id: discover ? 'discover' : 'mix1',
          title: discover ? 'Discover' : 'Daily Mix 1',
          subtitle: '',
          seeds: const [],
          favourites: favourites ?? [for (var i = 0; i < 8; i++) _yt('fav${i.toString().padLeft(8, '0')}')],
          isDiscover: discover,
        );

    List<Track> radio(int count) =>
        [for (var i = 0; i < count; i++) _yt('new${i.toString().padLeft(8, '0')}')];

    test('one of her own favourites follows every four new songs', () {
      final mixed = assembleMix(plan(), radio(12), _taste());
      // 12 new songs and 6 favourites: three between them, three at the end.
      expect(mixed.length, 12 + 6);
      expect(mixed[4].id.startsWith('yt:fav'), isTrue);
      expect(mixed[9].id.startsWith('yt:fav'), isTrue);
      expect(mixed[14].id.startsWith('yt:fav'), isTrue);
      expect(mixed.skip(15).every((t) => t.id.startsWith('yt:fav')), isTrue);
      expect(mixed[0].id.startsWith('yt:new'), isTrue);
    });

    test('a mix brings at most 24 new songs and 6 favourites', () {
      final mixed = assembleMix(plan(), radio(40), _taste());
      expect(mixed.where((t) => t.id.startsWith('yt:new')).length, 24);
      expect(mixed.where((t) => t.id.startsWith('yt:fav')).length, 6);
    });

    test('with few new songs the favourites that are left come at the end', () {
      final mixed = assembleMix(plan(), radio(2), _taste());
      expect(mixed.length, 2 + 6);
      expect(mixed.take(2).every((t) => t.id.startsWith('yt:new')), isTrue);
    });

    test('a favourite already among the new songs is not twice', () {
      final favourite = _yt('new00000000');
      final mixed = assembleMix(plan(favourites: [favourite]), radio(4), _taste());
      expect(_ids(mixed).where((id) => id == 'yt:new00000000').length, 1);
    });

    test('songs she keeps skipping are in no mix', () {
      final rejected = _taste(
        log: [_listen('new00000001', 40)],
        skips: [for (var i = 0; i < 4; i++) _skip('new00000001')],
      );
      final skippedFavourite = _yt('fav00000000');
      final mixed = assembleMix(plan(favourites: [skippedFavourite, _yt('fav00000001')]), radio(8), rejected);
      expect(_ids(mixed).contains('yt:new00000001'), isFalse);
      final rejectedFav = _taste(
        log: [_listen('fav00000000', 40)],
        skips: [for (var i = 0; i < 4; i++) _skip('fav00000000')],
      );
      final mixed2 = assembleMix(plan(favourites: [skippedFavourite, _yt('fav00000001')]), radio(8), rejectedFav);
      expect(_ids(mixed2).contains('yt:fav00000000'), isFalse);
      expect(_ids(mixed2).contains('yt:fav00000001'), isTrue);
    });

    test('Discover is only songs she does not know, up to 30', () {
      final known = _taste(playlists: [_playlist('a', [_yt('new00000000'), _yt('new00000001')])]);
      final mixed = assembleMix(plan(discover: true), radio(40), known);
      expect(_ids(mixed).contains('yt:new00000000'), isFalse);
      expect(_ids(mixed).contains('yt:new00000001'), isFalse);
      expect(mixed.length, 30);
      expect(mixed.every((t) => t.id.startsWith('yt:new')), isTrue);
    });

    test('Discover leaves out a song she skipped even if it was never in a playlist', () {
      final taste = _taste(
        log: [_listen('new00000003', 35)],
        skips: [for (var i = 0; i < 4; i++) _skip('new00000003')],
      );
      final mixed = assembleMix(plan(discover: true), radio(10), taste);
      expect(_ids(mixed).contains('yt:new00000003'), isFalse);
    });
  });

  group('blocked songs ("Don\'t play this")', () {
    test('a blocked song is rejected and never a seed, however much she likes it', () {
      final taste = buildTaste(
        playlists: [
          _playlist(Playlist.likedId, [_yt('liked00001'), _yt('liked00002')]),
        ],
        log: [_listen('liked00001', 200)],
        skips: const [],
        now: _now,
        blocked: ['yt:liked00001'],
      );
      expect(taste.rejected.contains('yt:liked00001'), isTrue);
      expect(_ids(taste.songs.map((s) => s.track)), ['yt:liked00002']);
    });

    test('a blocked song is left out of a mix of new songs', () {
      final taste = buildTaste(
        playlists: [
          _playlist(Playlist.likedId, [_yt('liked00001')]),
        ],
        log: const [],
        skips: const [],
        now: _now,
        blocked: ['yt:new00000002'],
      );
      final radio = [for (var i = 0; i < 6; i++) _yt('new${i.toString().padLeft(8, '0')}')];
      final mixed = freshRadioTracks(radio, known: {...taste.known, ...taste.rejected});
      expect(_ids(mixed).contains('yt:new00000002'), isFalse);
      expect(mixed.length, 5);
    });
  });

  group('blocked artists', () {
    test('every song by a blocked artist is rejected, whoever else is credited', () {
      final taste = buildTaste(
        playlists: [
          _playlist(Playlist.likedId, [
            _yt('aaaaaaaaaaa', artist: 'Simi'),
            _yt('bbbbbbbbbbb', artist: 'Sidhu, Simi'),
            _yt('ccccccccccc', artist: 'Sidhu'),
          ]),
        ],
        log: const [],
        skips: const [],
        now: _now,
        artistBlocked: (artist) => artist.contains('Simi'),
      );
      expect(_ids(taste.songs.map((s) => s.track)), ['yt:ccccccccccc']);
      expect(taste.rejected.contains('yt:aaaaaaaaaaa'), isTrue);
      expect(taste.rejected.contains('yt:bbbbbbbbbbb'), isTrue);
    });
  });

  group('topArtists', () {
    test('adds a song to the artist named first, best first', () {
      final taste = _taste(
        playlists: [
          _playlist(Playlist.likedId, [
            _yt('aaaaaaaaaaa', artist: 'Arijit Singh'),
            _yt('bbbbbbbbbbb', artist: 'Arijit Singh, Shreya'),
            _yt('ccccccccccc', artist: 'Simi'),
          ]),
        ],
      );
      final artists = topArtists(taste);
      expect([for (final a in artists) a.name], ['Arijit Singh', 'Simi']);
      expect(artists.first.songCount, 2);
      expect(artists.first.score > artists.last.score, isTrue);
    });

    test('two spellings are one artist, and the limit holds', () {
      final taste = _taste(
        playlists: [
          _playlist(Playlist.likedId, [
            _yt('aaaaaaaaaaa', artist: 'Arijit  Singh'),
            _yt('bbbbbbbbbbb', artist: 'arijit singh'),
            _yt('ccccccccccc', artist: 'Simi'),
            _yt('ddddddddddd', artist: 'Sidhu'),
          ]),
        ],
      );
      expect(topArtists(taste).length, 3);
      expect(topArtists(taste, limit: 2).length, 2);
      expect(topArtists(taste, limit: 2).first.songCount, 2);
    });

    test('nothing known gives no artists', () {
      expect(topArtists(_taste()), isEmpty);
    });
  });

  group('knownSongNames', () {
    test('finds YouTube songs in playlists and the log, a playlist line winning', () {
      final names = knownSongNames(
        playlists: [
          _playlist('pl_1', [_yt('aaaaaaaaaaa', artist: 'From list'), _local('/m/a.mp3')]),
        ],
        log: [
          _listen('aaaaaaaaaaa', 100, artist: 'From log'),
          _listen('bbbbbbbbbbb', 100, artist: 'Logged'),
        ],
      );
      expect(names['yt:aaaaaaaaaaa']!.artist, 'From list');
      expect(names['yt:bbbbbbbbbbb']!.title, 'Song bbbbbbbbbbb');
      expect(names.length, 2);
    });

    test('a deleted playlist is ignored', () {
      final names = knownSongNames(
        playlists: [
          _playlist('pl_1', [_yt('aaaaaaaaaaa')], deletedAt: _now),
        ],
        log: const [],
      );
      expect(names, isEmpty);
    });
  });
}
