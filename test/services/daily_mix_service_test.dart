import 'package:flutter_test/flutter_test.dart';
import 'package:swarved/models/daily_mix.dart';
import 'package:swarved/models/early_skip.dart';
import 'package:swarved/models/listen_entry.dart';
import 'package:swarved/models/playlist.dart';
import 'package:swarved/models/playlist_item.dart';
import 'package:swarved/models/track.dart';
import 'package:swarved/services/daily_mix_service.dart';

class _Store implements DailyMixStore {
  StoredMixes? kept;
  int writes = 0;
  bool failRead = false;
  bool failWrite = false;

  @override
  Future<StoredMixes?> read() async {
    if (failRead) throw StateError('locked');
    return kept;
  }

  @override
  Future<void> write(StoredMixes mixes) async {
    if (failWrite) throw StateError('full');
    writes++;
    kept = mixes;
  }
}

Track _yt(String id, {String artist = 'Artist'}) => Track.youtube(
      videoId: id,
      title: 'Song $id',
      artist: artist,
      duration: const Duration(seconds: 200),
    );

String _id(int n) => 'song${n.toString().padLeft(7, '0')}';

/// Twelve liked YouTube songs by four artists.
List<Playlist> _playlists({int songs = 12}) {
  final now = DateTime.utc(2026, 12, 1);
  return [
    Playlist(
      id: Playlist.likedId,
      name: 'Liked songs',
      kind: PlaylistKind.liked,
      items: [
        for (var i = 0; i < songs; i++)
          PlaylistItem.fromTrack(_yt(_id(i), artist: 'Artist ${i % 4}'), addedAt: now),
      ],
      createdAt: now,
      updatedAt: now,
    ),
  ];
}

