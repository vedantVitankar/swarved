import 'package:flutter_test/flutter_test.dart';
import 'package:swarved/models/music_language.dart';

void main() {
  group('musicLanguages', () {
    test('every code and name is there once', () {
      final codes = [for (final l in musicLanguages) l.code];
      final names = [for (final l in musicLanguages) l.name];
      expect(codes.toSet().length, codes.length);
      expect(names.toSet().length, names.length);
    });

    test('Hindi and English come first and are the ones on by default', () {
      expect(musicLanguages.first.code, 'hi');
      expect(musicLanguages[1].code, 'en');
      expect(defaultMusicLanguages, ['hi', 'en']);
    });

    test('the default languages are all in the list', () {
      final codes = {for (final l in musicLanguages) l.code};
      expect(defaultMusicLanguages.every(codes.contains), isTrue);
    });

    test('there are more languages than the two defaults to add', () {
      expect(musicLanguages.length > 10, isTrue);
      expect(musicLanguages.every((l) => l.code.isNotEmpty && l.name.isNotEmpty), isTrue);
    });
  });
}
