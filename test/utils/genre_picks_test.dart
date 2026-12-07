import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:swarved/models/genre.dart';
import 'package:swarved/utils/genre_picks.dart';

Genre _g(String id, String name, String language, {bool mood = false}) =>
    Genre(id: id, name: name, language: language, isMood: mood);

List<Genre> _catalog() => [
      for (var i = 0; i < 8; i++) _g('hi$i', 'Hindi Style $i', 'hi'),
      for (var i = 0; i < 8; i++) _g('en$i', 'English Style $i', 'en'),
      for (var i = 0; i < 4; i++) _g('es$i', 'Spanish Style $i', 'es'),
      for (var i = 0; i < 6; i++) _g('any$i', 'Any Style $i', 'any'),
      _g('rain', 'Rainy Day', 'any', mood: true),
    ];

List<String> _ids(List<Genre> genres) => [for (final g in genres) g.id];

void main() {
  group('eligibleGenres', () {
    test('keeps the genres of her languages and of any language', () {
      final eligible = eligibleGenres(
        _catalog(),
        languages: ['hi', 'en'],
        playlistNames: const [],
      );
      expect(eligible.any((g) => g.language == 'es'), isFalse);
      expect(eligible.where((g) => g.language == 'hi').length, 8);
      expect(eligible.where((g) => g.language == 'en').length, 8);
      expect(eligible.where((g) => g.isAnyLanguage).length, 7);
    });

    test('a language she adds brings its genres', () {
      final eligible = eligibleGenres(
        _catalog(),
        languages: ['es'],
        playlistNames: const [],
      );
      expect(eligible.where((g) => g.language == 'es').length, 4);
      expect(eligible.any((g) => g.language == 'hi'), isFalse);
    });

    test('a genre she already has a playlist for is left out', () {
      final catalog = [
        _g('sufi', 'Hindi Sufi', 'hi'),
        _g('lofi', 'Lofi', 'any'),
        _g('rnb', 'R&B', 'en'),
        _g('jazz', 'Jazz', 'any'),
      ];
      final eligible = eligibleGenres(
        catalog,
        languages: ['hi', 'en'],
        playlistNames: ['Hindi Sufi', 'my lofi vibes', 'Best R&B 2020'],
      );
      expect(_ids(eligible), ['jazz']);
    });

    test('a playlist name that only shares a word does not hide a genre', () {
      final catalog = [_g('pop', 'English Pop', 'en'), _g('rock', 'Rock', 'en')];
      final eligible = eligibleGenres(
        catalog,
        languages: ['en'],
        playlistNames: ['English class songs', 'Rocket fuel'],
      );
      expect(_ids(eligible), ['pop', 'rock']);
    });

    test('an empty catalogue has nothing to offer', () {
      expect(
        eligibleGenres(const [], languages: ['hi'], playlistNames: const []),
        isEmpty,
      );
    });
  });

  group('pickGenres', () {
    test('picks eight, each once', () {
      final picked = pickGenres(_catalog(), random: Random(1));
      expect(picked.length, 8);
      expect(_ids(picked).toSet().length, 8);
    });

    test('about five are of one language and the rest of any language', () {
      final picked = pickGenres(_catalog(), random: Random(2));
      expect(picked.where((g) => !g.isAnyLanguage).length, 5);
      expect(picked.where((g) => g.isAnyLanguage).length, 3);
    });

    test('no language fills the row when there are several', () {
      for (var seed = 0; seed < 20; seed++) {
        final picked = pickGenres(_catalog(), random: Random(seed));
        for (final language in ['hi', 'en', 'es']) {
          expect(
            picked.where((g) => g.language == language).length <= 2,
            isTrue,
            reason: 'seed $seed, $language',
          );
        }
      }
    });

    test('with one language its genres still fill the specific cards', () {
      final onlyHindi = _catalog().where((g) => g.language != 'en' && g.language != 'es').toList();
      final picked = pickGenres(onlyHindi, random: Random(3));
      expect(picked.length, 8);
      expect(picked.where((g) => g.language == 'hi').length, 5);
    });

    test('a different pick comes each time', () {
      final first = pickGenres(_catalog(), random: Random(1));
      final second = pickGenres(_catalog(), random: Random(99));
      expect(_ids(first), isNot(equals(_ids(second))));
    });

    test('with too few genres it gives all it has', () {
      final few = [_g('a', 'A', 'hi'), _g('b', 'B', 'any')];
      expect(pickGenres(few, random: Random(1)).length, 2);
      expect(pickGenres(const []), isEmpty);
    });

    test('with only genres of any language it still fills up', () {
      final anyOnly = [for (var i = 0; i < 10; i++) _g('a$i', 'A$i', 'any')];
      expect(pickGenres(anyOnly, random: Random(1)).length, 8);
    });

    test('with only genres of one kind and few of the other it fills up from what is left', () {
      final mix = [
        for (var i = 0; i < 7; i++) _g('h$i', 'H$i', 'hi'),
        _g('x', 'X', 'any'),
      ];
      final picked = pickGenres(mix, random: Random(4));
      expect(picked.length, 8);
    });
  });

  group('genreHue', () {
    test('is the same for the same genre and within the colour wheel', () {
      expect(genreHue('hindi-sufi'), genreHue('hindi-sufi'));
      for (final id in ['lofi', 'jazz', 'k-pop', 'bollywood-romantic', '']) {
        expect(genreHue(id) >= 0 && genreHue(id) < 360, isTrue);
      }
    });

    test('differs between genres', () {
      final hues = {for (final id in ['lofi', 'jazz', 'soul', 'blues', 'edm']) genreHue(id)};
      expect(hues.length > 2, isTrue);
    });
  });
}
