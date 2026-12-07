import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../models/genre.dart';
import '../models/genre_songs.dart';
import '../models/playlist_import.dart';
import '../models/prefetch_mode.dart';
import '../models/spotify_import.dart';
import '../models/youtube_result.dart';
import 'secure_token_store.dart';
import 'server_config.dart';

sealed class ServerResult<T> {
  const ServerResult();
}

final class ServerOk<T> extends ServerResult<T> {
  const ServerOk(this.value);
  final T value;
}

final class ServerUnauthorized<T> extends ServerResult<T> {
  const ServerUnauthorized();
}

final class ServerUnavailable<T> extends ServerResult<T> {
  const ServerUnavailable();
}

final class ServerUnexpected<T> extends ServerResult<T> {
  const ServerUnexpected();
}

class ServerApi {
  ServerApi({
    required ServerConfig config,
    required TokenStore tokenStore,
    http.Client? client,
  })  : _config = config,
        _tokenStore = tokenStore,
        _client = client ?? http.Client();

  static const _healthTimeout = Duration(seconds: 5);

  /// The server gives up on a search after 8 seconds. Waiting a little longer
  /// lets its answer arrive, instead of calling a healthy server unreachable.
  static const _searchTimeout = Duration(seconds: 10);

  /// The server gives up on reading a playlist after 30 seconds.
  static const _importTimeout = Duration(seconds: 40);

  /// Finding the songs of a genre reads playlists, which takes a few seconds
  /// the first time. The server gives up after 25.
  static const _genreTimeout = Duration(seconds: 40);

  /// A group of songs is searched side by side, usually in a few seconds.
  static const _matchTimeout = Duration(seconds: 60);

  /// The server only queues the work and answers straight away.
  static const _prefetchTimeout = Duration(seconds: 5);

  /// The most songs the server accepts in one prefetch request.
  static const maxPrefetchIds = 5;

  final ServerConfig _config;
  final TokenStore _tokenStore;
  final http.Client _client;

  Future<ServerResult<void>> healthCheck() {
    return _requestJson<void>(
      _config.healthUri,
      timeout: _healthTimeout,
      parse: (body) {
        if (body is! Map<String, dynamic> || body['ok'] != true) {
          throw const FormatException('unexpected health response');
        }
      },
    );
  }

  /// Searches YouTube Music through the server. Nothing is downloaded.
  ///
  /// Completing [abortTrigger] cancels the request. The result is then
  /// [ServerUnavailable], which the caller that aborted it should ignore.
  Future<ServerResult<List<YoutubeResult>>> searchSongs(
    String query, {
    int limit = 10,
    Future<void>? abortTrigger,
  }) {
    return _requestJson<List<YoutubeResult>>(
      _config.searchUri(query, limit: limit),
      timeout: _searchTimeout,
      abortTrigger: abortTrigger,
      parse: YoutubeResult.parseList,
    );
  }

  /// Asks the server to read the YouTube playlist at [link]. Nothing is
  /// downloaded: it only lists the songs. A link that can't be imported
  /// comes back as a [ServerOk] holding the reason.
  Future<ServerResult<PlaylistImportAnswer>> importPlaylist(String link) {
    return _requestJson<PlaylistImportAnswer>(
      _config.playlistImportUri(link),
      timeout: _importTimeout,
      parse: PlaylistImportAnswer.parse,
    );
  }

  /// Asks the server for songs like the YouTube songs [videoIds] (up to
  /// six), from YouTube Music's radio. Best first, the seeds left out.
  Future<ServerResult<List<YoutubeResult>>> radio(
    List<String> videoIds, {
    int limit = 40,
  }) {
    return _requestJson<List<YoutubeResult>>(
      _config.radioUri(videoIds, limit: limit),
      timeout: _searchTimeout,
      parse: YoutubeResult.parseList,
    );
  }

  /// The server's list of genres and moods.
  Future<ServerResult<GenreCatalog>> genres() {
    return _requestJson<GenreCatalog>(
      _config.genresUri(),
      timeout: _searchTimeout,
      parse: GenreCatalog.parse,
    );
  }

  /// The songs of the genre [id], in her [languages] (codes). A genre the
  /// server no longer has comes back as a [ServerOk] holding the reason.
  Future<ServerResult<GenreAnswer>> genreSongs(
    String id,
    List<String> languages,
  ) {
    return _requestJson<GenreAnswer>(
      _config.genreUri(id, languages),
      timeout: _genreTimeout,
      parse: GenreAnswer.parse,
    );
  }

