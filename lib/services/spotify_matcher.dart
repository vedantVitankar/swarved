import '../models/spotify_import.dart';
import 'server_api.dart';

/// How many songs go to the server at a time. It searches them side by side,
/// so a bigger group is quicker, but a failure costs more to repeat.
const int spotifyMatchBatch = 8;

/// How a run of matching ended.
sealed class SpotifyMatchOutcome {
  const SpotifyMatchOutcome();
}

/// Every song was asked about: [matches] has one answer per song, in order.
final class SpotifyMatched extends SpotifyMatchOutcome {
  const SpotifyMatched(this.matches);
  final List<SpotifyMatch> matches;
}

/// She cancelled, or the screen closed.
final class SpotifyMatchCancelled extends SpotifyMatchOutcome {
  const SpotifyMatchCancelled();
}

/// The server did not accept the app, could not be reached, or answered
/// something unexpected. [reason] is the result that stopped the run.
final class SpotifyMatchStopped extends SpotifyMatchOutcome {
  const SpotifyMatchStopped(this.reason);
  final ServerResult<List<SpotifyMatch>> reason;
}

/// Finds the YouTube Music song for each of [songs], a batch at a time.
///
/// [ask] sends one batch to the server. A batch that fails to get through is
/// tried once more. [onProgress] hears how many songs have been answered.
/// [isCancelled] is looked at before every batch, so a cancel takes effect
/// within one batch.
Future<SpotifyMatchOutcome> matchSpotifySongs(
  List<SpotifySong> songs, {
  required Future<ServerResult<List<SpotifyMatch>>> Function(
    List<SpotifySong> batch,
  ) ask,
  required void Function(int answered) onProgress,
  required bool Function() isCancelled,
}) async {
  final matches = <SpotifyMatch>[];

  for (var start = 0; start < songs.length; start += spotifyMatchBatch) {
    if (isCancelled()) return const SpotifyMatchCancelled();

    final end = start + spotifyMatchBatch < songs.length
        ? start + spotifyMatchBatch
        : songs.length;
    final batch = songs.sublist(start, end);

    var result = await ask(batch);
    // One more try for a hiccup. A wrong key won't get better.
    if (result is! ServerOk && result is! ServerUnauthorized) {
      if (isCancelled()) return const SpotifyMatchCancelled();
      result = await ask(batch);
    }
    if (isCancelled()) return const SpotifyMatchCancelled();

    switch (result) {
      case ServerOk(:final value):
        matches.addAll(value);
        onProgress(matches.length);
      case _:
        return SpotifyMatchStopped(result);
    }
  }

  return SpotifyMatched(matches);
}
