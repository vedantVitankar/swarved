import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/early_skip.dart';
import '../utils/taste.dart';

/// How many early skips are kept: the newest.
const int maxEarlySkips = 400;

/// Where the early skips are kept between runs.
abstract interface class SkipLogStore {
  Future<List<EarlySkip>> read();
  Future<void> write(List<EarlySkip> skips);
}

class SharedPrefsSkipLogStore implements SkipLogStore {
  static const _key = 'early_skips_v1';

  @override
  Future<List<EarlySkip>> read() async {
    final raw = (await SharedPreferences.getInstance()).getString(_key);
    if (raw == null) return const [];
    try {
      final body = jsonDecode(raw);
      if (body is! List) return const [];
      return [
        for (final item in body)
          if (EarlySkip.tryParse(item) case final skip?) skip,
      ];
    } on FormatException {
      return const []; // damaged: the next save replaces it
    }
  }

  @override
  Future<void> write(List<EarlySkip> skips) async {
    await (await SharedPreferences.getInstance()).setString(
      _key,
      jsonEncode([for (final skip in skips) skip.toJson()]),
    );
  }
}

/// The songs she moved on from within seconds, newest first. The player
/// records one each time; the mixes and autoplay read them.
class SkipLogService {
  SkipLogService({required SkipLogStore store, DateTime Function()? clock})
      : _store = store,
        _clock = clock ?? DateTime.now;

  final SkipLogStore _store;
  final DateTime Function() _clock;

  List<EarlySkip> _skips = const [];
  Future<void> _writing = Future.value();

  /// Newest first.
  List<EarlySkip> get skips => _skips;

  /// Completes when everything recorded so far has been saved. For tests.
  Future<void> get saved => _writing;

  /// Reads the saved skips. Never throws. Anything recorded before it
  /// finished stays on top.
  Future<void> load() async {
    try {
      final found = await _store.read();
      _skips = [..._skips, ...found].take(maxEarlySkips).toList();
    } catch (error) {
      debugPrint('Early skips could not be read: $error');
    }
  }

  /// The songs she has skipped within seconds [heavySkipCount] times or more
  /// lately: left out of autoplay, suggestions and her mixes.
  Set<String> heavilySkipped() => heavilySkippedIds(_skips, _clock());

  /// Forgets every early skip of [trackId], so the song can come back into
  /// her mixes and autoplay. Answers false when there were none.
  bool forget(String trackId) {
    final kept = [
      for (final skip in _skips)
        if (skip.trackId != trackId) skip,
    ];
    if (kept.length == _skips.length) return false;
    _skips = kept;
    _save();
    return true;
  }

  /// She moved on from [trackId] within seconds.
  void record(String trackId) {
    if (trackId.isEmpty) return;
    _skips = [EarlySkip(trackId: trackId, at: _clock()), ..._skips]
        .take(maxEarlySkips)
        .toList();
    _save();
  }

  void _save() {
    final snapshot = List.of(_skips);
    _writing = _writing.then((_) => _store.write(snapshot)).catchError(
      (Object error) {
        debugPrint('Early skips could not be saved: $error');
      },
    );
  }
}
