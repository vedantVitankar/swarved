import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:swarved/models/listen_entry.dart';
import 'package:swarved/models/track.dart';
import 'package:swarved/utils/taste.dart';

final _now = DateTime(2026, 12, 15, 12);

String _id(int n) => 'song${n.toString().padLeft(7, '0')}';

ListenEntry _play(int song, {int daysAgo = 0, int hour = 12, int seconds = 180, int minute = 0}) {
  final day = _now.subtract(Duration(days: daysAgo));
  return ListenEntry(
    trackPath: 'yt:${_id(song)}',
    title: 'Song ${_id(song)}',
    artist: 'Artist ${song % 3}',
    playedAt: DateTime(day.year, day.month, day.day, hour, minute),
    listened: Duration(seconds: seconds),
  );
}

Taste _taste(List<ListenEntry> log, {Set<String> blocked = const {}}) => buildTaste(
      playlists: const [],
      log: log,
      skips: const [],
      now: _now,
      blocked: blocked,
    );

/// [songs] songs, each played [times] times, [daysAgo] days ago.
List<ListenEntry> _plays(int songs, {int times = 2, int daysAgo = 3, int first = 0, int hour = 12, int seconds = 180}) => [
      for (var s = first; s < first + songs; s++)
        for (var t = 0; t < times; t++) _play(s, daysAgo: daysAgo + t, hour: hour, minute: t, seconds: seconds),
    ];

List<String> _ids(Iterable<Track> tracks) => [for (final t in tracks) t.id];

