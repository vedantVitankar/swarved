import 'youtube_result.dart';

/// Why a Spotify playlist could not be imported.
enum SpotifyImportProblem {
  /// The text is not a link to a Spotify playlist.
  badLink,

  /// A spotify.link short link, which hides which playlist it is.
  shortLink,

  /// Private, deleted, empty or not there.
  unavailable,
}

/// One song as Spotify lists it. It is looked up on YouTube Music by title,
/// artists and length.
class SpotifySong {
  const SpotifySong({
    required this.title,
    required this.artist,
    this.durationSeconds = 0,
  });

  final String title;

  /// All the artists in one text, like "Max Winfield, Jessica Hammond".
  final String artist;

  /// 0 when Spotify gave no length.
  final int durationSeconds;

  Map<String, Object?> toJson() => {
        'title': title,
        'artist': artist,
        'durationSeconds': durationSeconds,
      };

  /// Null when the entry has no title, so one bad entry can't spoil the rest.
  static SpotifySong? tryParse(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final title = json['title'];
    if (title is! String || title.trim().isEmpty) return null;
    final artist = json['artist'];
    final seconds = json['durationSeconds'];
    return SpotifySong(
      title: title.trim(),
      artist: artist is String ? artist.trim() : '',
      durationSeconds: seconds is num && seconds > 0 ? seconds.round() : 0,
    );
  }
}

/// A Spotify playlist as the server read it.
class SpotifyPlaylist {
  const SpotifyPlaylist({
    required this.title,
    required this.songs,
    this.skipped = 0,
    this.truncated = false,
  });

  /// Empty when the playlist has no name.
  final String title;
  final List<SpotifySong> songs;

  /// Local files and podcasts, which were left out.
  final int skipped;

  /// Spotify shows at most 100 songs of a playlist, so there may be more.
  final bool truncated;
}

/// What the server answers to "read this Spotify playlist": the playlist, or
/// the reason it can't be imported.
class SpotifyPlaylistAnswer {
  const SpotifyPlaylistAnswer.found(SpotifyPlaylist this.playlist)
      : problem = null;
  const SpotifyPlaylistAnswer.refused(SpotifyImportProblem this.problem)
      : playlist = null;

  final SpotifyPlaylist? playlist;
  final SpotifyImportProblem? problem;

  /// Throws a FormatException when the answer is not shaped as expected.
  static SpotifyPlaylistAnswer parse(Object? body) {
    if (body is! Map<String, dynamic>) {
      throw const FormatException('playlist answer is not an object');
    }

    if (body['ok'] == false) {
      return SpotifyPlaylistAnswer.refused(switch (body['reason']) {
        'bad_link' => SpotifyImportProblem.badLink,
        'short_link' => SpotifyImportProblem.shortLink,
        'unavailable' => SpotifyImportProblem.unavailable,
        _ => throw const FormatException('unknown reason'),
      });
    }
    if (body['ok'] != true) {
      throw const FormatException('playlist answer has no ok');
    }

    final raw = body['songs'];
    if (raw is! List) {
      throw const FormatException('playlist answer has no songs list');
    }
    final songs = [
      for (final item in raw)
        if (SpotifySong.tryParse(item) case final song?) song,
    ];
    if (songs.isEmpty) {
      return const SpotifyPlaylistAnswer.refused(
        SpotifyImportProblem.unavailable,
      );
    }

    final title = body['title'];
    final skipped = body['skipped'];
    return SpotifyPlaylistAnswer.found(
      SpotifyPlaylist(
        title: title is String ? title.trim() : '',
        songs: songs,
        skipped: skipped is int && skipped > 0 ? skipped : 0,
        truncated: body['truncated'] == true,
      ),
    );
  }
}

/// The server's answer for one Spotify song: the YouTube Music song it found,
/// or nothing. A song with nothing found is never guessed.
class SpotifyMatch {
  const SpotifyMatch.found(YoutubeResult this.song) : failed = false;
  const SpotifyMatch.notFound({this.failed = false}) : song = null;

  final YoutubeResult? song;

  /// The search itself failed, as opposed to finding nothing.
  final bool failed;

  bool get found => song != null;

  /// Reads {"results": [...]}, one answer per song asked, in order. Throws a
  /// FormatException when the shape or the number of answers is wrong.
  static List<SpotifyMatch> parseList(Object? body, {required int expected}) {
    if (body is! Map<String, dynamic>) {
      throw const FormatException('match answer is not an object');
    }
    final raw = body['results'];
    if (raw is! List || raw.length != expected) {
      throw const FormatException('match answer has the wrong results');
    }
    return [
      for (final item in raw)
        if (item is! Map<String, dynamic>)
          throw const FormatException('match result is not an object')
        else if (YoutubeResult.tryParse(item) case final song?
            when item['found'] == true)
          SpotifyMatch.found(song)
        else
          SpotifyMatch.notFound(failed: item['failed'] == true),
    ];
  }
}
