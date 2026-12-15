import 'search_history_entry.dart';
import 'track.dart';

/// One mix on Home: its name, who is in it, and its songs.
class DailyMix {
  const DailyMix({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.tracks,
  });

  /// "pl-<playlist id>", "mix1" to "mix4", "discover", "on-repeat",
  /// "throwback" or "time-<part of the day>".
  final String id;
  final String title;
  final String subtitle;
  final List<Track> tracks;
}

/// How the mixes are made: 1 was from her artists, 2 from her playlists, 3
/// adds On repeat, Throwback and the mix for her usual hour. Mixes saved in
/// an older way are made again when Home next asks.
const int currentMixStyle = 3;

/// The mixes made on one day, as they are kept on the device so they open
/// at once and stay the same until tomorrow.
class StoredMixes {
  const StoredMixes({
    required this.day,
    required this.mixes,
    this.style = currentMixStyle,
  });

  /// "2026-12-01".
  final String day;
  final List<DailyMix> mixes;

  /// See [currentMixStyle].
  final int style;

  Map<String, Object?> toJson() => {
        'version': 1,
        'style': style,
        'day': day,
        'mixes': [
          for (final mix in mixes)
            {
              'id': mix.id,
              'title': mix.title,
              'subtitle': mix.subtitle,
              // The songs are YouTube songs, kept the way Recent searches
              // keeps them.
              'tracks': [
                for (final track in mix.tracks)
                  if (SearchHistoryEntry.fromTrack(track) case final e?)
                    e.toJson(),
              ],
            },
        ],
      };

  /// Null when the saved text can't be understood, so a damaged file just
  /// means the mixes are made again.
  static StoredMixes? tryParse(Object? json) {
    if (json is! Map) return null;
    final day = json['day'];
    final raw = json['mixes'];
    if (day is! String || raw is! List) return null;

    final mixes = <DailyMix>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final id = item['id'];
      final title = item['title'];
      final songs = item['tracks'];
      if (id is! String || title is! String || songs is! List) continue;
      final tracks = <Track>[
        for (final song in songs)
          if (SearchHistoryEntry.tryParse(song)?.toTrack(const [])
              case final track?)
            track,
      ];
      if (tracks.isEmpty) continue;
      final subtitle = item['subtitle'];
      mixes.add(DailyMix(
        id: id,
        title: title,
        subtitle: subtitle is String ? subtitle : '',
        tracks: tracks,
      ));
    }
    final style = json['style'];
    return StoredMixes(
      day: day,
      mixes: mixes,
      style: style is int ? style : 1,
    );
  }
}
