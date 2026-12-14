import 'song_match.dart';

/// The artists credited on a song, one by one. YouTube Music gives them as
/// one text, like "Max Winfield, Jessica Hammond", "Simi & Sidhu" or
/// "A feat. B", so a song counts for every artist on it. The names keep
/// their spelling; compare them with [artistKey].
List<String> creditedArtists(String artist) {
  final seen = <String>{};
  final names = <String>[];
  for (final part in artist.split(_credit)) {
    final name = part.trim();
    if (name.isEmpty) continue;
    if (seen.add(artistKey(name))) names.add(name);
  }
  return names;
}

/// The artist named first: the main one, as far as YouTube Music says.
String primaryArtist(String artist) {
  final names = creditedArtists(artist);
  return names.isEmpty ? artist.trim() : names.first;
}

/// What two spellings of one artist share: letters and digits, lower case.
String artistKey(String name) => normalizeForMatch(name);

// A comma, semicolon, ampersand or slash, a "feat." or "featuring", or an
// " x " between two names. Not "and" or "with": they sit inside real names.
final RegExp _credit = RegExp(
  r'\s*(?:[,;&/]|\bfeat\.?(?=\s)|\bft\.?(?=\s)|\bfeaturing\b|\s[x×]\s)\s*',
  caseSensitive: false,
);
