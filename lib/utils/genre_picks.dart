import 'dart:math';

import '../models/genre.dart';

/// How many genres Home offers at a time.
const int discoverGenreCount = 8;

// Up to this many of the cards are genres of one language each; the rest are
// genres of any language, so the row has a mix.
const int _languageCards = 5;

/// Turns a name into plain lower-case words, so "My  R&B!" and "my r b" match.
String _plain(String text) {
  final words = RegExp(r'[a-z0-9]+').allMatches(text.toLowerCase());
  return ' ${words.map((m) => m.group(0)).join(' ')} ';
}

/// The genres worth offering: those in the languages she chose (or in any
/// language), leaving out the ones she already has a playlist for, like a
/// "Hindi Sufi" playlist for the genre Hindi Sufi. A playlist covers a genre
/// when its name holds the genre's name as whole words.
List<Genre> eligibleGenres(
  List<Genre> catalog, {
  required Iterable<String> languages,
  required Iterable<String> playlistNames,
}) {
  final chosen = languages.toSet();
  final names = [for (final name in playlistNames) _plain(name)];
  return [
    for (final genre in catalog)
      if ((genre.isAnyLanguage || chosen.contains(genre.language)) &&
          !names.any((name) => name.contains(_plain(genre.name))))
        genre,
  ];
}

/// [count] of the [eligible] genres, at random: mostly genres of her
/// languages, no language over-represented, and some of any language. Fewer
/// when there aren't enough. [random] is for tests.
List<Genre> pickGenres(
  List<Genre> eligible, {
  int count = discoverGenreCount,
  Random? random,
}) {
  final rng = random ?? Random();
  final specific = [
    for (final genre in eligible)
      if (!genre.isAnyLanguage) genre,
  ]..shuffle(rng);
  final generic = [
    for (final genre in eligible)
      if (genre.isAnyLanguage) genre,
  ]..shuffle(rng);

  final languages = {for (final genre in specific) genre.language};
  final cap = languages.isEmpty
      ? 1
      : max(2, (_languageCards / languages.length).ceil());

  final picked = <Genre>[];
  final perLanguage = <String, int>{};
  for (final genre in specific) {
    if (picked.length >= min(_languageCards, count)) break;
    if ((perLanguage[genre.language] ?? 0) >= cap) continue;
    perLanguage[genre.language] = (perLanguage[genre.language] ?? 0) + 1;
    picked.add(genre);
  }
  for (final genre in generic) {
    if (picked.length >= count) break;
    picked.add(genre);
  }

  // Short of genres of one kind: fill up from what is left.
  if (picked.length < count) {
    final left = [
      for (final genre in [...specific, ...generic])
        if (!picked.contains(genre)) genre,
    ]..shuffle(rng);
    picked.addAll(left.take(count - picked.length));
  }
  return picked..shuffle(rng);
}

/// A colour for a genre's card, as a hue from 0 to 359: the same every time
/// for the same genre.
int genreHue(String id) {
  var hash = 0;
  for (final unit in id.codeUnits) {
    hash = (hash * 31 + unit) % 360;
  }
  return hash;
}
