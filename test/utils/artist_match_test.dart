import 'package:flutter_test/flutter_test.dart';
import 'package:swarved/utils/artist_match.dart';

void main() {
  group('creditedArtists', () {
    test('one artist is one name', () {
      expect(creditedArtists('Arijit Singh'), ['Arijit Singh']);
    });

    test('splits commas, ampersands, slashes and semicolons', () {
      expect(creditedArtists('Max Winfield, Jessica Hammond'), [
        'Max Winfield',
        'Jessica Hammond',
      ]);
      expect(creditedArtists('Simi & Sidhu'), ['Simi', 'Sidhu']);
      expect(creditedArtists('A/B; C'), ['A', 'B', 'C']);
    });

    test('splits feat., ft., featuring and a spaced x', () {
      expect(creditedArtists('A feat. B'), ['A', 'B']);
      expect(creditedArtists('A ft. B'), ['A', 'B']);
      expect(creditedArtists('A Featuring B'), ['A', 'B']);
      expect(creditedArtists('A x B'), ['A', 'B']);
    });

    test('does not split inside a name', () {
      expect(creditedArtists('Simon and Garfunkel'), ['Simon and Garfunkel']);
      expect(creditedArtists('Alex Turner'), ['Alex Turner']);
      expect(creditedArtists('Xzibit'), ['Xzibit']);
      expect(creditedArtists('Fleetwood Mac with Christine'), [
        'Fleetwood Mac with Christine',
      ]);
    });

    test('drops empty parts and repeats', () {
      expect(creditedArtists(''), isEmpty);
      expect(creditedArtists(' , A,, a '), ['A']);
    });
  });

  group('primaryArtist and artistKey', () {
    test('the first credited artist leads', () {
      expect(primaryArtist('Sidhu, Simi'), 'Sidhu');
      expect(primaryArtist(''), '');
    });

    test('two spellings of one artist share a key', () {
      expect(artistKey('Arijit  Singh'), artistKey('arijit singh'));
      expect(artistKey('A.R. Rahman'), artistKey('AR Rahman'));
      expect(artistKey('Simi') == artistKey('Simian'), isFalse);
    });
  });
}
