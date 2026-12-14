import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/blocked_song.dart';
import '../models/track.dart';

/// The most songs kept on the list: the newest.
const int maxBlockedSongs = 500;

/// Where the "Don't play this" list is kept between runs.
abstract interface class BlockedSongsStore {
  Future<List<BlockedSong>> read();
  Future<void> write(List<BlockedSong> songs);
}

/// Kept on the device. The test copy of the app keeps its own list, so
/// nothing blocked while trying things out ever reaches hers.
class SharedPrefsBlockedSongsStore implements BlockedSongsStore {
  SharedPrefsBlockedSongsStore({this.profile, this.defaultProfile});

  /// The profile this copy of the app is, and the one whose list keeps the
  /// plain name (hers).
  final String? profile;
  final String? defaultProfile;

  String get key => profile == null || profile == defaultProfile
      ? 'blocked_songs_v1'
      : 'blocked_songs_${profile}_v1';

  @override
  Future<List<BlockedSong>> read() async {
    final raw = (await SharedPreferences.getInstance()).getString(key);
    if (raw == null) return const [];
    try {
      final body = jsonDecode(raw);
      if (body is! List) return const [];
      return [
        for (final item in body)
          if (BlockedSong.tryParse(item) case final song?) song,
      ];
    } on FormatException {
      return const []; // damaged: the next save replaces it
    }
  }

  @override
  Future<void> write(List<BlockedSong> songs) async {
    await (await SharedPreferences.getInstance()).setString(
      key,
      jsonEncode([for (final song in songs) song.toJson()]),
    );
  }
}

/// The songs she said "Don't play this" to, newest first. They are left out
/// of everything the app picks for her: autoplay, radio, her mixes, genre
/// pages and suggested songs. She can still search for one and play it on
/// purpose. Only YouTube songs can be blocked: local songs are never picked
/// for her anyway.
class BlockedSongsService extends ChangeNotifier {
  BlockedSongsService({
    required BlockedSongsStore store,
    DateTime Function()? clock,
  })  : _store = store,
        _clock = clock ?? DateTime.now;

  final BlockedSongsStore _store;
  final DateTime Function() _clock;

  List<BlockedSong> _songs = const [];
  Set<String> _ids = const {};
  Future<void> _writing = Future.value();
  bool _disposed = false;

  /// Newest first.
  List<BlockedSong> get songs => _songs;

  /// The [Track.id] of every blocked song.
  Set<String> get ids => _ids;

  bool isBlocked(String id) => _ids.contains(id);

  /// Whether [track] can be put on the list at all.
  static bool canBlock(Track track) =>
      !track.isLocal && (track.videoId ?? '').isNotEmpty;

  /// Completes when every change so far has been saved. For tests.
  Future<void> get saved => _writing;

  /// Reads the saved list. Never throws. Anything blocked before it finished
  /// stays, and a song taken off meanwhile is not put back.
  Future<void> load() async {
    try {
      final found = await _store.read();
      if (found.isEmpty) return;
      final seen = {..._ids};
      _set([
        ..._songs,
        for (final song in found)
          if (seen.add(song.id)) song,
      ]);
      _notify();
    } catch (error) {
      debugPrint('Blocked songs could not be read: $error');
    }
  }

  /// Puts [track] on the list. Answers false when nothing changed: a local
  /// song, or one already there.
  bool block(Track track) {
    if (!canBlock(track) || _ids.contains(track.id)) return false;
    _set([BlockedSong.of(track, _clock()), ..._songs]);
    _save();
    _notify();
    return true;
  }

  /// Takes the song with [id] off the list. Answers false when it wasn't on.
  bool unblock(String id) {
    if (!_ids.contains(id)) return false;
    _set([
      for (final song in _songs)
        if (song.id != id) song,
    ]);
    _save();
    _notify();
    return true;
  }

  void _set(List<BlockedSong> songs) {
    _songs = List.unmodifiable(songs.take(maxBlockedSongs));
    _ids = Set.unmodifiable({for (final song in _songs) song.id});
  }

  void _save() {
    final snapshot = List.of(_songs);
    _writing = _writing.then((_) => _store.write(snapshot)).catchError((
      Object error,
    ) {
      debugPrint('Blocked songs could not be saved: $error');
    });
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
