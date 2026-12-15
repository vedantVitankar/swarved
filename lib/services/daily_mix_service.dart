import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/daily_mix.dart';
import '../models/early_skip.dart';
import '../models/listen_entry.dart';
import '../models/playlist.dart';
import '../models/track.dart';
import '../utils/taste.dart';

/// Where the day's mixes are kept between runs.
abstract interface class DailyMixStore {
  Future<StoredMixes?> read();
  Future<void> write(StoredMixes mixes);
}

class SharedPrefsDailyMixStore implements DailyMixStore {
  static const _key = 'daily_mixes_v1';

  @override
  Future<StoredMixes?> read() async {
    final raw = (await SharedPreferences.getInstance()).getString(_key);
    if (raw == null) return null;
    try {
      return StoredMixes.tryParse(jsonDecode(raw));
    } on FormatException {
      return null;
    }
  }

  @override
  Future<void> write(StoredMixes mixes) async {
    await (await SharedPreferences.getInstance())
        .setString(_key, jsonEncode(mixes.toJson()));
  }
}

/// Songs like [seeds], best first, or null when the server could not be
/// asked. Null is "could not ask", not "no songs".
typedef SimilarSongs = Future<List<Track>?> Function(List<Track> seeds);

/// What the mixes are made from, read when they are made.
typedef TasteSources = ({
  List<Playlist> playlists,
  List<ListenEntry> log,
  List<EarlySkip> skips,
});

/// The Daily Mixes and "New for you", made once a day from what she likes and
/// kept on the device. Made again the next day, or when she asks.
class DailyMixService extends ChangeNotifier {
  DailyMixService({
    required DailyMixStore store,
    required SimilarSongs similar,
    required TasteSources Function() sources,
    Set<String> Function()? blocked,
    bool Function(String artist)? artistBlocked,
    DateTime Function()? clock,
    Random? random,
  })  : _store = store,
        _similar = similar,
        _sources = sources,
        _blocked = blocked,
        _artistBlocked = artistBlocked,
        _clock = clock ?? DateTime.now,
        _random = random;

  /// A mix needs at least this many new songs to be worth showing.
  static const int minMixSongs = 5;

  /// After a failed try, how long until the next one.
  static const Duration retryAfter = Duration(minutes: 10);

  final DailyMixStore _store;
  final SimilarSongs _similar;
  final TasteSources Function() _sources;

  /// The songs she said "Don't play this" to: never in a mix. Optional.
  final Set<String> Function()? _blocked;

  /// Whether an artist is blocked: none of their songs is in a mix.
  final bool Function(String artist)? _artistBlocked;
  final DateTime Function() _clock;
  final Random? _random;

  List<DailyMix> _mixes = const [];
  String? _day;
  bool _loading = false;
  bool _disposed = false;
  DateTime? _failedAt;
  Future<void> _writing = Future.value();

  List<DailyMix> get mixes => _mixes;

  /// True while the mixes are being made.
  bool get loading => _loading;

  /// Completes when the last made mixes have been saved. For tests.
  Future<void> get saved => _writing;

  DailyMix? byId(String id) {
    for (final mix in _mixes) {
      if (mix.id == id) return mix;
    }
    return null;
  }

  String _today() {
    final now = _clock();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${now.year}-${two(now.month)}-${two(now.day)}';
  }

  /// Reads yesterday's (or today's) mixes. Never throws.
  Future<void> load() async {
    try {
      final stored = await _store.read();
      if (stored == null || _mixes.isNotEmpty) return;
      _mixes = stored.mixes;
      // Mixes made the old way are shown until new ones are made, which is
      // the first time Home asks.
      _day = stored.style == currentMixStyle ? stored.day : null;
      _notify();
    } catch (error) {
      debugPrint('Daily mixes could not be read: $error');
    }
  }

  /// Makes the mixes when there are none for today. Cheap to call: it does
  /// nothing when today's are there, when they are being made, or soon after
  /// a failed try.
  Future<void> ensureFresh() async {
    if (_loading) return;
    if (_day == _today() && _mixes.isNotEmpty) return;
    final failed = _failedAt;
    if (failed != null && _clock().difference(failed) < retryAfter) return;
    await _make();
  }

  /// Makes new mixes now, whatever the day.
  Future<void> refresh() async {
    if (_loading) return;
    await _make();
  }

  Future<void> _make() async {
    final now = _clock();
    final sources = _sources();
    final taste = buildTaste(
      playlists: sources.playlists,
      log: sources.log,
      skips: sources.skips,
      now: now,
      blocked: _blocked?.call() ?? const {},
      artistBlocked: _artistBlocked,
    );
    final timePlan = planTimeMix(taste, log: sources.log, now: now);
    final plans = [
      ...planMixes(
        taste,
        playlists: sources.playlists,
        log: sources.log,
        now: now,
        random: _random,
      ),
      if (timePlan != null) timePlan,
    ];
    // Her own songs, from her listening alone: no server is asked.
    final onRepeat = planOnRepeat(taste, log: sources.log, now: now);
    final throwback =
        planThrowback(taste, log: sources.log, now: now, random: _random);
    final personal = [
      if (onRepeat != null) onRepeat,
      if (throwback != null) throwback,
    ];
    if (plans.isEmpty && personal.isEmpty) {
      // She doesn't know enough songs yet: look again in a little while.
      _failedAt = now;
      return;
    }

    _loading = true;
    _notify();
    try {
      final made = await Future.wait([
        for (final plan in plans) _build(plan, taste),
      ]);
      final fromServer = [
        for (final mix in made)
          if (mix != null && mix.tracks.length >= minMixSongs) mix,
      ];
      if (plans.isNotEmpty && fromServer.isEmpty) {
        // Keep what there was: yesterday's mixes beat none, and her own
        // songs alone should not replace them because the server was away.
        _failedAt = now;
        return;
      }
      final mixes = [...fromServer, ...personal];
      _failedAt = null;
      _mixes = mixes;
      _day = _today();
      final stored = StoredMixes(day: _day!, mixes: mixes);
      _writing = _writing.then((_) => _store.write(stored)).catchError(
        (Object error) {
          debugPrint('Daily mixes could not be saved: $error');
        },
      );
    } catch (error) {
      debugPrint('Daily mixes could not be made: $error');
      _failedAt = now;
    } finally {
      _loading = false;
      _notify();
    }
  }

  Future<DailyMix?> _build(MixPlan plan, Taste taste) async {
    final found = await _similar(plan.seeds);
    if (found == null) return null;
    final isBlocked = _artistBlocked;
    final radio = isBlocked == null
        ? found
        : [
            for (final track in found)
              if (!isBlocked(track.artist)) track,
          ];
    final tracks = assembleMix(plan, radio, taste);
    // A mix is new songs like hers: one that is mostly her own favourites
    // (the radio gave little) is not worth showing.
    final favourites = {for (final t in plan.favourites) t.id};
    final fresh = tracks.where((t) => !favourites.contains(t.id)).length;
    if (fresh < minMixSongs) return null;
    return DailyMix(
      id: plan.id,
      title: plan.title,
      subtitle: plan.subtitle,
      tracks: tracks,
    );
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
