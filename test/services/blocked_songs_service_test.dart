import 'package:flutter_test/flutter_test.dart';
import 'package:swarved/models/blocked_song.dart';
import 'package:swarved/models/track.dart';
import 'package:swarved/services/blocked_songs_service.dart';

class _Store implements BlockedSongsStore {
  _Store([List<BlockedSong> initial = const []]) : kept = List.of(initial);

  List<BlockedSong> kept;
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
