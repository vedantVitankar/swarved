import 'package:flutter_test/flutter_test.dart';
import 'package:swarved/models/spotify_import.dart';
import 'package:swarved/models/youtube_result.dart';
import 'package:swarved/services/server_api.dart';
import 'package:swarved/services/spotify_matcher.dart';

List<SpotifySong> _songs(int count) => [
      for (var i = 0; i < count; i++)
        SpotifySong(title: 'Song $i', artist: 'A', durationSeconds: 100),
    ];

/// Finds every song, except the ones whose title is in [missing].
SpotifyMatch _answer(SpotifySong song, Set<String> missing) {
  if (missing.contains(song.title)) return const SpotifyMatch.notFound();
  return SpotifyMatch.found(
    YoutubeResult(id: 'id_${song.title}', title: song.title, artist: 'A'),
  );
}

void main() {
  group('matchSpotifySongs', () {
    test('asks in groups of eight, in order, and answers every song', () async {
      final batches = <List<String>>[];
      final progress = <int>[];
      final outcome = await matchSpotifySongs(
        _songs(20),
        ask: (batch) async {
          batches.add([for (final s in batch) s.title]);
          return ServerOk([for (final s in batch) _answer(s, {})]);
        },
        onProgress: progress.add,
        isCancelled: () => false,
      );

      final matched = outcome as SpotifyMatched;
      expect(batches.map((b) => b.length).toList(), [8, 8, 4]);
      expect(batches.first.first, 'Song 0');
      expect(batches.last.last, 'Song 19');
      expect(progress, [8, 16, 20]);
      expect(matched.matches.length, 20);
      expect(matched.matches[19].song!.id, 'id_Song 19');
    });

    test('songs that are not found stay in their place', () async {
      final outcome = await matchSpotifySongs(
        _songs(3),
        ask: (batch) async =>
            ServerOk([for (final s in batch) _answer(s, {'Song 1'})]),
        onProgress: (_) {},
        isCancelled: () => false,
      );
      final matches = (outcome as SpotifyMatched).matches;
      expect(matches.map((m) => m.found).toList(), [true, false, true]);
    });

    test('no songs means no request', () async {
      var asked = 0;
      final outcome = await matchSpotifySongs(
        const [],
        ask: (batch) async {
          asked++;
          return const ServerOk(<SpotifyMatch>[]);
        },
        onProgress: (_) {},
        isCancelled: () => false,
      );
      expect((outcome as SpotifyMatched).matches, isEmpty);
      expect(asked, 0);
    });

    test('a group that fails once is tried again and the run goes on', () async {
      var calls = 0;
      final outcome = await matchSpotifySongs(
        _songs(10),
        ask: (batch) async {
          calls++;
          if (calls == 2) return ServerUnavailable<List<SpotifyMatch>>();
          return ServerOk([for (final s in batch) _answer(s, {})]);
        },
        onProgress: (_) {},
        isCancelled: () => false,
      );
      expect((outcome as SpotifyMatched).matches.length, 10);
      expect(calls, 3); // first group, second group (failed), second again
    });

    test('a group that fails twice stops the run with the reason', () async {
      final outcome = await matchSpotifySongs(
        _songs(10),
        ask: (batch) async => ServerUnavailable<List<SpotifyMatch>>(),
        onProgress: (_) {},
        isCancelled: () => false,
      );
      expect(outcome, isA<SpotifyMatchStopped>());
      expect(
        (outcome as SpotifyMatchStopped).reason,
        isA<ServerUnavailable<List<SpotifyMatch>>>(),
      );
    });

    test('a wrong key stops at once and is not tried again', () async {
      var calls = 0;
      final outcome = await matchSpotifySongs(
        _songs(10),
        ask: (batch) async {
          calls++;
          return ServerUnauthorized<List<SpotifyMatch>>();
        },
        onProgress: (_) {},
        isCancelled: () => false,
      );
      expect(
        (outcome as SpotifyMatchStopped).reason,
        isA<ServerUnauthorized<List<SpotifyMatch>>>(),
      );
      expect(calls, 1);
    });

    test('an unexpected answer is tried again and then stops the run', () async {
      var calls = 0;
      final outcome = await matchSpotifySongs(
        _songs(3),
        ask: (batch) async {
          calls++;
          return ServerUnexpected<List<SpotifyMatch>>();
        },
        onProgress: (_) {},
        isCancelled: () => false,
      );
      expect(outcome, isA<SpotifyMatchStopped>());
      expect(calls, 2);
    });

    test('cancelling stops before the next group and keeps nothing', () async {
      var cancelled = false;
      var calls = 0;
      final outcome = await matchSpotifySongs(
        _songs(30),
        ask: (batch) async {
          calls++;
          cancelled = true; // she cancels while the first group is out
          return ServerOk([for (final s in batch) _answer(s, {})]);
        },
        onProgress: (_) {},
        isCancelled: () => cancelled,
      );
      expect(outcome, isA<SpotifyMatchCancelled>());
      expect(calls, 1);
    });

    test('cancelling before it starts asks nothing', () async {
      var calls = 0;
      final outcome = await matchSpotifySongs(
        _songs(5),
        ask: (batch) async {
          calls++;
          return ServerOk([for (final s in batch) _answer(s, {})]);
        },
        onProgress: (_) {},
        isCancelled: () => true,
      );
      expect(outcome, isA<SpotifyMatchCancelled>());
      expect(calls, 0);
    });
  });
}
