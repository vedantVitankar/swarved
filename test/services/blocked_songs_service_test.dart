import 'package:flutter_test/flutter_test.dart';
import 'package:swarved/models/blocked_artist.dart';
import 'package:swarved/models/blocked_song.dart';
import 'package:swarved/models/track.dart';
import 'package:swarved/services/blocked_songs_service.dart';

class _Store implements BlockedSongsStore {
  _Store([List<BlockedSong> initial = const []]) : kept = List.of(initial);

  List<BlockedSong> kept;
  List<BlockedArtist> keptArtists = [];
  int writes = 0;
  bool failRead = false;
  bool failWrite = false;

  @override
  Future<List<BlockedSong>> read() async {
    if (failRead) throw StateError('locked');
    return List.of(kept);
  }

  @override
  Future<void> write(List<BlockedSong> songs) async {
    if (failWrite) throw StateError('full');
    writes++;
    kept = songs;
  }

  @override
  Future<List<BlockedArtist>> readArtists() async {
    if (failRead) throw StateError('locked');
    return List.of(keptArtists);
  }

  @override
  Future<void> writeArtists(List<BlockedArtist> artists) async {
    if (failWrite) throw StateError('full');
    keptArtists = artists;
  }
}

Track _yt(String id) => Track.youtube(
      videoId: id,
      title: 'Song $id',
      artist: 'Artist',
      duration: const Duration(seconds: 200),
    );

Track _local() => Track(
      filePath: '/music/a.mp3',
      title: 'Local',
      artist: 'Her',
      album: '',
      duration: const Duration(seconds: 200),
      folder: 'Music',
    );

