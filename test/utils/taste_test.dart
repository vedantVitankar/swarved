import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:swarved/models/early_skip.dart';
import 'package:swarved/models/listen_entry.dart';
import 'package:swarved/models/playlist.dart';
import 'package:swarved/models/playlist_item.dart';
import 'package:swarved/models/track.dart';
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

    test('three Daily Mixes and Discover, each Daily Mix with its own artists', () {
      final plans = planMixes(twelve(), random: Random(1));
      expect(plans.map((p) => p.id), ['mix1', 'mix2', 'mix3', 'discover']);
      expect(plans.map((p) => p.title), ['Daily Mix 1', 'Daily Mix 2', 'Daily Mix 3', 'Discover']);

      final artistsOf = [
        for (final plan in plans.take(3))
          {for (final t in plan.favourites) primaryArtist(t.artist)},
      ];
      // No artist is in two mixes.
      final all = artistsOf.expand((a) => a).toList();
      expect(all.toSet().length, all.length);
    });

    test('a mix is asked about at most six of its songs, and keeps them all as favourites', () {
      final plans = planMixes(twelve(), random: Random(1));
      for (final plan in plans.take(3)) {
        expect(plan.seeds.length <= 6, isTrue);
        expect(plan.favourites.length >= plan.seeds.length, isTrue);
      }
    });

    test('Discover is asked about six of her best songs and has no favourites', () {
      final discover = planMixes(twelve(), random: Random(1)).last;
      expect(discover.isDiscover, isTrue);
      expect(discover.seeds.length, 6);
      expect(discover.favourites, isEmpty);
    });

    test('with only two artists there are two Daily Mixes', () {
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
        for (var i = 0; i < 24; i++) _yt('song${i.toString().padLeft(7, '0')}', artist: 'Artist ${i % 12}'),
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
}
