import 'youtube_result.dart';

/// Why a genre or a search of her own words gave nothing to show.
enum GenreProblem {
  /// The server no longer has a genre with that id.
  unknownGenre,

  /// The words can't be searched (too short or too long).
  badQuery,
}

/// The songs of one genre, or of her own words.
class GenreSongs {
  const GenreSongs({required this.title, required this.songs});

  /// The genre's name, or the words she searched.
  final String title;
  final List<YoutubeResult> songs;
}

/// What the server answers for a genre or for her own words: songs, or the
/// reason there are none.
class GenreAnswer {
  const GenreAnswer.found(GenreSongs this.found) : problem = null;
  const GenreAnswer.refused(GenreProblem this.problem) : found = null;

  final GenreSongs? found;
  final GenreProblem? problem;

  /// Throws a FormatException when the answer is not shaped as expected.
  static GenreAnswer parse(Object? body) {
    if (body is! Map<String, dynamic>) {
      throw const FormatException('genre answer is not an object');
    }
    if (body['ok'] == false) {
      return GenreAnswer.refused(switch (body['reason']) {
        'unknown_genre' => GenreProblem.unknownGenre,
        'bad_query' => GenreProblem.badQuery,
        _ => throw const FormatException('unknown reason'),
      });
    }
    if (body['ok'] != true) {
      throw const FormatException('genre answer has no ok');
    }

    final songs = YoutubeResult.parseList(body);
    final genre = body['genre'];
    final query = body['query'];
    final name = genre is Map && genre['name'] is String
        ? genre['name'] as String
        : query is String
            ? query
            : '';
    return GenreAnswer.found(GenreSongs(title: name.trim(), songs: songs));
  }
}
