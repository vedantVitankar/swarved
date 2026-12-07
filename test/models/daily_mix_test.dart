import 'package:flutter_test/flutter_test.dart';
import 'package:swarved/models/daily_mix.dart';
import 'package:swarved/models/early_skip.dart';
import 'package:swarved/models/track.dart';

Track _yt(String id) => Track.youtube(
      videoId: id,
      title: 'Song $id',
      artist: 'Artist',
      duration: const Duration(seconds: 200),
      artworkUrl: 'https://i.ytimg.com/vi/$id/mqdefault.jpg',
    );

void main() {
  group('StoredMixes', () {
    test('survives being saved and read again', () {
      final stored = StoredMixes(day: '2026-12-01', mixes: [
        DailyMix(
          id: 'mix1',
          title: 'Daily Mix 1',
          subtitle: 'A, B',
          tracks: [_yt('aaaaaaaaaaa'), _yt('bbbbbbbbbbb')],
        ),
        DailyMix(id: 'discover', title: 'Discover', subtitle: '', tracks: [_yt('ccccccccccc')]),
      ]);
      final back = StoredMixes.tryParse(stored.toJson())!;
      expect(back.day, '2026-12-01');
      expect(back.mixes.map((m) => m.id), ['mix1', 'discover']);
      expect(back.mixes.first.title, 'Daily Mix 1');
      expect(back.mixes.first.subtitle, 'A, B');
      expect([for (final t in back.mixes.first.tracks) t.id], ['yt:aaaaaaaaaaa', 'yt:bbbbbbbbbbb']);
      expect(back.mixes.first.tracks.first.title, 'Song aaaaaaaaaaa');
      expect(back.mixes.first.tracks.first.duration, const Duration(seconds: 200));
    });

    test('a bad mix or song is skipped and the rest are kept', () {
      final back = StoredMixes.tryParse({
        'day': '2026-12-01',
        'mixes': [
          'junk',
          {'id': 'x', 'title': 'No songs', 'tracks': []},
          {
            'id': 'mix2',
            'title': 'Good',
            'tracks': [
              {'id': 'bad'},
              _yt('aaaaaaaaaaa').let((t) => {
                    'id': t.id,
                    'local': false,
                    'title': t.title,
                    'artist': t.artist,
                    'seconds': 200,
                    'videoId': 'aaaaaaaaaaa',
                  }),
            ],
          },
        ],
      })!;
      expect(back.mixes.length, 1);
      expect(back.mixes.single.id, 'mix2');
      expect(back.mixes.single.tracks.length, 1);
      expect(back.mixes.single.subtitle, '');
    });

    test('the way the mixes were made is kept, and an old file counts as the old way', () {
      final mixes = [DailyMix(id: 'a', title: 'A', subtitle: '', tracks: [_yt('aaaaaaaaaaa')])];
      final now = StoredMixes.tryParse(StoredMixes(day: 'd', mixes: mixes).toJson())!;
      expect(now.style, currentMixStyle);
      final old = StoredMixes.tryParse({
        'day': 'd',
        'mixes': StoredMixes(day: 'd', mixes: mixes).toJson()['mixes'],
      })!;
      expect(old.style, 1);
      expect(old.style != currentMixStyle, isTrue);
    });

    test('text that is not a saved mix is null', () {
      expect(StoredMixes.tryParse(null), isNull);
      expect(StoredMixes.tryParse('x'), isNull);
      expect(StoredMixes.tryParse({'day': 5, 'mixes': []}), isNull);
      expect(StoredMixes.tryParse({'day': 'd'}), isNull);
    });
  });

  group('EarlySkip', () {
    test('survives being saved and read again', () {
      final skip = EarlySkip(trackId: 'yt:aaaaaaaaaaa', at: DateTime.utc(2026, 12, 1, 9, 30));
      final back = EarlySkip.tryParse(skip.toJson())!;
      expect(back.trackId, 'yt:aaaaaaaaaaa');
      expect(back.at, DateTime.utc(2026, 12, 1, 9, 30));
    });

    test('an entry that cannot be understood is null', () {
      expect(EarlySkip.tryParse(null), isNull);
      expect(EarlySkip.tryParse({'id': '', 'at': '2026-12-01T00:00:00Z'}), isNull);
      expect(EarlySkip.tryParse({'id': 'yt:a', 'at': 'not a date'}), isNull);
      expect(EarlySkip.tryParse({'id': 'yt:a'}), isNull);
    });
  });
}

extension _Let<T> on T {
  R let<R>(R Function(T it) f) => f(this);
}
