/// One time she moved on from a song within seconds: pressing Next, choosing
/// another song or starting another playlist. Only the song and the moment
/// are kept. It feeds "less like this": a song she keeps skipping is left out
/// of her mixes and of autoplay.
class EarlySkip {
  const EarlySkip({required this.trackId, required this.at});

  /// [Track.id]: "yt:<videoId>" for a YouTube song.
  final String trackId;
  final DateTime at;

  Map<String, Object?> toJson() => {
        'id': trackId,
        'at': at.toUtc().toIso8601String(),
      };

  /// Null when the entry can't be understood, so one bad entry never spoils
  /// the rest.
  static EarlySkip? tryParse(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final at = json['at'];
    if (id is! String || id.isEmpty || at is! String) return null;
    final time = DateTime.tryParse(at);
    if (time == null) return null;
    return EarlySkip(trackId: id, at: time);
  }
}
