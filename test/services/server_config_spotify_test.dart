import 'package:flutter_test/flutter_test.dart';
import 'package:swarved/services/server_config.dart';

void main() {
  group('ServerConfig Spotify import', () {
    test('the playlist is read from /api/spotify-playlist with the link intact', () {
      const link = 'https://open.spotify.com/playlist/3IYpUC5bEQZ2dyCh7YW9VQ?si=abc';
      final uri = const ServerConfig().spotifyPlaylistUri(link);
      expect(uri.host, 'swarved.duckdns.org');
      expect(uri.path, '/api/spotify-playlist');
      expect(uri.queryParameters['url'], link);
    });

    test('songs are matched at /api/spotify-match', () {
      final uri = const ServerConfig().spotifyMatchUri();
      expect(uri.host, 'swarved.duckdns.org');
      expect(uri.path, '/api/spotify-match');
    });
  });
}
