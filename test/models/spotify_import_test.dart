import 'package:flutter_test/flutter_test.dart';
import 'package:swarved/models/spotify_import.dart';

Map<String, Object?> _song(String title, [String artist = 'A', int seconds = 180]) =>
    {'id': 'x', 'title': title, 'artist': artist, 'durationSeconds': seconds};

Map<String, Object?> _found(String id, String title) => {
      'found': true,
      'id': id,
      'title': title,
      'artist': 'Chan',
      'durationSeconds': 200,
      'thumbnailUrl': 'https://i.ytimg.com/vi/$id/mqdefault.jpg',
    };

void main() {
  group('SpotifyPlaylistAnswer.parse', () {
    test('reads the playlist and its songs, in order', () {
      final answer = SpotifyPlaylistAnswer.parse({
        'ok': true,
        'title': ' House Bangers ',
        'songs': [
          _song('Not So Bad (feat. Emie)', 'Yves V, Ilkay Sencan, Emie', 154),
          _song('Don\'t Stop Movin\'', 'Livin\' Joy', 212),
        ],
        'skipped': 2,
        'truncated': true,
      });
      final playlist = answer.playlist!;
      expect(answer.problem, isNull);
      expect(playlist.title, 'House Bangers');
      expect(playlist.songs.length, 2);
      expect(playlist.songs.first.title, 'Not So Bad (feat. Emie)');
      expect(playlist.songs.first.artist, 'Yves V, Ilkay Sencan, Emie');
      expect(playlist.songs.first.durationSeconds, 154);
      expect(playlist.skipped, 2);
      expect(playlist.truncated, isTrue);
    });

    test('an entry with no title is skipped and the rest are kept', () {
      final playlist = SpotifyPlaylistAnswer.parse({
        'ok': true,
        'songs': [
          _song('One'),
          {'artist': 'no title'},
          _song('  '),
          'junk',
          _song('Two'),
        ],
      }).playlist!;
      expect([for (final s in playlist.songs) s.title], ['One', 'Two']);
    });

    test('a missing title, artist, length and counts are filled in quietly', () {
      final playlist = SpotifyPlaylistAnswer.parse({
        'ok': true,
        'songs': [
          {'title': 'T'},
        ],
      }).playlist!;
      expect(playlist.title, '');
      expect(playlist.songs.single.artist, '');
      expect(playlist.songs.single.durationSeconds, 0);
      expect(playlist.skipped, 0);
      expect(playlist.truncated, isFalse);
    });

    test('an answer with no usable song is the unavailable problem', () {
      final answer = SpotifyPlaylistAnswer.parse({
        'ok': true,
        'songs': [
          {'title': ''},
        ],
      });
      expect(answer.playlist, isNull);
      expect(answer.problem, SpotifyImportProblem.unavailable);
    });

    test('each reason the server gives becomes its problem', () {
      SpotifyImportProblem? of(String reason) =>
          SpotifyPlaylistAnswer.parse({'ok': false, 'reason': reason}).problem;
      expect(of('bad_link'), SpotifyImportProblem.badLink);
      expect(of('short_link'), SpotifyImportProblem.shortLink);
      expect(of('unavailable'), SpotifyImportProblem.unavailable);
    });

    test('an answer in the wrong shape is a FormatException', () {
      void bad(Object? body) => expect(
            () => SpotifyPlaylistAnswer.parse(body),
            throwsA(isA<FormatException>()),
          );
      bad(null);
      bad('x');
      bad({'ok': 'yes'});
      bad({'ok': true});
      bad({'ok': true, 'songs': 'nope'});
      bad({'ok': false, 'reason': 'something new'});
      bad({'ok': false});
    });
  });

  group('SpotifySong', () {
    test('is sent to the server as title, artist and length', () {
      const song = SpotifySong(title: 'T', artist: 'A, B', durationSeconds: 99);
      expect(song.toJson(), {
        'title': 'T',
        'artist': 'A, B',
        'durationSeconds': 99,
      });
    });
  });

  group('SpotifyMatch.parseList', () {
    test('reads one answer per song, in order', () {
      final matches = SpotifyMatch.parseList({
        'results': [
          _found('aaaaaaaaaaa', 'One'),
          {'found': false},
          _found('bbbbbbbbbbb', 'Three'),
        ],
      }, expected: 3);
      expect(matches.map((m) => m.found).toList(), [true, false, true]);
      expect(matches[0].song!.id, 'aaaaaaaaaaa');
      expect(matches[0].song!.artist, 'Chan');
      expect(matches[0].song!.duration, const Duration(seconds: 200));
      expect(matches[1].song, isNull);
      expect(matches[1].failed, isFalse);
    });

    test('a failed search is not found, and says so', () {
      final matches = SpotifyMatch.parseList({
        'results': [
          {'found': false, 'failed': true},
        ],
      }, expected: 1);
      expect(matches.single.found, isFalse);
      expect(matches.single.failed, isTrue);
    });

    test('a "found" with no usable song counts as not found', () {
      final matches = SpotifyMatch.parseList({
        'results': [
          {'found': true, 'id': '', 'title': 'x'},
        ],
      }, expected: 1);
      expect(matches.single.found, isFalse);
    });

    test('the wrong number of answers is a FormatException', () {
      expect(
        () => SpotifyMatch.parseList({
          'results': [
            {'found': false},
          ],
        }, expected: 2),
        throwsA(isA<FormatException>()),
      );
    });

    test('an answer in the wrong shape is a FormatException', () {
      void bad(Object? body) => expect(
            () => SpotifyMatch.parseList(body, expected: 1),
            throwsA(isA<FormatException>()),
          );
      bad(null);
      bad('x');
      bad({'results': 'nope'});
      bad({'results': ['x']});
    });
  });
}