void main() {
  group('On repeat', () {
    test('holds the songs played most in the last 30 days, most listened first', () {
      final log = [
        ..._plays(5, times: 2),
        // Song 2 is played far more than the rest.
        for (var i = 0; i < 6; i++) _play(2, daysAgo: i),
      ];
      final mix = planOnRepeat(_taste(log), log: log, now: _now)!;
      expect(mix.id, 'on-repeat');
      expect(mix.title, 'On repeat');
      expect(mix.tracks.first.id, 'yt:${_id(2)}');
      expect(mix.tracks.length, 5);
    });

    test('a song played once does not count, and nor do plays older than 30 days', () {
      final log = [
        ..._plays(5, times: 2),
        _play(10), // once only
        ..._plays(1, first: 11, times: 3, daysAgo: 45), // too old
      ];
      final mix = planOnRepeat(_taste(log), log: log, now: _now)!;
      expect(_ids(mix.tracks).toSet(), {for (var i = 0; i < 5; i++) 'yt:${_id(i)}'});
    });

    test('is null with fewer than five songs', () {
      final log = _plays(4);
      expect(planOnRepeat(_taste(log), log: log, now: _now), isNull);
      expect(planOnRepeat(_taste(const []), log: const [], now: _now), isNull);
    });

    test('holds at most 30 songs', () {
      final log = _plays(40);
      final mix = planOnRepeat(_taste(log), log: log, now: _now)!;
      expect(mix.tracks.length, personalMixSongs);
    });

    test('leaves out songs that are not in her taste (blocked, skipped away)', () {
      final log = _plays(6);
      final taste = _taste(log, blocked: {'yt:${_id(0)}', 'yt:${_id(1)}'});
      expect(planOnRepeat(taste, log: log, now: _now), isNull);
    });

    test('a song heard a little counts less than one heard through', () {
      final log = [
        ..._plays(5, times: 2),
        ..._plays(1, first: 20, times: 2, seconds: 30),
      ];
      final mix = planOnRepeat(_taste(log), log: log, now: _now)!;
      expect(mix.tracks.last.id, 'yt:${_id(20)}');
    });
  });

  group('Throwback', () {
    test('holds songs played a lot before the last 30 days and not since', () {
      final log = _plays(6, daysAgo: 50);
      final mix = planThrowback(_taste(log), log: log, now: _now, random: Random(1))!;
      expect(mix.id, 'throwback');
      expect(mix.title, 'Throwback');
      expect(mix.tracks.length, 6);
    });

    test('a song played lately is not a throwback', () {
      final log = [
        ..._plays(6, daysAgo: 50),
        _play(0, daysAgo: 2),
      ];
      final mix = planThrowback(_taste(log), log: log, now: _now, random: Random(1))!;
      expect(_ids(mix.tracks).contains('yt:${_id(0)}'), isFalse);
      expect(mix.tracks.length, 5);
    });

    test('is null with fewer than five, or with only recent listening', () {
      final few = _plays(4, daysAgo: 50);
      expect(planThrowback(_taste(few), log: few, now: _now), isNull);
      final recent = _plays(8, daysAgo: 2);
      expect(planThrowback(_taste(recent), log: recent, now: _now), isNull);
    });

    test('a single old play is not enough', () {
      final log = _plays(8, times: 1, daysAgo: 50);
      expect(planThrowback(_taste(log), log: log, now: _now), isNull);
    });

    test('is a set of at most 30 from her best 60, and another set on another draw', () {
      final log = _plays(80, daysAgo: 50);
      final a = planThrowback(_taste(log), log: log, now: _now, random: Random(1))!;
      final b = planThrowback(_taste(log), log: log, now: _now, random: Random(2))!;
      expect(a.tracks.length, personalMixSongs);
      expect(_ids(a.tracks), isNot(_ids(b.tracks)));
      expect(_ids(a.tracks).toSet().length, personalMixSongs);
    });

    test('the same draw gives the same mix', () {
      final log = _plays(80, daysAgo: 50);
      final a = planThrowback(_taste(log), log: log, now: _now, random: Random(7))!;
      final b = planThrowback(_taste(log), log: log, now: _now, random: Random(7))!;
      expect(_ids(a.tracks), _ids(b.tracks));
    });
  });

  group('the mix for her usual hour', () {
    test('parts of the day', () {
      expect(dayPartOf(5), DayPart.morning);
      expect(dayPartOf(11), DayPart.morning);
      expect(dayPartOf(12), DayPart.afternoon);
      expect(dayPartOf(16), DayPart.afternoon);
      expect(dayPartOf(17), DayPart.evening);
      expect(dayPartOf(21), DayPart.evening);
      expect(dayPartOf(22), DayPart.night);
      expect(dayPartOf(0), DayPart.night);
      expect(dayPartOf(4), DayPart.night);
    });

    test('a clear evening habit gives "Your evening mix" from those songs', () {
      final log = _plays(6, times: 4, hour: 19);
      final plan = planTimeMix(_taste(log), log: log, now: _now)!;
      expect(plan.id, 'time-evening');
      expect(plan.title, 'Your evening mix');
      expect(plan.isDiscover, isFalse);
      expect(plan.seeds.length, 6);
      expect(plan.favourites.length, 6);
      expect(plan.subtitle.isNotEmpty, isTrue);
    });

    test('is named for the part of the day', () {
      for (final (hour, name) in [
        (8, 'morning'),
        (14, 'afternoon'),
        (19, 'evening'),
        (23, 'night'),
        (2, 'night'),
      ]) {
        final log = _plays(6, times: 4, hour: hour);
        expect(planTimeMix(_taste(log), log: log, now: _now)!.title, 'Your $name mix');
      }
    });

    test('seeds are the songs played most in that part of the day', () {
      final log = [
        ..._plays(8, times: 3, hour: 20),
        for (var i = 0; i < 6; i++) _play(7, hour: 20, daysAgo: i + 10),
      ];
      final plan = planTimeMix(_taste(log), log: log, now: _now)!;
      expect(plan.seeds.first.id, 'yt:${_id(7)}');
      expect(plan.seeds.length, 6);
      expect(plan.favourites.length, 8);
    });

    test('only the songs played in that part of the day are used', () {
      final log = [
        ..._plays(6, times: 4, hour: 19),
        ..._plays(3, first: 50, times: 2, hour: 8),
      ];
      final plan = planTimeMix(_taste(log), log: log, now: _now)!;
      expect(_ids(plan.favourites).any((id) => id.startsWith('yt:song00000') && int.parse(id.substring(id.length - 2)) >= 50), isFalse);
    });

    test('is null without enough listening', () {
      final log = _plays(6, times: 3, hour: 19); // 18 plays
      expect(planTimeMix(_taste(log), log: log, now: _now), isNull);
    });

    test('is null when the listening is spread over the day', () {
      final log = [
        ..._plays(6, times: 2, hour: 8),
        ..._plays(6, first: 10, times: 2, hour: 14),
        ..._plays(6, first: 20, times: 2, hour: 19),
        ..._plays(6, first: 30, times: 2, hour: 23),
      ];
      expect(planTimeMix(_taste(log), log: log, now: _now), isNull);
    });

    test('is null when that part of the day has fewer than five songs', () {
      final log = _plays(4, times: 6, hour: 19);
      expect(planTimeMix(_taste(log), log: log, now: _now), isNull);
    });

    test('plays older than 60 days are not looked at', () {
      final log = [
        ..._plays(6, times: 4, hour: 19, daysAgo: 70),
        ..._plays(2, first: 40, times: 2, hour: 8),
      ];
      expect(planTimeMix(_taste(log), log: log, now: _now), isNull);
    });

    test('nothing known gives no mix', () {
      expect(planTimeMix(_taste(const []), log: const [], now: _now), isNull);
    });
  });
}