void main() {
  var minute = 0;
  DateTime clock() => DateTime.utc(2026, 12, 1, 12, minute++);
  setUp(() => minute = 0);

  group('BlockedSongsService', () {
    test('a blocked song is remembered, newest first, and saved', () async {
      final store = _Store();
      final service = BlockedSongsService(store: store, clock: clock);
      expect(service.block(_yt('aaaaaaaaaaa')), isTrue);
      expect(service.block(_yt('bbbbbbbbbbb')), isTrue);
      expect(
        [for (final s in service.songs) s.id],
        ['yt:bbbbbbbbbbb', 'yt:aaaaaaaaaaa'],
      );
      expect(service.isBlocked('yt:aaaaaaaaaaa'), isTrue);
      expect(service.ids, {'yt:aaaaaaaaaaa', 'yt:bbbbbbbbbbb'});
      await service.saved;
      expect(store.kept.length, 2);
      expect(store.kept.first.title, 'Song bbbbbbbbbbb');
    });

    test('a song already blocked, and a local song, change nothing', () async {
      final store = _Store();
      final service = BlockedSongsService(store: store, clock: clock);
      service.block(_yt('aaaaaaaaaaa'));
      await service.saved;
      final writes = store.writes;
      expect(service.block(_yt('aaaaaaaaaaa')), isFalse);
      expect(service.block(_local()), isFalse);
      await service.saved;
      expect(store.writes, writes);
      expect(service.songs.length, 1);
    });

    test(
        'unblocking takes the song off and saves; an unknown song changes nothing',
        () async {
      final store = _Store();
      final service = BlockedSongsService(store: store, clock: clock);
      service.block(_yt('aaaaaaaaaaa'));
      service.block(_yt('bbbbbbbbbbb'));
      expect(service.unblock('yt:aaaaaaaaaaa'), isTrue);
      expect(service.unblock('yt:zzzzzzzzzzz'), isFalse);
      expect(service.isBlocked('yt:aaaaaaaaaaa'), isFalse);
      await service.saved;
      expect([for (final s in store.kept) s.id], ['yt:bbbbbbbbbbb']);
    });

    test('listeners hear a change, and only a real one', () {
      final service = BlockedSongsService(store: _Store(), clock: clock);
      var heard = 0;
      service.addListener(() => heard++);
      service.block(_yt('aaaaaaaaaaa'));
      service.block(_yt('aaaaaaaaaaa'));
      service.unblock('yt:aaaaaaaaaaa');
      service.unblock('yt:aaaaaaaaaaa');
      expect(heard, 2);
    });

    test(
        'load puts back the saved list, and keeps what was blocked before it finished',
        () async {
      final saved = BlockedSong(
        id: 'yt:oldoldoldol',
        title: 'Old',
        artist: 'A',
        at: DateTime.utc(2026, 11, 1),
      );
      final service = BlockedSongsService(store: _Store([saved]), clock: clock);
      service.block(_yt('aaaaaaaaaaa'));
      await service.load();
      expect(
        [for (final s in service.songs) s.id],
        ['yt:aaaaaaaaaaa', 'yt:oldoldoldol'],
      );
      expect(service.isBlocked('yt:oldoldoldol'), isTrue);
    });

    test('load never throws, and the list stays usable', () async {
      final store = _Store()..failRead = true;
      final service = BlockedSongsService(store: store, clock: clock);
      await service.load();
      expect(service.songs, isEmpty);
      expect(service.block(_yt('aaaaaaaaaaa')), isTrue);
    });

    test('a failed save does not stop later ones or the list', () async {
      final store = _Store()..failWrite = true;
      final service = BlockedSongsService(store: store, clock: clock);
      service.block(_yt('aaaaaaaaaaa'));
      await service.saved;
      store.failWrite = false;
      service.block(_yt('bbbbbbbbbbb'));
      await service.saved;
      expect(store.kept.length, 2);
    });

    test('only the newest $maxBlockedSongs are kept', () {
      final service = BlockedSongsService(store: _Store(), clock: clock);
      for (var i = 0; i < maxBlockedSongs + 5; i++) {
        service.block(_yt('v${i.toString().padLeft(10, '0')}'));
      }
      expect(service.songs.length, maxBlockedSongs);
      expect(service.isBlocked('yt:v${'0'.padLeft(10, '0')}'), isFalse);
    });

    test('canBlock is for YouTube songs only', () {
      expect(BlockedSongsService.canBlock(_yt('aaaaaaaaaaa')), isTrue);
      expect(BlockedSongsService.canBlock(_local()), isFalse);
    });
  });

  group('blocked artists', () {
    test('a blocked artist is remembered, newest first, and saved', () async {
      final store = _Store();
      final service = BlockedSongsService(store: store, clock: clock);
      expect(service.blockArtist('Simi'), isTrue);
      expect(service.blockArtist('Arijit Singh'), isTrue);
      expect([for (final a in service.artists) a.name], ['Arijit Singh', 'Simi']);
      expect(service.artistKeys, {'simi', 'arijitsingh'});
      await service.saved;
      expect(store.keptArtists.length, 2);
    });

    test('an artist already blocked, spelled another way, or with no name changes nothing', () {
      final service = BlockedSongsService(store: _Store(), clock: clock);
      service.blockArtist('Arijit Singh');
      expect(service.blockArtist('arijit  SINGH'), isFalse);
      expect(service.blockArtist('  '), isFalse);
      expect(service.artists.length, 1);
    });

    test('a song counts for every artist credited on it', () {
      final service = BlockedSongsService(store: _Store(), clock: clock);
      service.blockArtist('Simi');
      expect(service.isArtistBlocked('Simi'), isTrue);
      expect(service.isArtistBlocked('Sidhu, Simi'), isTrue);
      expect(service.isArtistBlocked('Sidhu feat. Simi'), isTrue);
      expect(service.isArtistBlocked('Simi & Sidhu'), isTrue);
      expect(service.isArtistBlocked('Simian Mobile Disco'), isFalse);
      expect(service.isArtistBlocked('Sidhu'), isFalse);
    });

    test('leavesOut is true for a blocked song or a blocked artist, and only those', () {
      final service = BlockedSongsService(store: _Store(), clock: clock);
      final song = Track.youtube(
        videoId: 'aaaaaaaaaaa',
        title: 'T',
        artist: 'Someone',
        duration: const Duration(seconds: 200),
      );
      final other = Track.youtube(
        videoId: 'bbbbbbbbbbb',
        title: 'U',
        artist: 'Simi, Sidhu',
        duration: const Duration(seconds: 200),
      );
      expect(service.leavesOut(song), isFalse);
      service.block(song);
      service.blockArtist('Simi');
      expect(service.leavesOut(song), isTrue);
      expect(service.leavesOut(other), isTrue);
      service.unblock(song.id);
      service.unblockArtist('simi');
      expect(service.leavesOut(song), isFalse);
      expect(service.leavesOut(other), isFalse);
    });

    test('unblocking an artist takes them off and saves; an unknown one changes nothing', () async {
      final store = _Store();
      final service = BlockedSongsService(store: store, clock: clock);
      service.blockArtist('Simi');
      expect(service.unblockArtist('nobody'), isFalse);
      expect(service.unblockArtist('simi'), isTrue);
      await service.saved;
      expect(store.keptArtists, isEmpty);
    });

    test('load puts back saved artists, and a failed read leaves the songs', () async {
      final store = _Store()
        ..keptArtists = [
          BlockedArtist(key: 'simi', name: 'Simi', at: DateTime.utc(2026, 11, 1)),
        ];
      final service = BlockedSongsService(store: store, clock: clock);
      await service.load();
      expect(service.isArtistBlocked('Simi'), isTrue);

      final failing = _Store()..failRead = true;
      final other = BlockedSongsService(store: failing, clock: clock);
      await other.load();
      expect(other.artists, isEmpty);
    });

    test('hers keeps the plain name and the test copy its own', () {
      expect(
        SharedPrefsBlockedSongsStore(profile: 'swarnima', defaultProfile: 'swarnima').artistsKey,
        'blocked_artists_v1',
      );
      expect(
        SharedPrefsBlockedSongsStore(profile: 'test', defaultProfile: 'swarnima').artistsKey,
        'blocked_artists_test_v1',
      );
    });
  });

  group('BlockedArtist', () {
    test('survives a round trip, and a bad entry is skipped', () {
      final artist = BlockedArtist(key: 'simi', name: 'Simi', at: DateTime.utc(2026, 12, 1));
      final back = BlockedArtist.tryParse(artist.toJson())!;
      expect(back.key, 'simi');
      expect(back.name, 'Simi');
      expect(back.at, artist.at);
      expect(BlockedArtist.tryParse('x'), isNull);
      expect(BlockedArtist.tryParse({'key': '', 'name': 'A', 'at': '2026-12-01T00:00:00Z'}), isNull);
      expect(BlockedArtist.tryParse({'key': 'a', 'name': 'A', 'at': 'nope'}), isNull);
    });
  });

  group('BlockedSong', () {
    test('survives a round trip', () {
      final song = BlockedSong(
        id: 'yt:a',
        title: 'T',
        artist: 'A',
        at: DateTime.utc(2026, 12, 1),
      );
      final back = BlockedSong.tryParse(song.toJson())!;
      expect(back.id, 'yt:a');
      expect(back.title, 'T');
      expect(back.artist, 'A');
      expect(back.at, song.at);
    });

    test('a bad entry is skipped, a missing title is allowed', () {
      expect(BlockedSong.tryParse('nope'), isNull);
      expect(
        BlockedSong.tryParse({'id': '', 'at': '2026-12-01T00:00:00Z'}),
        isNull,
      );
      expect(BlockedSong.tryParse({'id': 'yt:a', 'at': 'not a date'}), isNull);
      final lean = BlockedSong.tryParse({
        'id': 'yt:a',
        'at': '2026-12-01T00:00:00Z',
      })!;
      expect(lean.title, '');
    });
  });

  group('SharedPrefsBlockedSongsStore', () {
    test('hers keeps the plain name and the test copy its own', () {
      expect(
        SharedPrefsBlockedSongsStore(
          profile: 'swarnima',
          defaultProfile: 'swarnima',
        ).key,
        'blocked_songs_v1',
      );
      expect(
        SharedPrefsBlockedSongsStore(
          profile: 'test',
          defaultProfile: 'swarnima',
        ).key,
        'blocked_songs_test_v1',
      );
      expect(SharedPrefsBlockedSongsStore().key, 'blocked_songs_v1');
    });
  });
}
