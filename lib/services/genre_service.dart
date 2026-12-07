import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/genre.dart';
import '../utils/genre_picks.dart';

/// The genres Home offered on one day, by id, as they are kept on the device
/// so the same eight show all day.
class StoredGenres {
  const StoredGenres({required this.day, required this.ids});

  /// "2026-12-05".
  final String day;
  final List<String> ids;

  Map<String, Object?> toJson() => {'version': 1, 'day': day, 'ids': ids};

  static StoredGenres? tryParse(Object? json) {
    if (json is! Map) return null;
    final day = json['day'];
    final ids = json['ids'];
    if (day is! String || ids is! List) return null;
    return StoredGenres(
      day: day,
      ids: [
        for (final id in ids)
          if (id is String && id.isNotEmpty) id,
      ],
    );
  }
}

/// Where the day's genres are kept between runs.
abstract interface class GenreStore {
  Future<StoredGenres?> read();
  Future<void> write(StoredGenres genres);
}

class SharedPrefsGenreStore implements GenreStore {
  static const _key = 'discover_genres_v1';

  @override
  Future<StoredGenres?> read() async {
    final raw = (await SharedPreferences.getInstance()).getString(_key);
    if (raw == null) return null;
    try {
      return StoredGenres.tryParse(jsonDecode(raw));
    } on FormatException {
      return null;
    }
  }

  @override
  Future<void> write(StoredGenres genres) async {
    await (await SharedPreferences.getInstance())
        .setString(_key, jsonEncode(genres.toJson()));
  }
}

/// The server's genres, or null when it could not be reached.
typedef FetchGenres = Future<GenreCatalog?> Function();

/// The eight genres Home offers: picked at random from the server's
/// catalogue, in the languages she chose, leaving out the ones she already
/// has a playlist for. The same eight all day; Refresh picks again.
class GenreService extends ChangeNotifier {
  GenreService({
    required GenreStore store,
    required FetchGenres fetch,
    required List<String> Function() languages,
    required List<String> Function() playlistNames,
    DateTime Function()? clock,
    Random? random,
  })  : _store = store,
        _fetch = fetch,
        _languages = languages,
        _playlistNames = playlistNames,
        _clock = clock ?? DateTime.now,
        _random = random;

  /// After a try that gave nothing, how long until the next one.
  static const Duration retryAfter = Duration(minutes: 5);

  final GenreStore _store;
  final FetchGenres _fetch;
  final List<String> Function() _languages;
  final List<String> Function() _playlistNames;
  final DateTime Function() _clock;
  final Random? _random;

  List<Genre> _catalog = const [];
  List<String> _pickedIds = const [];
  String? _day;
  bool _loading = false;
  bool _disposed = false;
  DateTime? _failedAt;
  Future<void> _writing = Future.value();

  /// The genres to show, in order. Empty until the catalogue is there.
  List<Genre> get picks {
    final byId = {for (final genre in _catalog) genre.id: genre};
    return [
      for (final id in _pickedIds)
        if (byId[id] != null && _stillEligible(byId[id]!)) byId[id]!,
    ];
  }

  bool get loading => _loading;

  /// Completes when the last picks have been saved. For tests.
  Future<void> get saved => _writing;

  String _today() {
    final now = _clock();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${now.year}-${two(now.month)}-${two(now.day)}';
  }

  bool _stillEligible(Genre genre) =>
      genre.isAnyLanguage || _languages().contains(genre.language);

  /// Reads what was offered earlier. Never throws.
  Future<void> load() async {
    try {
      final stored = await _store.read();
      if (stored == null || _pickedIds.isNotEmpty) return;
      _pickedIds = stored.ids;
      _day = stored.day;
      _notify();
    } catch (error) {
      debugPrint('Discover genres could not be read: $error');
    }
  }

  /// Gets the catalogue if it is not there, and picks today's genres when
  /// there are none for today, or when a language she turned off left a gap.
  /// Cheap to call: it does nothing when all is in place.
  Future<void> ensureFresh() async {
    if (_loading) return;
    // After a try that gave nothing, wait before trying again, so a screen
    // that asks on every rebuild cannot loop.
    final failed = _failedAt;
    if (failed != null && _clock().difference(failed) < retryAfter) return;
    final current = picks;
    final complete = _catalog.isNotEmpty &&
        _day == _today() &&
        current.length == _pickedIds.length &&
        current.isNotEmpty;
    if (complete) return;
    await _make();
  }

  /// Picks eight new genres now.
  Future<void> refresh() async {
    if (_loading) return;
    await _make();
  }

  Future<void> _make() async {
    _loading = true;
    _notify();
    try {
      if (_catalog.isEmpty) {
        final catalog = await _fetch();
        if (catalog == null || catalog.genres.isEmpty) {
          _failedAt = _clock();
          return;
        }
        _catalog = catalog.genres;
        _failedAt = null;
      }
      final eligible = eligibleGenres(
        _catalog,
        languages: _languages(),
        playlistNames: _playlistNames(),
      );
      final picked = pickGenres(eligible, random: _random);
      if (picked.isEmpty) {
        _failedAt = _clock();
        return;
      }
      _failedAt = null;
      _pickedIds = [for (final genre in picked) genre.id];
      _day = _today();
      final stored = StoredGenres(day: _day!, ids: _pickedIds);
      _writing = _writing.then((_) => _store.write(stored)).catchError(
        (Object error) {
          debugPrint('Discover genres could not be saved: $error');
        },
      );
    } catch (error) {
      debugPrint('Discover genres could not be made: $error');
      _failedAt = _clock();
    } finally {
      _loading = false;
      _notify();
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
