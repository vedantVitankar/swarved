import 'track.dart';

/// A song she asked never to be picked for her ("Don't play this"). The
/// title and artist are kept so the list can be shown and undone later,
/// even when the song is nowhere else in the app.
class BlockedSong {
  const BlockedSong({
    required this.id,
    required this.title,
    required this.artist,
    required this.at,
  });

  factory BlockedSong.of(Track track, DateTime at) => BlockedSong(
        id: track.id,
        title: track.title,
        artist: track.artist,
        at: at,
      );

  /// [Track.id]: "yt:<videoId>".
  final String id;
  final String title;
  final String artist;
  final DateTime at;

  Map<String, Object?> toJson() => {
        'id': id,
        'title': title,
        'artist': artist,
        'at': at.toUtc().toIso8601String(),
      };

  /// Null when the entry can't be understood, so one bad entry never spoils
  /// the rest.
  static BlockedSong? tryParse(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final at = json['at'];
    if (id is! String || id.isEmpty || at is! String) return null;
    final time = DateTime.tryParse(at);
    if (time == null) return null;
    final title = json['title'];
    final artist = json['artist'];
    return BlockedSong(
      id: id,
      title: title is String ? title : '',
      artist: artist is String ? artist : '',
      at: time,
    );
  }
}
