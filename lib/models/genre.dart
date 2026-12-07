/// One genre or mood from the server's catalogue: "Hindi Sufi", "Lofi",
/// "Rainy Day".
class Genre {
  const Genre({
    required this.id,
    required this.name,
    required this.language,
    required this.isMood,
  });

  /// What the server knows it by, like "hindi-sufi".
  final String id;
  final String name;

  /// A language code like "hi", or "any" for a genre that exists in every
  /// language (Lofi, Jazz, Rainy Day).
  final String language;

  /// A mood (Chill, Rainy Day) rather than a style of music.
  final bool isMood;

  bool get isAnyLanguage => language == anyLanguage;

  static const String anyLanguage = 'any';

  /// Null when the entry can't be used, so one bad entry never spoils the
  /// rest.
  static Genre? tryParse(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final name = json['name'];
    final language = json['language'];
    if (id is! String || id.isEmpty) return null;
    if (name is! String || name.trim().isEmpty) return null;
    if (language is! String || language.isEmpty) return null;
    return Genre(
      id: id,
      name: name.trim(),
      language: language,
      isMood: json['kind'] == 'mood',
    );
  }
}

/// The server's list of genres, as the app gets it.
class GenreCatalog {
  const GenreCatalog(this.genres);

  final List<Genre> genres;

  /// Throws a FormatException when the answer is not shaped as expected.
  static GenreCatalog parse(Object? body) {
    if (body is! Map<String, dynamic>) {
      throw const FormatException('genres answer is not an object');
    }
    final raw = body['genres'];
    if (raw is! List) {
      throw const FormatException('genres answer has no list');
    }
    final seen = <String>{};
    return GenreCatalog([
      for (final item in raw)
        if (Genre.tryParse(item) case final genre? when seen.add(genre.id))
          genre,
    ]);
  }
}