  /// Songs for her own [text], like "slow dance for a rainy night".
  Future<ServerResult<GenreAnswer>> genreSearch(
    String text,
    List<String> languages,
  ) {
    return _requestJson<GenreAnswer>(
      _config.genreSearchUri(text, languages),
      timeout: _genreTimeout,
      parse: GenreAnswer.parse,
    );
  }

  /// Asks the server to read the public Spotify playlist at [link]. Nothing
  /// is changed on Spotify. A link that can't be imported comes back as a
  /// [ServerOk] holding the reason.
  Future<ServerResult<SpotifyPlaylistAnswer>> readSpotifyPlaylist(
    String link,
  ) {
    return _requestJson<SpotifyPlaylistAnswer>(
      _config.spotifyPlaylistUri(link),
      timeout: _importTimeout,
      parse: SpotifyPlaylistAnswer.parse,
    );
  }

  /// Asks the server to find each of [songs] on YouTube Music. The answer has
  /// one entry per song, in the same order. Send a few at a time.
  Future<ServerResult<List<SpotifyMatch>>> matchSpotifySongs(
    List<SpotifySong> songs,
  ) {
    return _requestJson<List<SpotifyMatch>>(
      _config.spotifyMatchUri(),
      method: 'POST',
      body: jsonEncode({
        'songs': [for (final song in songs) song.toJson()],
      }),
      timeout: _matchTimeout,
      parse: (body) =>
          SpotifyMatch.parseList(body, expected: songs.length),
    );
  }

  /// Asks the server to get songs ready before they are played. Returns the
  /// ids the server actually queued: songs it already has, or is already
  /// working on, are left out.
  ///
  /// Repeated ids are sent once, and only the first [maxPrefetchIds] are
  /// sent. With nothing to ask for, no request is made.
  Future<ServerResult<List<String>>> prefetch(
    List<String> videoIds, {
    required PrefetchMode mode,
  }) {
    final ids = videoIds.toSet().take(maxPrefetchIds).toList();
    if (ids.isEmpty) {
      return Future.value(const ServerOk<List<String>>([]));
    }

    return _requestJson<List<String>>(
      _config.prefetchUri(ids, mode),
      method: 'POST',
      timeout: _prefetchTimeout,
      parse: (body) {
        if (body is! Map<String, dynamic> || body['queued'] is! List) {
          throw const FormatException('unexpected prefetch response');
        }
        return [
          for (final id in body['queued'] as List)
            if (id is String) id,
        ];
      },
    );
  }

  /// One authenticated request that answers with JSON. Every failure becomes
  /// a [ServerResult], so callers never have to catch anything.
  ///
  /// [parse] turns the decoded body into the value. It throws a
  /// [FormatException] when the body is not what the server promised.
  Future<ServerResult<T>> _requestJson<T>(
    Uri uri, {
    String method = 'GET',
    String? body,
    required Duration timeout,
    required T Function(Object? body) parse,
    Future<void>? abortTrigger,
  }) async {
    String? token;

    try {
      token = await _tokenStore.readToken();
    } catch (_) {
      return ServerUnexpected<T>();
    }

    if (token == null || token.trim().isEmpty) {
      return ServerUnauthorized<T>();
    }

    try {
      final request = http.AbortableRequest(
        method,
        uri,
        abortTrigger: abortTrigger,
      )..headers['X-Token'] = token;
      if (body != null) {
        request.headers['Content-Type'] = 'application/json; charset=utf-8';
        request.body = body;
      }

      final response = await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(timeout);

      if (response.statusCode == 401 || response.statusCode == 403) {
        return ServerUnauthorized<T>();
      }
      if (response.statusCode >= 500) {
        return ServerUnavailable<T>();
      }
      if (response.statusCode != 200) {
        return ServerUnexpected<T>();
      }

      return ServerOk<T>(parse(jsonDecode(response.body)));
    } on TimeoutException {
      return ServerUnavailable<T>();
    } on SocketException {
      return ServerUnavailable<T>();
    } on http.ClientException {
      return ServerUnavailable<T>();
    } on FormatException {
      return ServerUnexpected<T>();
    }
  }

  void close() => _client.close();
}
