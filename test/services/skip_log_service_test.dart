import 'package:flutter_test/flutter_test.dart';
import 'package:swarved/models/early_skip.dart';
import 'package:swarved/services/skip_log_service.dart';

class _Store implements SkipLogStore {
  _Store([List<EarlySkip> initial = const []]) : kept = List.of(initial);

  List<EarlySkip> kept;
  int writes = 0;
  bool failRead = false;
  bool failWrite = false;

  @override
  Future<List<EarlySkip>> read() async {
    if (failRead) throw StateError('locked');
    return List.of(kept);
  }

  @override
  Future<void> write(List<EarlySkip> skips) async {
    if (failWrite) throw StateError('full');
    writes++;
    kept = skips;
  }
}

void main() {
  var minute = 0;
  DateTime clock() => DateTime.utc(2026, 12, 1, 12, minute++);

  setUp(() => minute = 0);

  group('SkipLogService', () {
    test('a skip is remembered, newest first, and saved', () async {
      final store = _Store();
      final service = SkipLogService(store: store, clock: clock);
      service.record('yt:aaaaaaaaaaa');
      service.record('yt:bbbbbbbbbbb');
      expect([for (final s in service.skips) s.trackId], ['yt:bbbbbbbbbbb', 'yt:aaaaaaaaaaa']);
      await service.saved;
      expect([for (final s in store.kept) s.trackId], ['yt:bbbbbbbbbbb', 'yt:aaaaaaaaaaa']);
    });

    test('only the newest 400 are kept', () {
      final service = SkipLogService(store: _Store(), clock: clock);
      for (var i = 0; i < 450; i++) {
        service.record('yt:song$i');
      }
      expect(service.skips.length, maxEarlySkips);
      expect(service.skips.first.trackId, 'yt:song449');
    });

    test('an empty id is ignored', () async {
      final store = _Store();
      final service = SkipLogService(store: store, clock: clock);
      service.record('');
      await service.saved;
      expect(service.skips, isEmpty);
      expect(store.writes, 0);
    });

    test('load brings back what was saved, and keeps what was recorded before', () async {
      final store = _Store([
        EarlySkip(trackId: 'yt:old', at: DateTime.utc(2026, 11, 1)),
      ]);
      final service = SkipLogService(store: store, clock: clock);
      service.record('yt:new');
      await service.load();
      expect([for (final s in service.skips) s.trackId], ['yt:new', 'yt:old']);
    });

    test('a file that cannot be read leaves the list as it is', () async {
      final service = SkipLogService(store: _Store()..failRead = true, clock: clock);
      await service.load();
      expect(service.skips, isEmpty);
    });

    test('a failed save does not stop the list or the saves after it', () async {
      final store = _Store()..failWrite = true;
      final service = SkipLogService(store: store, clock: clock);
      service.record('yt:aaaaaaaaaaa');
      await service.saved;
      expect(service.skips.length, 1);
      store.failWrite = false;
      service.record('yt:bbbbbbbbbbb');
      await service.saved;
      expect(store.kept.length, 2);
    });

    test('a song skipped three times lately is heavily skipped', () {
      final service = SkipLogService(store: _Store(), clock: clock);
      for (var i = 0; i < 3; i++) {
        service.record('yt:aaaaaaaaaaa');
      }
      service.record('yt:bbbbbbbbbbb');
      expect(service.heavilySkipped(), {'yt:aaaaaaaaaaa'});
    });

    test('forget removes every skip of one song, saves, and leaves the others', () async {
      final store = _Store();
      final service = SkipLogService(store: store, clock: clock);
      service.record('yt:aaaaaaaaaaa');
      service.record('yt:bbbbbbbbbbb');
      service.record('yt:aaaaaaaaaaa');
      expect(service.forget('yt:aaaaaaaaaaa'), isTrue);
      expect([for (final s in service.skips) s.trackId], ['yt:bbbbbbbbbbb']);
      await service.saved;
      expect([for (final s in store.kept) s.trackId], ['yt:bbbbbbbbbbb']);
    });

    test('forgetting a song with no skips changes nothing, and lets it out of heavilySkipped', () async {
      final store = _Store();
      final service = SkipLogService(store: store, clock: clock);
      await service.saved;
      final writes = store.writes;
      expect(service.forget('yt:zzzzzzzzzzz'), isFalse);
      await service.saved;
      expect(store.writes, writes);

      for (var i = 0; i < 3; i++) {
        service.record('yt:aaaaaaaaaaa');
      }
      expect(service.heavilySkipped().contains('yt:aaaaaaaaaaa'), isTrue);
      service.forget('yt:aaaaaaaaaaa');
      expect(service.heavilySkipped().contains('yt:aaaaaaaaaaa'), isFalse);
    });
  });
}
