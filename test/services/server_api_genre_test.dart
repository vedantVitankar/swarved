import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:swarved/models/genre.dart';
import 'package:swarved/models/genre_songs.dart';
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

const _songs = '''
  {"ok": true, "genre": {"id": "lofi", "name": "Lofi"},
   "results": [{"id": "sJV8kbT1MEU", "title": "Forest Lake Walk",
                "artist": "No Spirit", "durationSeconds": 177,
                "thumbnailUrl": "https://i.ytimg.com/vi/sJV8kbT1MEU/a.jpg"}]}''';

void main() {
  group('ServerConfig genres', () {
    test('the catalogue is at /api/genres', () {
      expect(const ServerConfig().genresUri().path, '/api/genres');
    });

    test('a genre carries its id, her languages and the limit', () {
      final uri = const ServerConfig().genreUri('lofi', ['hi', 'en']);
      expect(uri.path, '/api/genre');
      expect(uri.queryParameters, {'id': 'lofi', 'langs': 'hi,en', 'limit': '30'});
    });

    test('her own words are sent as they are', () {
      final uri = const ServerConfig().genreSearchUri('slow dance & rain', ['hi']);
      expect(uri.path, '/api/genre-search');
      expect(uri.queryParameters['q'], 'slow dance & rain');
      expect(uri.queryParameters['langs'], 'hi');
    });
  });

  group('ServerApi genres', () {
    test('reads the catalogue with the token', () async {
      late http.Request seen;
      final api = _api((request) async {
        seen = request;
        return _json('''
          {"genres": [{"id": "lofi", "name": "Lofi", "language": "any", "kind": "genre"}],
           "languages": []}''');
      });
      final result = await api.genres();
      expect(seen.headers['X-Token'], 'secret');
      final catalog = (result as ServerOk<GenreCatalog>).value;
      expect(catalog.genres.single.id, 'lofi');
    });

    test('reads the songs of a genre', () async {
      late http.Request seen;
      final api = _api((request) async {
        seen = request;
        return _json(_songs);
      });
      final result = await api.genreSongs('lofi', ['hi', 'en']);
      expect(seen.url.path, '/api/genre');
      expect(seen.url.queryParameters['id'], 'lofi');
      expect(seen.url.queryParameters['langs'], 'hi,en');
      final answer = (result as ServerOk<GenreAnswer>).value;
      expect(answer.found!.title, 'Lofi');
      expect(answer.found!.songs.single.id, 'sJV8kbT1MEU');
    });

    test('a genre the server no longer has comes back as its reason', () async {
      final api = _api(
        (_) async => _json('{"ok": false, "reason": "unknown_genre"}'),
      );
      final result = await api.genreSongs('gone', ['hi']);
      final answer = (result as ServerOk<GenreAnswer>).value;
      expect(answer.problem, GenreProblem.unknownGenre);
    });

    test('searches her own words', () async {
      late http.Request seen;
      final api = _api((request) async {
        seen = request;
        return _json(
          '{"ok": true, "query": "rainy night", "results": []}',
        );
      });
      final result = await api.genreSearch('rainy night', ['en']);
      expect(seen.url.path, '/api/genre-search');
      expect(seen.url.queryParameters['q'], 'rainy night');
      final answer = (result as ServerOk<GenreAnswer>).value;
      expect(answer.found!.songs, isEmpty);
    });

    test('no token is unauthorized and nothing is sent', () async {
      var sent = false;
      final api = _api((_) async {
        sent = true;
        return _json('{}');
      }, token: null);
      expect(await api.genres(), isA<ServerUnauthorized<GenreCatalog>>());
      expect(await api.genreSongs('lofi', ['hi']), isA<ServerUnauthorized<GenreAnswer>>());
      expect(sent, isFalse);
    });

    test('a server error is unavailable and a wrong shape is unexpected', () async {
      expect(
        await _api((_) async => _json('{}', 504)).genreSongs('lofi', ['hi']),
        isA<ServerUnavailable<GenreAnswer>>(),
      );
      expect(
        await _api((_) async => _json('{"ok": "maybe"}')).genreSearch('rain', ['hi']),
        isA<ServerUnexpected<GenreAnswer>>(),
      );
    });
  });
}
