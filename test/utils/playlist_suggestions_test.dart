import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:swarved/models/playlist.dart';
import 'package:swarved/models/playlist_item.dart';
import 'package:swarved/models/track.dart';
import 'package:swarved/utils/autoplay.dart';
import 'package:swarved/utils/playlist_suggestions.dart';

final _t0 = DateTime.utc(2026, 1, 1);

Track _yt(String id) => Track.youtube(
      videoId: id,
      title: 'Song $id',
      artist: 'A',
      duration: const Duration(seconds: 200),
    );

Track _local(String path, String title) => Track(
      filePath: path,
      title: title,
      artist: 'Her',
      album: '',
      duration: const Duration(seconds: 200),
      folder: 'Music',
    );

Playlist _playlist(List<Track> tracks) => Playlist(
      id: 'pl_1',
      name: 'Mine',
      kind: PlaylistKind.user,
      items: [
        for (final track in tracks)
          PlaylistItem.fromTrack(track, addedAt: _t0),
      ],
      createdAt: _t0,
      updatedAt: _t0,
    );

List<String> _ids(List<Track> tracks) => [for (final t in tracks) t.id];

void main() {
  group('suggestionSeeds', () {
    test('picks up to six of the playlist\'s YouTube songs', () {
      final playlist = _playlist([for (var i = 0; i < 30; i++) _yt('id_$i')]);
      final seeds = suggestionSeeds(playlist, random: Random(1));
      expect(seeds.length, autoplaySeedCount);
      final ids = _ids(seeds);
      expect(ids.toSet().length, ids.length, reason: 'each song once');
    });

    test('a different part of the playlist is picked each time', () {
      final playlist = _playlist([for (var i = 0; i < 40; i++) _yt('id_$i')]);
      final first = suggestionSeeds(playlist, random: Random(1));
      final second = suggestionSeeds(playlist, random: Random(2));
      expect(_ids(first), isNot(equals(_ids(second))));
    });

    test('local songs are never seeds', () {
      final playlist = _playlist([
        _local('/m/a.mp3', 'A'),
        _yt('id_a'),
        _local('/m/b.mp3', 'B'),
      ]);
      expect(_ids(suggestionSeeds(playlist)), ['yt:id_a']);
    });

    test('a playlist of only local songs has no seeds', () {
      final playlist = _playlist([_local('/m/a.mp3', 'A')]);
      expect(suggestionSeeds(playlist), isEmpty);
    });

    test('an empty playlist has no seeds', () {
      expect(suggestionSeeds(_playlist(const [])), isEmpty);
    });

    test('a short playlist gives all of its songs', () {
      final playlist = _playlist([_yt('id_a'), _yt('id_b')]);
      expect(
        _ids(suggestionSeeds(playlist)).toSet(),
        {'yt:id_a', 'yt:id_b'},
      );
    });
  });

  group('chooseSuggestions', () {
    test('leaves out what is already in the playlist, keeping the order', () {
      final found = [_yt('id_1'), _yt('id_2'), _yt('id_3')];
      final chosen = chooseSuggestions(found, inPlaylist: ['yt:id_2']);
      expect(_ids(chosen), ['yt:id_1', 'yt:id_3']);
    });

    test('shows at most ten', () {
      final found = [for (var i = 0; i < 30; i++) _yt('id_$i')];
      expect(chooseSuggestions(found, inPlaylist: const []).length, 10);
    });

    test('a song listed twice comes once', () {
      final chosen = chooseSuggestions(
        [_yt('id_1'), _yt('id_1'), _yt('id_2')],
        inPlaylist: const [],
      );
      expect(_ids(chosen), ['yt:id_1', 'yt:id_2']);
    });

    test('nothing found is nothing to suggest', () {
      expect(chooseSuggestions(const [], inPlaylist: const []), isEmpty);
    });
  });

  group('stillSuggested', () {
    test('a song disappears once it is in the playlist', () {
      final suggestions = [_yt('id_1'), _yt('id_2'), _yt('id_3')];
      final playlist = _playlist([_yt('id_2')]);
      expect(_ids(stillSuggested(suggestions, playlist)), ['yt:id_1', 'yt:id_3']);
    });

    test('with none added, every suggestion stays', () {
      final suggestions = [_yt('id_1'), _yt('id_2')];
      expect(stillSuggested(suggestions, _playlist(const [])).length, 2);
    });
  });
}
