import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:swarved/models/track.dart';
import 'package:swarved/utils/queue_order.dart';
import 'package:swarved/utils/queue_sync.dart';
import 'package:swarved/utils/track_key.dart';

Track _yt(String id) => Track.youtube(
      videoId: id,
      title: 'Song $id',
      artist: 'Artist',
      duration: const Duration(seconds: 200),
    );

QueueOrder _started({
  int length = 5,
  int start = 0,
  bool shuffle = false,
  QueueRepeat repeat = QueueRepeat.off,
}) {
  final order = QueueOrder(random: Random(1))
    ..setShuffle(shuffle)
    ..repeat = repeat;
  order.start(length: length, startIndex: start);
  return order;
}

void main() {
  group('QueueOrder.insertUpcoming (Add to queue)', () {
    test('the new song plays right after the one playing', () {
      final order = _started(length: 4, start: 1);
      expect(order.insertUpcoming(4), isTrue);
      expect(order.thisRound, [1, 4, 2, 3]);
    });

    test('songs added later go after the ones added before', () {
      final order = _started(length: 4, start: 0);
      order.insertUpcoming(4);
      order.insertUpcoming(5, ahead: 1);
      order.insertUpcoming(6, ahead: 2);
      expect(order.thisRound, [0, 4, 5, 6, 1, 2, 3]);
    });

    test('the song playing and the songs already played do not move', () {
      final order = _started(length: 4, start: 2);
      order.insertUpcoming(4);
      expect(order.currentIndex, 2);
      expect(order.hasPrevious, isTrue);
      expect(order.back(), 1);
      expect(order.advance(), 2);
      expect(order.advance(), 4);
      expect(order.advance(), 3);
      expect(order.advance(), isNull);
    });

    test('on the last song, the new one plays next', () {
      final order = _started(length: 3, start: 2);
      expect(order.insertUpcoming(3), isTrue);
      expect(order.advance(), 3);
      expect(order.advance(), isNull);
    });

    test(
        'with shuffle on, the shuffled order is kept and the song still goes next',
        () {
      final order = _started(length: 6, shuffle: true);
      final before = order.thisRound;
      order.insertUpcoming(6);
      expect(order.thisRound, [before.first, 6, ...before.skip(1)]);
    });

    test('a count that is too big goes to the end of the round', () {
      final order = _started(length: 3, start: 0);
      order.insertUpcoming(3, ahead: 40);
      expect(order.thisRound, [0, 1, 2, 3]);
    });

    test(
        'nothing playing, or a position that is not the new last one, changes nothing',
        () {
      final empty = QueueOrder(random: Random(1));
      expect(empty.insertUpcoming(0), isFalse);

      final order = _started(length: 3);
      expect(order.insertUpcoming(1), isFalse);
      expect(order.insertUpcoming(7), isFalse);
      expect(order.thisRound, [0, 1, 2]);
    });

    test(
      'the order is still a valid saved queue, and survives a following sync',
      () {
        final order = _started(length: 4, start: 0);
        order.insertUpcoming(4);
        final json = order.toJson();
        final again = QueueOrder(random: Random(1));
        expect(again.restore(json, length: 5), isTrue);
        expect(again.thisRound, [0, 4, 1, 2, 3]);

        // A playlist change that adds nothing and removes nothing keeps her order.
        order.remap(oldToNew: [0, 1, 2, 3, 4], newLength: 5, added: const []);
        expect(order.thisRound, [0, 4, 1, 2, 3]);
      },
    );
  });

  group('a song she added survives the playlist changing', () {
    test(
        'it stays in the queue when the playlist is synced, and is dropped if not kept',
        () {
      final queue = [
        _yt('aaaaaaaaaaa'),
        _yt('bbbbbbbbbbb'),
        _yt('ccccccccccc'),
        _yt('xxxxxxxxxxx')
      ];
      final wanted = [queue[0], queue[1], queue[2]];
      final keys = {for (final t in wanted) t.playlistKey};

      final kept = QueueSync.compute(
        oldQueue: queue,
        playing: 0,
        wanted: wanted,
        inPlaylist: {...keys, queue[3].playlistKey},
      );
      expect([for (final t in kept.queue) t.id], [for (final t in queue) t.id]);
      expect(kept.changed, isFalse);

      final dropped = QueueSync.compute(
        oldQueue: queue,
        playing: 0,
        wanted: wanted,
        inPlaylist: keys,
      );
      expect(dropped.queue.length, 3);
    });
  });
}
