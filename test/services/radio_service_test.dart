import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:swarved/models/track.dart';
import 'package:swarved/services/radio_service.dart';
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

Track _yt(String id) => Track.youtube(
      videoId: id,
      title: 'Song $id',
      artist: 'A',
      duration: const Duration(seconds: 200),
    );

Track _local(String path) => Track(
      filePath: path,
      title: 'Local',
      artist: 'Her',
      album: '',
      duration: const Duration(seconds: 200),
      folder: 'Music',
    );

const _answer = '''
  {"results": [
    {"id": "bbbbbbbbbbb", "title": "Two", "artist": "B",
     "durationSeconds": 180, "thumbnailUrl": "https://x/b.jpg"},
    {"id": "ccccccccccc", "title": "Three", "artist": "C",
     "durationSeconds": 190, "thumbnailUrl": null}]}''';

void main() {
  group('ServerApi.radio', () {
    test('sends the ids and the limit with the token, and reads the songs', () async {
      late http.Request seen;
      final api = _api((request) async {
        seen = request;
        return _json(_answer);
      });

      final result = await api.radio(['aaaaaaaaaaa', 'zzzzzzzzzzz'], limit: 25);

      expect(seen.method, 'GET');
      expect(seen.headers['X-Token'], 'secret');
      expect(seen.url.path, '/api/radio');
      expect(seen.url.queryParameters['ids'], 'aaaaaaaaaaa,zzzzzzzzzzz');
      expect(seen.url.queryParameters['limit'], '25');
      final songs = (result as ServerOk).value;
      expect([for (final s in songs) s.id], ['bbbbbbbbbbb', 'ccccccccccc']);
    });

    test('no token is unauthorized and nothing is sent', () async {
      var sent = false;
      final api = _api((_) async {
        sent = true;
        return _json('{}');
      }, token: null);
      expect(await api.radio(['aaaaaaaaaaa']), isA<ServerUnauthorized>());
      expect(sent, isFalse);
    });

    test('a server error is unavailable', () async {
      final api = _api((_) async => _json('{}', 502));
      expect(await api.radio(['aaaaaaaaaaa']), isA<ServerUnavailable>());
    });
  });

  group('RadioService.similarTo', () {
    test('answers the songs as tracks, best first', () async {
      final service = RadioService(api: _api((_) async => _json(_answer)));
      final songs = await service.similarTo([_yt('aaaaaaaaaaa')]);
      expect([for (final t in songs!) t.id], ['yt:bbbbbbbbbbb', 'yt:ccccccccccc']);
      expect(songs.first.title, 'Two');
    });

    test('only YouTube songs are sent as seeds', () async {
      late Uri seen;
      final service = RadioService(api: _api((request) async {
        seen = request.url;
        return _json(_answer);
      }));
      await service.similarTo([_local('/m/x.mp3'), _yt('aaaaaaaaaaa')]);
      expect(seen.queryParameters['ids'], 'aaaaaaaaaaa');
    });

    test('only local songs means nothing is asked and the answer is null', () async {
      var sent = false;
      final service = RadioService(api: _api((_) async {
        sent = true;
        return _json(_answer);
      }));
      expect(await service.similarTo([_local('/m/x.mp3')]), isNull);
      expect(sent, isFalse);
    });

    test('a server that can not be reached is null, not an empty list', () async {
      final service = RadioService(api: _api((_) async => _json('{}', 504)));
      expect(await service.similarTo([_yt('aaaaaaaaaaa')]), isNull);
    });

    test('a server with nothing to offer is an empty list', () async {
      final service = RadioService(api: _api((_) async => _json('{"results": []}')));
      expect(await service.similarTo([_yt('aaaaaaaaaaa')]), isEmpty);
    });
  });
}
