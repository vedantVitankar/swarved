import 'package:flutter_test/flutter_test.dart';
import 'package:swarved/models/genre.dart';
import 'package:swarved/models/genre_songs.dart';

Map<String, Object?> _song(String id, [String title = 'T']) => {
      'id': id,
      'title': title,
      'artist': 'A',
      'durationSeconds': 200,
      'thumbnailUrl': 'https://i.ytimg.com/vi/$id/mqdefault.jpg',
    };

void main() {
  group('Genre.tryParse', () {
    test('reads a genre and a mood', () {
      final genre = Genre.tryParse({
        'id': 'hindi-sufi',
        'name': ' Hindi Sufi ',
        'language': 'hi',
        'kind': 'genre',
      })!;
      expect(genre.id, 'hindi-sufi');
      expect(genre.name, 'Hindi Sufi');
      expect(genre.language, 'hi');
      expect(genre.isMood, isFalse);
      expect(genre.isAnyLanguage, isFalse);

      final mood = Genre.tryParse({
        'id': 'rainy-day',
        'name': 'Rainy Day',
        'language': 'any',
        'kind': 'mood',
      })!;
      expect(mood.isMood, isTrue);
      expect(mood.isAnyLanguage, isTrue);
    });

    test('an entry that cannot be used is null', () {
      expect(Genre.tryParse(null), isNull);
      expect(Genre.tryParse('x'), isNull);
      expect(Genre.tryParse({'id': '', 'name': 'N', 'language': 'hi'}), isNull);
      expect(Genre.tryParse({'id': 'a', 'name': '  ', 'language': 'hi'}), isNull);
      expect(Genre.tryParse({'id': 'a', 'name': 'N', 'language': ''}), isNull);
      expect(Genre.tryParse({'id': 'a', 'name': 'N'}), isNull);
    });
  });

  group('GenreCatalog.parse', () {
    test('reads the genres in order and skips bad and repeated ones', () {
      final catalog = GenreCatalog.parse({
        'genres': [
          {'id': 'a', 'name': 'A', 'language': 'en', 'kind': 'genre'},
          {'id': 'b'},
          {'id': 'a', 'name': 'A again', 'language': 'en', 'kind': 'genre'},
          {'id': 'c', 'name': 'C', 'language': 'any', 'kind': 'mood'},
        ],
        'languages': [],
      });
      expect([for (final g in catalog.genres) g.id], ['a', 'c']);
      expect(catalog.genres.first.name, 'A');
    });

    test('a wrong shape is a FormatException', () {
      void bad(Object? body) => expect(
            () => GenreCatalog.parse(body),
            throwsA(isA<FormatException>()),
          );
      bad(null);
      bad('x');
      bad({'genres': 'nope'});
      bad({});
    });
  });

  group('GenreAnswer.parse', () {
    test('reads a genre\'s songs and its name', () {
      final answer = GenreAnswer.parse({
        'ok': true,
        'genre': {'id': 'lofi', 'name': 'Lofi'},
        'results': [_song('aaaaaaaaaaa', 'One'), _song('bbbbbbbbbbb', 'Two')],
      });
      expect(answer.problem, isNull);
      expect(answer.found!.title, 'Lofi');
      expect([for (final s in answer.found!.songs) s.title], ['One', 'Two']);
    });

    test('reads songs for her own words and names them by her words', () {
      final answer = GenreAnswer.parse({
        'ok': true,
        'query': 'slow dance for a rainy night',
        'results': [_song('aaaaaaaaaaa')],
      });
      expect(answer.found!.title, 'slow dance for a rainy night');
    });

    test('songs listed twice come once and bad ones are skipped', () {
      final answer = GenreAnswer.parse({
        'ok': true,
        'genre': {'id': 'x', 'name': 'X'},
        'results': [_song('aaaaaaaaaaa'), {'title': 'no id'}, _song('aaaaaaaaaaa')],
      });
      expect(answer.found!.songs.length, 1);
    });

    test('nothing found is an empty list, not a problem', () {
      final answer = GenreAnswer.parse({
        'ok': true,
        'genre': {'id': 'x', 'name': 'X'},
        'results': [],
      });
      expect(answer.found!.songs, isEmpty);
      expect(answer.problem, isNull);
    });

    test('each reason the server gives becomes its problem', () {
      GenreProblem? of(String reason) =>
          GenreAnswer.parse({'ok': false, 'reason': reason}).problem;
      expect(of('unknown_genre'), GenreProblem.unknownGenre);
      expect(of('bad_query'), GenreProblem.badQuery);
    });

    test('a wrong shape is a FormatException', () {
      void bad(Object? body) => expect(
            () => GenreAnswer.parse(body),
            throwsA(isA<FormatException>()),
          );
      bad(null);
      bad('x');
      bad({'ok': 'yes'});
      bad({'ok': true});
      bad({'ok': false, 'reason': 'something new'});
      bad({'ok': false});
    });
  });
}