void main() {
  late _Store store;
  late DateTime now;
  var asked = <List<String>>[];
  bool serverDown = false;
  var playlists = _playlists();
  var skips = <EarlySkip>[];

  Future<List<Track>?> similar(List<Track> seeds) async {
    asked.add([for (final s in seeds) s.id]);
    if (serverDown) return null;
    // Thirty new songs, the same for every question.
    return [for (var i = 0; i < 30; i++) _yt('new${i.toString().padLeft(8, '0')}')];
  }

  DailyMixService make() => DailyMixService(
        store: store,
        similar: similar,
        sources: () => (playlists: playlists, log: const <ListenEntry>[], skips: skips),
        clock: () => now,
      );

  setUp(() {
    store = _Store();
    now = DateTime.utc(2026, 12, 1, 9);
    asked = [];
    serverDown = false;
    playlists = _playlists();
    skips = [];
  });

  group('DailyMixService', () {
    test('makes four Daily Mixes and New for you, and saves them', () async {
      final service = make();
      await service.ensureFresh();
      expect(service.mixes.map((m) => m.id), ['mix1', 'mix2', 'mix3', 'mix4', 'discover']);
      expect(service.loading, isFalse);
      expect(asked.length, 5);
      await service.saved;
      expect(store.kept!.day, '2026-12-01');
      expect(store.kept!.mixes.length, 5);
    });

    test('each mix has songs, and Discover has only new ones', () async {
      final service = make();
      await service.ensureFresh();
      for (final mix in service.mixes) {
        expect(mix.tracks.length >= 5, isTrue);
      }
      final discover = service.byId('discover')!;
      expect(discover.tracks.every((t) => t.id.startsWith('yt:new')), isTrue);
      expect(service.byId('nope'), isNull);
    });

    test('tells listeners when it starts and when it is done', () async {
      final service = make();
      final seen = <bool>[];
      service.addListener(() => seen.add(service.loading));
      await service.ensureFresh();
      expect(seen.first, isTrue);
      expect(seen.last, isFalse);
    });

    test('today\'s mixes are not made again', () async {
      final service = make();
      await service.ensureFresh();
      final before = asked.length;
      await service.ensureFresh();
      await service.ensureFresh();
      expect(asked.length, before);
    });

    test('tomorrow the mixes are made again', () async {
      final service = make();
      await service.ensureFresh();
      now = DateTime.utc(2026, 12, 2, 8);
      await service.ensureFresh();
      expect(asked.length, 10);
      await service.saved;
      expect(store.kept!.day, '2026-12-02');
    });

    test('refresh makes them again the same day', () async {
      final service = make();
      await service.ensureFresh();
      await service.refresh();
      expect(asked.length, 10);
    });

    test('mixes saved earlier open at once, and are kept until the day changes', () async {
      final first = make();
      await first.ensureFresh();
      await first.saved;

      final second = make();
      await second.load();
      expect(second.mixes.length, 5);
      await second.ensureFresh();
      expect(asked.length, 5, reason: 'nothing more was asked');
    });

    test('too few songs means no mixes and no questions', () async {
      playlists = _playlists(songs: 5);
      final service = make();
      await service.ensureFresh();
      expect(service.mixes, isEmpty);
      expect(asked, isEmpty);
    });

    test('too few songs is looked at again in a while, not at once', () async {
      playlists = _playlists(songs: 5);
      final service = make();
      await service.ensureFresh();
      playlists = _playlists();
      await service.ensureFresh();
      expect(service.mixes, isEmpty, reason: 'not again so soon');
      now = now.add(const Duration(minutes: 11));
      await service.ensureFresh();
      expect(service.mixes.length, 5);
    });

    test('a server that can not be reached leaves no mixes and is tried again later', () async {
      serverDown = true;
      final service = make();
      await service.ensureFresh();
      expect(service.mixes, isEmpty);
      expect(service.loading, isFalse);
      await service.saved;
      expect(store.writes, 0);

      serverDown = false;
      await service.ensureFresh();
      expect(service.mixes, isEmpty, reason: 'not again so soon');
      now = now.add(const Duration(minutes: 11));
      await service.ensureFresh();
      expect(service.mixes.length, 5);
    });

    test('yesterday\'s mixes stay when today\'s can not be made', () async {
      final service = make();
      await service.ensureFresh();
      now = DateTime.utc(2026, 12, 2, 8);
      serverDown = true;
      await service.ensureFresh();
      expect(service.mixes.length, 5);
    });

    test('songs she keeps skipping are left out of the mixes', () async {
      skips = [
        for (var i = 0; i < 4; i++)
          EarlySkip(trackId: 'yt:new00000000', at: now),
      ];
      final service = make();
      await service.ensureFresh();
      for (final mix in service.mixes) {
        expect(mix.tracks.any((t) => t.id == 'yt:new00000000'), isFalse);
      }
    });

    test('a store that can not be read or written does not stop the mixes', () async {
      store
        ..failRead = true
        ..failWrite = true;
      final service = make();
      await service.load();
      await service.ensureFresh();
      await service.saved;
      expect(service.mixes.length, 5);
    });

    test('the Daily Mixes come from her playlists when she has them', () async {
      final now = DateTime.utc(2026, 12, 1);
      playlists = [
        ..._playlists(),
        for (var n = 0; n < 2; n++)
          Playlist(
            id: 'pl$n',
            name: 'List $n',
            kind: PlaylistKind.user,
            items: [
              for (var i = 0; i < 6; i++)
                PlaylistItem.fromTrack(_yt(_id(100 + n * 10 + i), artist: 'Band $n'), addedAt: now),
            ],
            createdAt: now,
            updatedAt: now,
          ),
      ];
      final service = make();
      await service.ensureFresh();
      final titles = [for (final m in service.mixes) m.title];
      expect(titles.where((t) => t == 'Daily Mix · List 0' || t == 'Daily Mix · List 1').length, 2);
      expect(titles.last, 'New for you');
      expect(service.mixes.length, 5);
    });

    test('mixes saved the old way are shown, then made again when Home asks', () async {
      final day = '2026-12-01';
      store.kept = StoredMixes(
        day: day,
        style: 1,
        mixes: [
          DailyMix(
            id: 'mix1',
            title: 'Daily Mix 1',
            subtitle: 'Old',
            tracks: [for (var i = 0; i < 6; i++) _yt(_id(300 + i))],
          ),
        ],
      );
      final service = make();
      await service.load();
      expect(service.mixes.single.title, 'Daily Mix 1');
      await service.ensureFresh();
      expect(asked, isNotEmpty);
      expect(service.mixes.first.title.startsWith('Daily Mix · '), isTrue);
      expect(service.mixes.any((m) => m.title == 'Daily Mix 1'), isFalse);
    });

    test('mixes saved the new way for today are left alone', () async {
      store.kept = StoredMixes(
        day: '2026-12-01',
        mixes: [
          DailyMix(
            id: 'mix1',
            title: 'Daily Mix · Kept',
            subtitle: '',
            tracks: [for (var i = 0; i < 6; i++) _yt(_id(300 + i))],
          ),
        ],
      );
      final service = make();
      await service.load();
      await service.ensureFresh();
      expect(asked, isEmpty);
      expect(service.mixes.single.title, 'Daily Mix · Kept');
    });

    test('an answer with too few new songs makes no mix, however many favourites', () async {
      final service = DailyMixService(
        store: store,
        similar: (seeds) async => [_yt('new00000000'), _yt('new00000001')],
        sources: () => (playlists: playlists, log: const <ListenEntry>[], skips: skips),
        clock: () => now,
      );
      await service.ensureFresh();
      expect(service.mixes, isEmpty);
    });

    test('a song she blocked is in no mix', () async {
      final service = DailyMixService(
        store: store,
        similar: similar,
        sources: () => (playlists: playlists, log: const <ListenEntry>[], skips: skips),
        blocked: () => {'yt:new00000000', 'yt:new00000001'},
        clock: () => now,
      );
      await service.ensureFresh();
      expect(service.mixes, isNotEmpty);
      for (final mix in service.mixes) {
        final ids = [for (final t in mix.tracks) t.id];
        expect(ids.contains('yt:new00000000'), isFalse);
        expect(ids.contains('yt:new00000001'), isFalse);
      }
    });

    test('songs by a blocked artist are in no mix', () async {
      final service = DailyMixService(
        store: store,
        similar: (seeds) async => [
          for (var i = 0; i < 30; i++)
            Track.youtube(
              videoId: 'new${i.toString().padLeft(8, '0')}',
              title: 'Song $i',
              artist: i.isEven ? 'Blocked One, Friend' : 'Fine',
              duration: const Duration(seconds: 200),
            ),
        ],
        sources: () => (playlists: playlists, log: const <ListenEntry>[], skips: skips),
        artistBlocked: (artist) => artist.contains('Blocked One'),
        clock: () => now,
      );
      await service.ensureFresh();
      expect(service.mixes, isNotEmpty);
      for (final mix in service.mixes) {
        for (final t in mix.tracks) {
          if (t.id.startsWith('yt:new')) expect(t.artist, 'Fine');
        }
      }
    });
  });
}
