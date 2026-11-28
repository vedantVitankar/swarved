import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:swarved/models/spotify_import.dart';
import 'package:swarved/services/secure_token_store.dart';
import 'package:swarved/services/server_api.dart';
import 'package:swarved/services/server_config.dart';

class _FakeTokenStore implements TokenStore {
  _FakeTokenStore(this.token);

  String? token;

  @override
  Future<String?> readToken() async => token;

  @override
  Future<void> writeToken(String value) async => token = value;

  @override
  Future<void> deleteToken() async => token = null;
}

http.Response _json(String body, [int status = 200]) => http.Response(
      body,
      status,
      headers: {'content-type': 'application/json'},
    );

ServerApi _api(MockClientHandler handler, {String? token = 'secret'}) {
  return ServerApi(
    config: const ServerConfig(),
    tokenStore: _FakeTokenStore(token),
    client: MockClient(handler),
  );
}

const _link =
    'https://open.spotify.com/playlist/3IYpUC5bEQZ2dyCh7YW9VQ?si=373b0c1044214152';
const _songs = [
  SpotifySong(title: 'Only You', artist: 'Rave The Storm, RAINE', durationSeconds: 178),
  SpotifySong(title: 'Vente Pa\' Ca', artist: 'ALEX BARDIN', durationSeconds: 219),
];

void main() {
  group('ServerApi.readSpotifyPlaylist', () {
    test('sends the token and the link, and reads the playlist', () async {
      late http.Request seen;
      final api = _api((request) async {
        seen = request;
        return _json('''
          {"ok": true, "title": "House Bangers", "skipped": 0,
           "truncated": false,
           "songs": [{"id": "1", "title": "Only You",
                      "artist": "Rave The Storm, RAINE",
                      "durationSeconds": 178}]}''');
      });

      final result = await api.readSpotifyPlaylist(_link);

      expect(seen.method, 'GET');
      expect(seen.headers['X-Token'], 'secret');
      expect(seen.url.path, '/api/spotify-playlist');
      expect(seen.url.queryParameters['url'], _link);
      final answer = (result as ServerOk<SpotifyPlaylistAnswer>).value;
      expect(answer.playlist!.title, 'House Bangers');
      expect(answer.playlist!.songs.single.title, 'Only You');
    });

    test('a link the server refuses comes back as its reason', () async {
      final api = _api(
        (_) async => _json('{"ok": false, "reason": "short_link"}'),
      );
      final result = await api.readSpotifyPlaylist(_link);
      final answer = (result as ServerOk<SpotifyPlaylistAnswer>).value;
      expect(answer.problem, SpotifyImportProblem.shortLink);
    });

    test('no token is unauthorized, and nothing is sent', () async {
      var sent = false;
      final api = _api((_) async {
        sent = true;
        return _json('{}');
      }, token: null);
      expect(
        await api.readSpotifyPlaylist(_link),
        isA<ServerUnauthorized<SpotifyPlaylistAnswer>>(),
      );
      expect(sent, isFalse);
    });

    test('a server error is unavailable, a wrong shape is unexpected', () async {
      expect(
        await _api((_) async => _json('{}', 504)).readSpotifyPlaylist(_link),
        isA<ServerUnavailable<SpotifyPlaylistAnswer>>(),
      );
      expect(
        await _api((_) async => _json('{"ok": "maybe"}'))
            .readSpotifyPlaylist(_link),
        isA<ServerUnexpected<SpotifyPlaylistAnswer>>(),
      );
    });
  });

  group('ServerApi.matchSpotifySongs', () {
    test('posts the songs as JSON with the token and reads the answers', () async {
      late http.Request seen;
      final api = _api((request) async {
        seen = request;
        return _json('''
          {"results": [
            {"found": true, "id": "sJV8kbT1MEU", "title": "Only You",
             "artist": "Rave The Storm", "durationSeconds": 178,
             "thumbnailUrl": null},
            {"found": false}]}''');
      });

      final result = await api.matchSpotifySongs(_songs);

      expect(seen.method, 'POST');
      expect(seen.headers['X-Token'], 'secret');
      expect(seen.headers['Content-Type'], contains('application/json'));
      expect(seen.url.path, '/api/spotify-match');
      final sent = jsonDecode(seen.body) as Map<String, dynamic>;
      expect(sent['songs'], [
        {'title': 'Only You', 'artist': 'Rave The Storm, RAINE', 'durationSeconds': 178},
        {'title': 'Vente Pa\' Ca', 'artist': 'ALEX BARDIN', 'durationSeconds': 219},
      ]);
      final matches = (result as ServerOk<List<SpotifyMatch>>).value;
      expect(matches.map((m) => m.found).toList(), [true, false]);
      expect(matches.first.song!.id, 'sJV8kbT1MEU');
    });

    test('no token is unauthorized, and nothing is sent', () async {
      var sent = false;
      final api = _api((_) async {
        sent = true;
        return _json('{}');
      }, token: null);
      expect(
        await api.matchSpotifySongs(_songs),
        isA<ServerUnauthorized<List<SpotifyMatch>>>(),
      );
      expect(sent, isFalse);
    });

    test('a wrong token is unauthorized, a server error is unavailable', () async {
      expect(
        await _api((_) async => _json('{}', 401)).matchSpotifySongs(_songs),
        isA<ServerUnauthorized<List<SpotifyMatch>>>(),
      );
      expect(
        await _api((_) async => _json('{}', 502)).matchSpotifySongs(_songs),
        isA<ServerUnavailable<List<SpotifyMatch>>>(),
      );
    });

    test('the wrong number of answers is unexpected', () async {
      final api = _api(
        (_) async => _json('{"results": [{"found": false}]}'),
      );
      expect(
        await api.matchSpotifySongs(_songs),
        isA<ServerUnexpected<List<SpotifyMatch>>>(),
      );
    });
  });
}
