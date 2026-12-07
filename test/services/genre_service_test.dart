import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:swarved/models/genre.dart';
import 'package:swarved/services/genre_service.dart';

class _Store implements GenreStore {
  StoredGenres? kept;
  int writes = 0;
  bool failRead = false;
  bool failWrite = false;

  @override
  Future<StoredGenres?> read() async {
    if (failRead) throw StateError('locked');
    return kept;
  }

  @override
  Future<void> write(StoredGenres genres) async {
    if (failWrite) throw StateError('full');
    writes++;
    kept = genres;
  }
}

GenreCatalog _catalog() => GenreCatalog([
      for (var i = 0; i < 10; i++)
        Genre(id: 'hi$i', name: 'Hindi Style $i', language: 'hi', isMood: false),
      for (var i = 0; i < 10; i++)
        Genre(id: 'en$i', name: 'English Style $i', language: 'en', isMood: false),
      for (var i = 0; i < 8; i++)
        Genre(id: 'any$i', name: 'Any Style $i', language: 'any', isMood: i.isEven),
    ]);

void main() {
  late _Store store;
  late DateTime now;
  var fetches = 0;
  var fetchWorks = true;
  var languages = <String>['hi', 'en'];
  var playlistNames = <String>[];

  GenreService make() => GenreService(
        store: store,
        fetch: () async {
          fetches++;
          return fetchWorks ? _catalog() : null;
        },
        languages: () => languages,
        playlistNames: () => playlistNames,
        clock: () => now,
        random: Random(7),
      );

  setUp(() {
    store = _Store();
    now = DateTime.utc(2026, 12, 5, 9);
    fetches = 0;
    fetchWorks = true;
    languages = ['hi', 'en'];
    playlistNames = [];
  });

  group('GenreService', () {
    test('picks eight genres and saves them', () async {
      final service = make();
      await service.ensureFresh();
      expect(service.picks.length, 8);
      expect(service.loading, isFalse);
      await service.saved;
      expect(store.kept!.day, '2026-12-05');
      expect(store.kept!.ids.length, 8);
    });

    test('the same eight all day, and the catalogue is fetched once', () async {
      final service = make();
      await service.ensureFresh();
      final first = [for (final g in service.picks) g.id];
      await service.ensureFresh();
      await service.ensureFresh();
      expect([for (final g in service.picks) g.id], first);
      expect(fetches, 1);
    });

    test('tomorrow brings new genres without fetching the catalogue again', () async {
      final service = make();
      await service.ensureFresh();
      final first = [for (final g in service.picks) g.id];
      now = DateTime.utc(2026, 12, 6, 8);
      await service.ensureFresh();
      expect([for (final g in service.picks) g.id], isNot(equals(first)));
      expect(fetches, 1);
      await service.saved;
      expect(store.kept!.day, '2026-12-06');
    });

    test('refresh picks again at once', () async {
      final service = make();
      await service.ensureFresh();
      final first = [for (final g in service.picks) g.id];
      await service.refresh();
      expect([for (final g in service.picks) g.id], isNot(equals(first)));
      expect(service.picks.length, 8);
    });

    test('tells listeners when it starts and when it is done', () async {
      final service = make();
      final seen = <bool>[];
      service.addListener(() => seen.add(service.loading));
      await service.ensureFresh();
      expect(seen.first, isTrue);
      expect(seen.last, isFalse);
    });

    test('genres she already has a playlist for are not offered', () async {
      playlistNames = ['Hindi Style 0', 'English Style 1', 'my any style 2 mix'];
      final service = make();
      await service.ensureFresh();
      final ids = {for (final g in service.picks) g.id};
      expect(ids.contains('hi0'), isFalse);
      expect(ids.contains('en1'), isFalse);
      expect(ids.contains('any2'), isFalse);
    });

    test('a language turned off takes its genres away and fills the gap', () async {
      final service = make();
      await service.ensureFresh();
      languages = ['hi'];
      expect(service.picks.every((g) => g.language != 'en'), isTrue);
      await service.ensureFresh();
      expect(service.picks.length, 8);
      expect(service.picks.every((g) => g.language != 'en'), isTrue);
    });

    test('a language turned on is used at the next refresh', () async {
      languages = ['hi'];
      final service = make();
      await service.ensureFresh();
      languages = ['hi', 'en'];
      await service.refresh();
      expect(service.picks.any((g) => g.language == 'en'), isTrue);
    });

    test('a saved day is shown at once, then replaced the next day', () async {
      final first = make();
      await first.ensureFresh();
      await first.saved;

      final second = make();
      await second.load();
      expect(second.picks, isEmpty, reason: 'no catalogue yet, nothing to show');
      await second.ensureFresh();
      expect([for (final g in second.picks) g.id],
          [for (final g in first.picks) g.id]);
    });

    test('a server that cannot be reached shows nothing and waits before trying again', () async {
      fetchWorks = false;
      final service = make();
      await service.ensureFresh();
      expect(service.picks, isEmpty);
      expect(service.loading, isFalse);
      await service.ensureFresh();
      expect(fetches, 1, reason: 'not again so soon');

      fetchWorks = true;
      now = now.add(const Duration(minutes: 6));
      await service.ensureFresh();
      expect(fetches, 2);
      expect(service.picks.length, 8);
    });

    test('an empty catalogue is a failed try', () async {
      final service = GenreService(
        store: store,
        fetch: () async => const GenreCatalog([]),
        languages: () => languages,
        playlistNames: () => playlistNames,
        clock: () => now,
      );
      await service.ensureFresh();
      expect(service.picks, isEmpty);
      await service.ensureFresh();
      expect(service.loading, isFalse);
    });

    test('with nothing to offer it does not loop', () async {
      languages = ['ko'];
      final service = make();
      var told = 0;
      service.addListener(() => told++);
      await service.ensureFresh();
      final after = told;
      await service.ensureFresh();
      await service.ensureFresh();
      expect(told, after, reason: 'a screen asking on every rebuild must not loop');
    });

    test('a store that cannot be read or written does not stop the genres', () async {
      store
        ..failRead = true
        ..failWrite = true;
      final service = make();
      await service.load();
      await service.ensureFresh();
      await service.saved;
      expect(service.picks.length, 8);
    });
  });

  group('StoredGenres', () {
    test('survives being saved and read again', () {
      const stored = StoredGenres(day: '2026-12-05', ids: ['a', 'b']);
      final back = StoredGenres.tryParse(stored.toJson())!;
      expect(back.day, '2026-12-05');
      expect(back.ids, ['a', 'b']);
    });

    test('text that is not saved genres is null', () {
      expect(StoredGenres.tryParse(null), isNull);
      expect(StoredGenres.tryParse({'day': 5, 'ids': []}), isNull);
      expect(StoredGenres.tryParse({'day': 'd'}), isNull);
    });

    test('a bad id in the list is dropped', () {
      final back = StoredGenres.tryParse({'day': 'd', 'ids': ['a', 3, '', 'b']})!;
      expect(back.ids, ['a', 'b']);
    });
  });
}
