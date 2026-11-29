import '../models/track.dart';
import 'server_api.dart';

/// How starting a radio from one song went.
enum RadioStart {
  /// The radio is playing.
  started,

  /// The server answered, but had no songs to add.
  noneFound,

  /// The server could not be asked, or this song can't start a radio.
  couldNotAsk,
}

/// Asks the server for songs like some she knows, from YouTube Music's radio.
/// Only song ids are sent.
class RadioService {
  RadioService({required ServerApi api}) : _api = api;

  final ServerApi _api;

  /// Songs like [seeds], best first. Null when the server could not be asked
  /// or there is nothing to ask about (local songs can't seed a radio), so a
  /// failure is not mistaken for "no similar songs".
  Future<List<Track>?> similarTo(List<Track> seeds, {int limit = 40}) async {
    final ids = <String>[
      for (final seed in seeds)
        if (!seed.isLocal && (seed.videoId ?? '').isNotEmpty) seed.videoId!,
    ];
    if (ids.isEmpty) return null;

    final result = await _api.radio(ids, limit: limit);
    return switch (result) {
      ServerOk(:final value) => [for (final song in value) song.toTrack()],
      _ => null,
    };
  }
}
