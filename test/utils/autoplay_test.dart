import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:swarved/models/track.dart';
import 'package:swarved/utils/autoplay.dart';

Track _yt(String id) => Track.youtube(
      videoId: id,
      title: 'Song $id',
      artist: 'A',
      duration: const Duration(seconds: 200),
    );

Track _local(String path) => Track(
      filePath: path,
      title: 'Local $path',
      artist: 'Her',
      album: '',
      duration: const Duration(seconds: 200),
      folder: 'Music',
    );

List<String> _ids(List<Track> tracks) => [for (final t in tracks) t.id];

void main() {
  group('autoplaySeeds', () {
    test('the song playing comes first, then others from the queue', () {
      final queue = [for (var i = 0; i < 20; i++) _yt('id_$i')];
      final seeds = autoplaySeeds(
        queue: queue,
        current: queue[7],
        random: Random(1),
      );
      expect(seeds.length, autoplaySeedCount);
      expect(seeds.first.id, 'yt:id_7');
      final ids = _ids(seeds);
      expect(ids.toSet().length, ids.length, reason: 'each song once');
      expect(ids.every((id) => queue.any((t) => t.id == id)), isTrue);
    });

    test('it is six seeds, so a long playlist is heard through', () {
      expect(autoplaySeedCount, 6);
    });

    test('a different part of the playlist is picked each time', () {
      final queue = [for (var i = 0; i < 40; i++) _yt('id_$i')];
      final first = autoplaySeeds(queue: queue, current: queue.last, random: Random(1));
      final second = autoplaySeeds(queue: queue, current: queue.last, random: Random(2));
      expect(_ids(first), isNot(equals(_ids(second))));
      expect(first.first.id, second.first.id, reason: 'the song playing stays');
    });

    test('a short queue gives all of its songs', () {
      final queue = [_yt('id_a'), _yt('id_b'), _yt('id_c')];
      final seeds = autoplaySeeds(queue: queue, current: queue.last);
      expect(_ids(seeds).toSet(), {'yt:id_a', 'yt:id_b', 'yt:id_c'});
      expect(seeds.first.id, 'yt:id_c');
    });

    test('local songs never seed a radio', () {
      final queue = [
        _yt('id_a'),
        _local('/m/x.mp3'),
        _yt('id_b'),
        _local('/m/y.mp3'),
      ];
      final seeds = autoplaySeeds(queue: queue, current: queue.last);
      expect(_ids(seeds).toSet(), {'yt:id_a', 'yt:id_b'});
    });

    test('a queue of only local songs has no seeds', () {
      final queue = [_local('/m/x.mp3'), _local('/m/y.mp3')];
      expect(autoplaySeeds(queue: queue, current: queue.last), isEmpty);
    });

    test('no queue and no song has no seeds', () {
      expect(autoplaySeeds(queue: const [], current: null), isEmpty);
    });

    test('a current song that is not in the queue still comes first', () {
      final seeds = autoplaySeeds(queue: [_yt('id_a')], current: _yt('id_z'));
      expect(_ids(seeds), ['yt:id_z', 'yt:id_a']);
    });

    test('with no song playing the seeds still come from the queue', () {
      final seeds = autoplaySeeds(queue: [_yt('id_a'), _yt('id_b')], current: null);
      expect(_ids(seeds).toSet(), {'yt:id_a', 'yt:id_b'});
    });
  });

  group('freshRadioTracks', () {
    test('keeps the radio order and leaves out what she just heard', () {
      final radio = [_yt('id_1'), _yt('id_2'), _yt('id_3'), _yt('id_4')];
      final fresh = freshRadioTracks(radio, known: ['yt:id_2', 'yt:id_9']);
      expect(_ids(fresh), ['yt:id_1', 'yt:id_3', 'yt:id_4']);
    });

    test('a song listed twice comes once', () {
      final fresh = freshRadioTracks(
        [_yt('id_1'), _yt('id_2'), _yt('id_1')],
        known: const [],
      );
      expect(_ids(fresh), ['yt:id_1', 'yt:id_2']);
    });

    test('is cut to the most allowed', () {
      final radio = [for (var i = 0; i < 50; i++) _yt('id_$i')];
      expect(freshRadioTracks(radio, known: const []).length, autoplayMaxSongs);
      expect(freshRadioTracks(radio, known: const [], max: 5).length, 5);
    });

    test('a local song in the answer is left out', () {
      final fresh = freshRadioTracks(
        [_local('/m/x.mp3'), _yt('id_1')],
        known: const [],
      );
      expect(_ids(fresh), ['yt:id_1']);
    });

    test('everything known leaves nothing', () {
      expect(
        freshRadioTracks([_yt('id_1')], known: ['yt:id_1']),
        isEmpty,
      );
    });
  });
}
