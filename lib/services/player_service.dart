import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../content/words.dart';
import '../models/play_source.dart';
import '../models/playback_problem.dart';
import '../models/saved_queue.dart';
import '../models/track.dart';
import '../utils/autoplay.dart';
import '../utils/played_point.dart';
import '../utils/stall_detector.dart';
import '../utils/track_key.dart';
import '../utils/queue_order.dart';
import '../utils/queue_sync.dart';
import '../utils/skip_count.dart';
import '../utils/volume_level.dart';
import 'autoplay_service.dart';
import 'blocked_songs_service.dart';
import 'clip_engine.dart';
import 'stats_service.dart';
import 'queue_prefetcher.dart';
import 'radio_service.dart';
import 'skip_log_service.dart';
import 'stream_endpoint.dart';
import 'voice_service.dart';

/// just_audio_background (and the MediaItem tag it requires) only works
/// on Android, iOS, and macOS — audio_service doesn't support Windows or
/// Linux. This must match the same check in main.dart.
bool get _supportsBackgroundPlayback =>
    Platform.isAndroid || Platform.isIOS || Platform.isMacOS;

const _kVolumeKey = 'player_volume_v1';

/// How "Add to queue" went.
enum QueueAdd {
  /// The song plays after the one playing (after songs she added before).
  added,

  /// Nothing was queued, so the song simply started.
  playing,

  /// It could not be added (one of his letter recordings).
  notAdded,
}

/// A manual skip/switch only counts toward listening stats once the user
/// has actually heard at least this much of the track. A natural full
/// completion always counts in full, regardless of this threshold (see
/// _logCurrentListen below) — a 10-second jingle that plays to the end
/// should still count, even though it's under 30 seconds.
const _kMinPartialListenThreshold = Duration(seconds: 30);

/// Moving on from a song sooner than this is too quick to say anything (a
/// misclick, or a song that never started). From here up to the threshold
/// above, it is an early skip.
const _kMinSkipHeard = Duration(seconds: 2);

/// How long the player gets to open a stream the server has already vouched
/// for, before the song is given up on.
const _kLoadTimeout = Duration(seconds: 20);

/// How many times a YouTube song whose stream drops part-way is quietly
/// asked for again, from where it stopped, before the listener is told.
const _kMaxAutoRetries = 3;

/// A stream that ends this much before the song's length has been cut short,
/// not finished.
const _kEarlyEndMargin = Duration(seconds: 8);

/// Once a retried song has played this much further, the next drop gets a
/// fresh set of retries.
const _kRetryRecovered = Duration(seconds: 20);

/// How often the player is checked for a song that has stood still.
const _kWatchdogEvery = Duration(seconds: 2);

/// A song this close to its end is allowed to stand still: it is finishing.
const _kNearTheEnd = Duration(seconds: 3);

/// Pressing "previous" restarts the current song if more than this much of
/// it has played, and only goes back a song when you're near its start.
const _kRestartThreshold = Duration(seconds: 3);

/// How one attempt to load a song went.
class _LoadResult {
  const _LoadResult.ok()
      : ok = true,
        problem = null;

  /// Not loaded, but nothing to tell the listener: a newer song took over.
  const _LoadResult.skipped()
      : ok = false,
        problem = null;

  const _LoadResult.failed(PlaybackProblem this.problem) : ok = false;

  final bool ok;
  final PlaybackProblem? problem;
}

class PlayerService extends ChangeNotifier implements ClipEngine {
  /// Request headers go straight to the platform's own player instead of
  /// through just_audio's local cleartext proxy. YouTube songs need the
  /// X-Token header, and the app only ever talks HTTPS.
  final AudioPlayer _player = AudioPlayer(useProxyForRequestHeaders: false);
  final StatsService statsService;
  final StreamEndpoint _streams;

  /// Asks the server to download the next song while this one plays.
  /// Optional, so nothing else about the player depends on it.
  final QueuePrefetcher? _prefetcher;

  /// Says whether one of his recordings plays between two songs. Optional.
  final VoiceInterludeService? _voices;

  /// Keeps the music going with songs like hers when the queue ends, and
  /// starts a radio from one song. Both optional: without them the queue
  /// simply ends, as it always did.
  final AutoplayService? _autoplay;
  final RadioService? _radio;
  bool _radioBusy = false;

  /// Remembers the songs she moves on from within seconds, so a song she
  /// keeps skipping is left out of autoplay and her mixes. Optional.
  final SkipLogService? _skips;

  /// The songs she said "Don't play this" to: autoplay and radio leave them
  /// out. Optional.
  final BlockedSongsService? _blocked;

  /// Autoplay starting or failing, for a pop-up. The player has no screen of
  /// its own, so whoever shows it listens here.
  final _autoplayNotices = StreamController<AutoplayNotice>.broadcast();
  Stream<AutoplayNotice> get autoplayNotices => _autoplayNotices.stream;

  /// True while a recording of his plays between two songs. [current] is
  /// already the song that follows it.
  bool _interlude = false;

  /// Which song follows which. Shuffle and repeat rules live here, so this
  /// service only has to ask "what's next?".
  final QueueOrder _order = QueueOrder();

  List<Track> _queue = [];

  /// The keys of songs she put in this queue with "Add to queue". A playlist
  /// change followed by [syncQueue] keeps them, and new ones she adds go
  /// after them. Emptied whenever another queue starts.
  final Set<String> _addedByHer = {};

  /// Changes each time a different queue is started, so "is this still the
  /// same queue" is one comparison rather than a walk through every song.
  int _queueVersion = 0;

  /// Counts the times the queue was changed in place (see [syncQueue]), so a
  /// wait that began before a change can tell that its answer is out of date.
  int _queueEdits = 0;

  /// While a queue put back from the last session waits for her to press
  /// play: the second to start from. Nothing is loaded in the audio player
  /// until then, so this is also what the position shows.
  Duration? _restoredAt;
  int _currentIndex = -1;

  /// Where the queue came from (a playlist), for "Playing from ...". Null
  /// for a folder or a search, which Now Playing words from the song itself.
  PlaySource? _source;

  final math.Random _random = math.Random();

  /// The id of the song the player actually holds. Null while a song is
  /// still loading or failed to load, so listening time is never credited to
  /// a song the player isn't playing.
  String? _loadedId;

  /// True from tapping a YouTube song until it is loaded. Local songs load
  /// too fast to be worth showing, so they never set it.
  bool _loading = false;

  /// Bumped by every load. A load that finishes under an older number was
  /// replaced by a newer song, and must not touch the state.
  int _loadSerial = 0;

  PlaybackProblem? _problem;

  /// Where a song was when its connection dropped, so retry can resume there.
  Duration? _resumeAt;

  /// Quiet retries used on the current song, the pause before the next one,
  /// and where the song was when the last one was scheduled.
  int _autoRetries = 0;
  Timer? _retryTimer;
  Duration _retryPoint = Duration.zero;

  /// How far into the song the listener got. The player itself reads zero
  /// once a song has ended, so this is what says whether it really ended.
  final PlayedPoint _played = PlayedPoint();

  /// Notices a stream that was cut without the player saying so.
  final StallDetector _stalls = StallDetector();
  Timer? _watchdog;
  String _lastStateNote = '';

  double _volume = VolumeLevel.defaultLevel;

  /// The level before mute, so unmuting goes back where the listener was.
  double _premuteVolume = VolumeLevel.defaultLevel;

  PlayerService(
    this.statsService,
    this._streams, {
    QueuePrefetcher? prefetcher,
    VoiceInterludeService? voices,
    AutoplayService? autoplay,
    RadioService? radio,
    SkipLogService? skips,
    BlockedSongsService? blocked,
  })  : _prefetcher = prefetcher,
        _voices = voices,
        _autoplay = autoplay,
        _radio = radio,
        _skips = skips,
        _blocked = blocked {
    _player.playerStateStream.listen((_) {
      notifyListeners();
      if (_clipOpen) _emitClip();
    }, onError: _onPlaybackError);
    _player.playbackEventStream.listen((_) {}, onError: _onPlaybackError);
    _player.positionStream.listen((position) {
      // A letter's recording is on the player: its position is not the
      // song's, so it must not be counted as how far the song got.
      if (_clipOpen) {
        _emitClip();
        return;
      }
      _played.see(position);
      if (_autoRetries > 0 && position - _retryPoint > _kRetryRecovered) {
        _autoRetries = 0; // it has been playing fine again
      }
      notifyListeners();
    });

    // Leave a trail in the log of what the player reports, so a song that
    // stops for no visible reason can be explained afterwards.
    _player.playerStateStream.listen((state) {
      final note = 'playing=${state.playing}, ${state.processingState.name}';
      if (note == _lastStateNote) return;
      _lastStateNote = note;
      debugPrint('Player: $note at ${_player.position.inSeconds}s '
          '(${current?.id ?? 'nothing'})');
    });
    _watchdog = Timer.periodic(_kWatchdogEvery, (_) => _checkForStall());

    _player.processingStateStream.listen((state) {
      if (state == ProcessingState.completed) {
        // A letter's recording ended. Nothing follows it: the music stays
        // paused until she presses play.
        if (_clipOpen) {
          _emitClip(ClipEnd.finished);
          return;
        }
        // His recording ended: on to the song that was waiting for it.
        if (_interlude) {
          unawaited(_loadAndPlay());
          return;
        }
        // A stream the server cut short also "completes". That is a drop,
        // not the end of the song: ask again from the same place.
        final track = current;
        final reached = _played.at;
        if (track != null &&
            _endedEarly(track, reached) &&
            _tryAgainQuietly(track, reached)) {
          return;
        }
        // Log the just-finished track as a full, natural completion —
        // then advance WITHOUT letting next() log it a second time.
        _logCurrentListen(completedNaturally: true);
        _advanceAfterCompletion();
      }
    });

    _loadVolume();
  }

  Track? get current => _currentIndex >= 0 && _currentIndex < _queue.length
      ? _queue[_currentIndex]
      : null;

  bool get isPlaying => !_clipOpen && _player.playing;

  /// One of his recordings is playing between two songs. [current] is
  /// already the song that follows it, so screens show his words instead of
  /// that song while this is true.
  bool get isInterlude => _interlude;

  /// Why the current song isn't playing, or null when nothing is wrong.
  PlaybackProblem? get problem => _problem;

  /// True while a YouTube song is being fetched, asked for again after a
  /// dropped connection, or the player is waiting for more of it to arrive.
  /// Never true for local songs.
  bool get isLoading {
    if (_clipOpen) return false; // a letter's recording has the player
    if (_problem != null) return false; // the message takes over
    if (_loading || _waitingToRetry) return true;
    final track = current;
    if (track == null || track.isLocal) return false;
    return switch (_player.processingState) {
      ProcessingState.loading || ProcessingState.buffering => true,
      _ => false,
    };
  }

  /// A dropped song is being asked for again in a moment (see
  /// [_tryAgainQuietly]). The play button shows it as loading.
  bool get _waitingToRetry => _retryTimer?.isActive ?? false;

  Duration get position => _restoredAt ?? _player.position;
  Duration get bufferedPosition => _player.bufferedPosition;
  Duration get duration => _restoredAt != null
      ? (current?.duration ?? Duration.zero)
      : (_player.duration ?? Duration.zero);

  /// Current volume in [0.0, 1.0]. Zero means muted via the toggle.
  double get volume => _volume;

  bool get shuffle => _order.shuffle;
  QueueRepeat get repeat => _order.repeat;

  /// Whether a next / previous song exists right now (it depends on
  /// shuffle and repeat), for the swipe and the skip buttons.
  bool get canGoNext => _interlude || _order.hasNext || _canAutoplay;

  /// At the end of the queue, Next can still start songs like hers.
  bool get _canAutoplay =>
      (_autoplay?.enabled ?? false) &&
      _radio != null &&
      _order.repeat == QueueRepeat.off &&
      _isListening &&
      _queue.any((track) => !track.isLocal);

  bool get canGoPrevious => _order.hasPrevious;

  /// Where the queue now playing came from, or null when it has no name.
  PlaySource? get source => _source;

  Future<void> playQueue(
    List<Track> tracks, {
    int startIndex = 0,
    PlaySource? source,
  }) async {
    if (tracks.isEmpty) return;
    // Worked out before the queue is replaced: was she listening to a song?
    final listening = _isListening;
    final leaving = current?.id;
    final leavingTrack = current;
    final heard = _player.position;
    _logCurrentListen(completedNaturally: false);
    _queue = tracks;
    _addedByHer.clear();
    _queueVersion++;
    _restoredAt = null;
    _source = source;
    _order.start(length: tracks.length, startIndex: startIndex);
    _currentIndex = _order.currentIndex ?? 0;
    // Choosing another song or playlist counts as a song heard, so a voice
    // may come first, like an ad before what she picked.
    final counts = skipCounts(
      listening: listening,
      playingId: leaving,
      chosenId: current?.id,
    );
    if (counts) _noteEarlySkip(leavingTrack, heard);
    if (counts) {
      await _continueTo(_currentIndex, ++_loadSerial, voiceAllowed: true);
    } else {
      await _loadAndPlay();
    }
  }

  /// She moved on from [track] after [heard]. Within seconds of starting it
  /// counts as an early skip ("less like this"), for YouTube songs.
  void _noteEarlySkip(Track? track, Duration heard) {
    final skips = _skips;
    if (skips == null || track == null) return;
    if (track.isLocal || track.isLetterRecording) return;
    if (heard < _kMinSkipHeard || heard >= _kMinPartialListenThreshold) return;
    skips.record(track.id);
  }

  /// A song of hers is loaded and playing or paused, not a recording, not a
  /// queue waiting to be started, not a song that failed.
  bool get _isListening =>
      current != null &&
      !_interlude &&
      !_clipOpen &&
      _restoredAt == null &&
      _problem == null;

  /// Brings the queue now playing in line with the playlist it came from,
  /// without stopping or reloading the song. [wanted] is what the playlist can
  /// play now, in its order; [inPlaylist] is the key of every line it has (a
  /// local song that is in the playlist but not on this device stays in the
  /// queue); [sourceName] is the playlist's name now.
  ///
  /// New songs are added (with shuffle on, among the songs still to come),
  /// songs taken out are dropped, and a reorder is followed. The song playing
  /// always finishes, even if it was just taken out. Does nothing when there
  /// is no queue.
  void syncQueue(
    List<Track> wanted, {
    required Set<String> inPlaylist,
    String? sourceName,
  }) {
    if (_queue.isEmpty || _currentIndex < 0 || _currentIndex >= _queue.length) {
      return;
    }

    var changed = false;
    final source = _source;
    if (source != null && sourceName != null && source.name != sourceName) {
      _source = PlaySource(sourceName, playlistId: source.playlistId);
      changed = true;
    }

    final sync = QueueSync.compute(
      oldQueue: _queue,
      playing: _currentIndex,
      wanted: wanted,
      // Songs she added with "Add to queue" stay, where they are.
      inPlaylist: {...inPlaylist, ..._addedByHer},
    );
    if (sync.changed) {
      _order.remap(
        oldToNew: sync.oldToNew,
        newLength: sync.queue.length,
        added: sync.added,
      );
      _currentIndex = sync.oldToNew[_currentIndex] ?? _currentIndex;
      _queue = sync.queue;
      _queueVersion++;
      _queueEdits++;
      changed = true;
    }
    if (!changed) return;

    notifyListeners();
    if (sync.changed) _schedulePrefetch(); // the song after this may differ
  }

  /// The song playing and the songs still to come in this loop, in the order
  /// they will play, for the Queue popup. Empty when nothing is queued.
  List<Track> get queueFromHere => [
        for (final position in _order.thisRound)
          if (position < _queue.length) _queue[position],
      ];

  /// Changes whenever [queueFromHere] does, so the popup only rebuilds for a
  /// real change and not for every tick of the position.
  int get queueFingerprint =>
      Object.hashAll([for (final track in queueFromHere) track.id]);

  /// [radio] without the songs of artists she said "Don't play this" to.
  List<Track> _withoutBlockedArtists(List<Track> radio) {
    final blocked = _blocked;
    if (blocked == null) return radio;
    return [
      for (final track in radio)
        if (!blocked.isArtistBlocked(track.artist)) track,
    ];
  }

  /// "Add to queue": [track] plays after the song playing, after any songs
  /// she added before it, so they play in the order she added them. The song
  /// playing carries on, and nothing is reshuffled. With nothing queued the
  /// song simply starts. His letter recordings can't be added.
  Future<QueueAdd> addToQueue(Track track) async {
    if (track.isLetterRecording) return QueueAdd.notAdded;
    if (current == null) {
      await playQueue([track]);
      return QueueAdd.playing;
    }
    var ahead = 0;
    for (final position in _order.thisRound.skip(1)) {
      if (position >= _queue.length) break;
      if (!_addedByHer.contains(_queue[position].playlistKey)) break;
      ahead++;
    }
    if (!_order.insertUpcoming(_queue.length, ahead: ahead)) {
      return QueueAdd.notAdded;
    }
    _queue = [..._queue, track];
    _addedByHer.add(track.playlistKey);
    _queueVersion++; // the saved queue keeps it
    _queueEdits++; // a wait that began before this is out of date
    notifyListeners();
    _schedulePrefetch(); // the song after this one may be this one now
    return QueueAdd.added;
  }

  /// Drags a song that is still to come to another place in this loop (see
  /// [QueueOrder.moveUpcoming] for what [from] and [to] count). The song
  /// playing is not touched. Answers whether anything changed.
  bool moveUpcoming(int from, int to) {
    if (!_order.moveUpcoming(from, to)) return false;
    _queueVersion++; // the saved queue keeps her order
    _queueEdits++; // a wait that began before this is out of date
    notifyListeners();
    _schedulePrefetch(); // the song after this one may be another now
    return true;
  }

  /// Turns shuffle on and starts [tracks] from a random song.
  Future<void> playShuffled(List<Track> tracks, {PlaySource? source}) async {
    if (tracks.isEmpty) return;
    _order.setShuffle(true);
    await playQueue(
      tracks,
      startIndex: _random.nextInt(tracks.length),
      source: source,
    );
  }

  /// Loads the current song and starts it, keeping [isLoading] and
  /// [problem] up to date on the way. [resumeAt] picks a song up where a
  /// dropped connection left it.
  Future<void> _loadAndPlay({Duration? resumeAt}) async {
    final serial = ++_loadSerial;
    _dropClip(); // a song takes the player back from a letter's recording
    _interlude = false;
    _restoredAt = null; // loading now: no longer waiting
    _stalls.reset();
    _retryTimer?.cancel();
    _played.moveTo(resumeAt ?? Duration.zero);
    if (resumeAt == null) _autoRetries = 0; // a new song, or a manual retry
    _prefetcher?.cancel(); // a new song: the old "next" no longer applies
    final track = current;
    _problem = null;
    _resumeAt = null;
    _loading = track != null && !track.isLocal;
    notifyListeners();

    var result = const _LoadResult.skipped();
    try {
      result = await _loadCurrent();
    } finally {
      if (serial == _loadSerial) {
        _loading = false;
        _problem = result.problem;
        notifyListeners();
      }
    }

    if (serial != _loadSerial) return; // a newer song took over

    if (!result.ok) {
      // The song that was playing before must not carry on under a message
      // saying this one can't play.
      if (result.problem != null) await _player.stop();
      return;
    }

    _schedulePrefetch();
    if (resumeAt != null) await _player.seek(resumeAt);
    await _player.play();
  }

  /// Loads the current song into the player.
  Future<_LoadResult> _loadCurrent() async {
    final track = current;
    if (track == null) return const _LoadResult.skipped();

    _loadedId = null;
    final result =
        track.isLocal ? await _loadLocal(track) : await _loadRemote(track);

    // Another song may have been chosen while this one was loading.
    if (!identical(track, current)) return const _LoadResult.skipped();

    if (result.ok) _loadedId = track.id;
    return result;
  }

  Future<_LoadResult> _loadLocal(Track track) async {
    if (_supportsBackgroundPlayback) {
      await _player.setAudioSource(
        AudioSource.uri(Uri.file(track.filePath), tag: _mediaItem(track)),
      );
    } else {
      await _player.setFilePath(track.filePath);
    }
    return const _LoadResult.ok();
  }

  /// Streams a YouTube song from the SwarVed server. The server is asked
  /// first, so a problem can be named. After that the player sends the token
  /// itself, so the audio never has to touch the app's own code.
  Future<_LoadResult> _loadRemote(Track track) async {
    final outcome = await _streams.prepare(track);
    final StreamRequest stream;
    switch (outcome) {
      case StreamBlocked(:final problem):
        return _LoadResult.failed(problem);
      case StreamReady(:final request):
        stream = request;
    }

    try {
      await _player
          .setAudioSource(
            AudioSource.uri(
              stream.uri,
              headers: stream.headers,
              tag: _supportsBackgroundPlayback ? _mediaItem(track) : null,
            ),
          )
          .timeout(_kLoadTimeout);
      return const _LoadResult.ok();
    } on PlayerInterruptedException {
      return const _LoadResult.skipped(); // a newer song replaced this one
    } on TimeoutException {
      return const _LoadResult.failed(PlaybackProblem.timeout);
    } catch (e) {
      debugPrint('Could not stream ${track.id}: $e');
      return const _LoadResult.failed(PlaybackProblem.unexpected);
    }
  }

  MediaItem _mediaItem(Track track) {
    final art = track.artworkUrl;
    return MediaItem(
      id: track.id,
      title: track.title,
      artist: track.artist,
      album: track.album.isEmpty ? null : track.album,
      duration: track.duration == Duration.zero ? null : track.duration,
      artUri: art == null ? null : Uri.tryParse(art),
    );
  }

  /// Play/pause. When the current song has a problem, this is also the way
  /// to try it again, so no mini player needs a button of its own for that.
  Future<void> togglePlayPause() async {
    if (_loading || _waitingToRetry) return; // already working on it
    final restoredAt = _restoredAt;
    if (restoredAt != null) {
      // The queue from the last session: nothing is loaded yet, so this is
      // the moment. Start the song from the second she left it at.
      await _loadAndPlay(resumeAt: restoredAt);
      return;
    }
    if (_problem != null) {
      await retry();
      return;
    }
    if (_player.playing) {
      await _player.pause();
    } else {
      await _player.play();
    }
  }

  /// Tries the current song again, from where it stopped if its connection
  /// dropped part-way through.
  Future<void> retry() async {
    if (current == null || _loading) return;
    await _loadAndPlay(resumeAt: _resumeAt);
  }

  /// User-initiated skip forward. Logs the OLD track (by actual position
  /// reached, subject to the 30s threshold) before switching.
  Future<void> next() async {
    if (_interlude) {
      await _loadAndPlay(); // skips the recording, on to the song after it
      return;
    }
    final listening = _isListening;
    final leaving = current?.id;
    final leavingTrack = current;
    final heard = _player.position;
    final index = _order.advance();
    if (index == null) {
      // The last song, repeat off: Next starts songs like hers, when
      // autoplay is on. The song keeps playing until they are ready.
      if (listening && _order.repeat == QueueRepeat.off) {
        await _autoplayAfterEnd(_loadSerial, skipped: true);
      }
      return;
    }
    final counts = skipCounts(
      listening: listening,
      playingId: leaving,
      chosenId: index < _queue.length ? _queue[index].id : null,
    );
    if (counts) _noteEarlySkip(leavingTrack, heard);
    _logCurrentListen(completedNaturally: false);
    if (!counts) {
      await _switchTo(index);
      return;
    }
    // A skipped song counts as a song, so a voice may come before the next.
    await _continueTo(index, ++_loadSerial, voiceAllowed: true);
  }

  /// User-initiated skip backward: always the previous song. Used by the
  /// swipe. Same logging rules as next().
  Future<void> previous() async {
    if (_interlude) {
      await _loadAndPlay();
      return;
    }
    final index = _order.back();
    if (index == null) return;
    _logCurrentListen(completedNaturally: false);
    await _switchTo(index);
  }

  /// What a "previous" button does: restart the song if it has been
  /// playing for a while, otherwise go back one song.
  Future<void> restartOrPrevious() async {
    if (position > _kRestartThreshold || !_order.hasPrevious) {
      await seek(Duration.zero);
      return;
    }
    await previous();
  }

  void toggleShuffle() {
    _order.setShuffle(!_order.shuffle);
    notifyListeners();
    _schedulePrefetch(); // the next song may have changed
  }

  /// Off, then all, then one, then off again.
  void cycleRepeat() {
    _order.repeat = switch (_order.repeat) {
      QueueRepeat.off => QueueRepeat.all,
      QueueRepeat.all => QueueRepeat.one,
      QueueRepeat.one => QueueRepeat.off,
    };
    notifyListeners();
    _schedulePrefetch();
  }

  /// Lines up the server's download of the song after this one. Only while
  /// this one is really loaded, so a failed or loading song asks for nothing.
  void _schedulePrefetch() {
    if (_loading || _problem != null || current == null) return;
    _prefetcher?.schedule(_upcomingTrack());
  }

  /// The song a skip would go to, or null when there is none, it can't be
  /// known yet, or the listener is looping the current one.
  Track? _upcomingTrack() {
    if (_order.repeat == QueueRepeat.one) return null;
    final index = _order.upcomingIndex;
    if (index == null || index == _currentIndex || index >= _queue.length) {
      return null;
    }
    return _queue[index];
  }

  Future<void> _switchTo(int index) async {
    _currentIndex = index;
    await _loadAndPlay();
  }

  /// Internal-only advance used after a track finishes on its own.
  /// Deliberately does NOT call _logCurrentListen() — the completion
  /// handler above already logged it, with the correct "full length"
  /// semantics. Logging here too would double-count every completed track.
  Future<void> _advanceAfterCompletion() async {
    final serial = _loadSerial;
    final index = _order.onSongEnded();
    // Nothing after the last song (and no repeat): with autoplay on, songs
    // like hers follow. Otherwise playback simply stops.
    if (index == null) {
      await _autoplayAfterEnd(serial);
      return;
    }

    // One of his recordings may come between the two songs. Never when the
    // same song is looping.
    await _continueTo(
      index,
      serial,
      voiceAllowed: _order.repeat != QueueRepeat.one,
    );
  }

  /// The queue has played out, or Next was pressed on its last song
  /// ([skipped]). Asks for songs like the ones heard and carries on with them,
  /// as a new queue named "Autoplay". Does nothing when autoplay is off,
  /// nothing similar is found, or she chooses something else while it is
  /// asked.
  Future<void> _autoplayAfterEnd(int serial, {bool skipped = false}) async {
    final autoplay = _autoplay;
    final radio = _radio;
    if (autoplay == null || radio == null || !autoplay.enabled) return;
    if (_radioBusy) return;
    // A song she said "Don't play this" to never leads a radio.
    final blocked = _blocked;
    final playing = current;
    final seeds = autoplaySeeds(
      queue: [
        for (final track in _queue)
          if (blocked == null || !blocked.leavesOut(track)) track,
      ],
      current: playing != null && (blocked?.leavesOut(playing) ?? false)
          ? null
          : playing,
    );
    if (seeds.isEmpty) return;

    _radioBusy = true;
    _autoplayNotices.add(AutoplayNotice.starting);
    try {
      final found = await radio.similarTo(seeds, limit: autoplayAsk);
      if (serial != _loadSerial) return; // she chose something else meanwhile
      final fresh = found == null
          ? const <Track>[]
          : freshRadioTracks(
              _withoutBlockedArtists(found),
              known: [
                for (final track in _queue) track.id,
                // Songs she keeps skipping don't come back.
                ...?_skips?.heavilySkipped(),
                // Nor do songs she said "Don't play this" to.
                ...?_blocked?.ids,
              ],
            );
      if (fresh.length < autoplayMinSongs) {
        _autoplayNotices.add(AutoplayNotice.failed);
        return;
      }

      // Next was pressed: the song she leaves is logged by how far it got.
      if (skipped) {
        _noteEarlySkip(current, _player.position);
        _logCurrentListen(completedNaturally: false);
      }
      _queue = fresh;
      _addedByHer.clear();
      _queueVersion++;
      _queueEdits++;
      _restoredAt = null;
      _source = const PlaySource(Words.autoplaySource);
      _order.start(length: fresh.length, startIndex: 0);
      _currentIndex = _order.currentIndex ?? 0;
      await _continueTo(
        _currentIndex,
        skipped ? ++_loadSerial : serial,
        voiceAllowed: true,
      );
    } finally {
      _radioBusy = false;
    }
  }

  /// Plays songs like [seed]: the song first, then what YouTube Music's radio
  /// plays after it. Only a YouTube song can start one.
  Future<RadioStart> startRadio(Track seed) async {
    final radio = _radio;
    if (radio == null || _radioBusy) return RadioStart.couldNotAsk;
    _radioBusy = true;
    try {
      final found = await radio.similarTo([seed], limit: autoplayAsk);
      if (found == null) return RadioStart.couldNotAsk;
      final fresh = freshRadioTracks(
        _withoutBlockedArtists(found),
        known: [seed.id, ...?_blocked?.ids],
      );
      if (fresh.isEmpty) return RadioStart.noneFound;

      final queue = [seed, ...fresh];
      final source = PlaySource(Words.radioSource(seed.title));
      if (current?.id == seed.id && _isListening) {
        // The song she is hearing carries on without a break: only what
        // comes after it changes.
        _queue = queue;
        _addedByHer.clear();
        _queueVersion++;
        _queueEdits++;
        _source = source;
        _order.start(length: queue.length, startIndex: 0);
        _currentIndex = _order.currentIndex ?? 0;
        notifyListeners();
        _schedulePrefetch();
        return RadioStart.started;
      }
      await playQueue(queue, source: source);
      return RadioStart.started;
    } finally {
      _radioBusy = false;
    }
  }

  /// The song at [index] is next. Counts the song that just ended or was
  /// skipped, and plays one of his recordings first when one is due (and is
  /// on the phone), otherwise the song. [serial] is the [_loadSerial] from
  /// when this started: if she chose something else while the recording was
  /// being picked, this does nothing.
  Future<void> _continueTo(
    int index,
    int serial, {
    required bool voiceAllowed,
  }) async {
    final edits = _queueEdits;
    final voice = voiceAllowed ? await _voices?.afterSong() : null;
    if (serial != _loadSerial) return; // she chose something meanwhile
    if (edits != _queueEdits) {
      // The playlist changed while the recording was being picked: the order
      // already follows the new queue, so ask it where it stands now.
      final now = _order.currentIndex;
      if (now == null) return;
      index = now;
    }
    if (voice == null) {
      await _switchTo(index);
      return;
    }
    await _playInterlude(voice, upNext: index);
  }

  /// Plays his recording [voice], then (when it ends, see the completion
  /// handler) the song at [upNext]. Nothing is credited to listening stats
  /// and the song's own retry and stall rules stay out of it. If the
  /// recording cannot be played, the song simply starts.
  Future<void> _playInterlude(File voice, {required int upNext}) async {
    final serial = ++_loadSerial;
    _dropClip();
    _stalls.reset();
    _retryTimer?.cancel();
    _prefetcher?.cancel();
    _currentIndex = upNext;
    _loadedId = null;
    _played.moveTo(Duration.zero);
    _autoRetries = 0;
    _problem = null;
    _resumeAt = null;
    _loading = false;
    _interlude = true;
    notifyListeners();

    try {
      if (_supportsBackgroundPlayback) {
        await _player.setAudioSource(
          AudioSource.uri(Uri.file(voice.path), tag: _voiceItem()),
        );
      } else {
        await _player.setFilePath(voice.path);
      }
      if (serial != _loadSerial) return; // another song took over
      _prefetcher?.schedule(current); // the song that follows warms up now
      await _player.play();
    } catch (error) {
      debugPrint('Voice not played: $error');
      if (serial == _loadSerial) unawaited(_loadAndPlay());
    }
  }

  MediaItem _voiceItem() => const MediaItem(
        id: 'voice',
        title: Words.voiceBreakTitle,
        artist: Words.voiceBreakFrom,
      );

  Future<void> seek(Duration position) {
    _played.moveTo(position);
    if (_restoredAt != null) {
      // Nothing is loaded yet: remember where she wants it to start.
      _restoredAt = position;
      notifyListeners();
      return Future.value();
    }
    return _player.seek(position);
  }

  // -- a letter's recording, outside the queue ---------------------------
  //
  // On a phone there is one audio player (the lock-screen plugin allows no
  // more), so a letter's recording borrows it. The queue, the order, the
  // listening stats and the saved queue are not touched: the song she was on
  // is put into the same waiting state as a queue from the last session, so
  // it starts again, from where it was, only when she presses play.

  /// True from opening a recording until it is closed or a song takes over.
  bool _clipOpen = false;

  /// Bumped when a clip is closed or taken over, so one still opening knows.
  int _clipSerial = 0;

  final StreamController<ClipStatus> _clipEvents =
      StreamController<ClipStatus>.broadcast();

  @override
  Stream<ClipStatus> get clipStatus => _clipEvents.stream;

  void _emitClip([ClipEnd end = ClipEnd.none]) {
    if (_clipEvents.isClosed || !_clipEvents.hasListener) return;
    _clipEvents.add(ClipStatus(
      position: _player.position,
      duration: _player.duration ?? Duration.zero,
      playing: _player.playing,
      end: end,
    ));
  }

  @override
  Future<void> openClip(
    File file, {
    required String title,
    required String artist,
  }) async {
    final serial = ++_clipSerial;
    if (!_clipOpen) {
      // Whatever was going on stops mattering: a song still loading, a quiet
      // retry, one of his recordings between songs.
      _loadSerial++;
      _retryTimer?.cancel();
      _prefetcher?.cancel();
      _stalls.reset();
      final song = current;
      if (song != null) {
        // Where to pick the song up again. A song that had already ended
        // starts over, and a voice between songs leaves the song after it
        // to start from its beginning.
        final resumeAt =
            _loading || _player.processingState == ProcessingState.completed
                ? Duration.zero
                : positionToSave;
        _restoredAt = resumeAt;
        _played.moveTo(resumeAt);
      }
      _loadedId = null;
      _loading = false;
      _problem = null;
      _resumeAt = null;
      _autoRetries = 0;
      _interlude = false;
      _clipOpen = true;
      notifyListeners();
    }

    try {
      await _player.pause();
      if (_supportsBackgroundPlayback) {
        await _player.setAudioSource(
          AudioSource.uri(
            Uri.file(file.path),
            tag: MediaItem(id: 'letter', title: title, artist: artist),
          ),
        );
      } else {
        await _player.setFilePath(file.path);
      }
    } catch (error) {
      // Closed or taken meanwhile: whoever did that has the player now.
      if (serial != _clipSerial) return;
      await closeClip(); // the music stays paused; she can press play
      rethrow;
    }
    // Closed or taken while it was loading. Whoever did that has the player
    // now, so it is left alone.
    if (serial != _clipSerial) return;
    _emitClip(); // the length is known now
  }

  @override
  Future<void> playClip() async {
    if (!_clipOpen) return;
    // play() finishes only when playback stops again, so it is not awaited.
    unawaited(_player.play().catchError((Object error) {
      debugPrint('Letter recording not played: $error');
    }));
  }

  @override
  Future<void> pauseClip() async {
    if (_clipOpen) await _player.pause();
  }

  @override
  Future<void> seekClip(Duration to) async {
    if (_clipOpen) await _player.seek(to);
  }

  @override
  Future<void> closeClip() async {
    if (!_clipOpen) return;
    _clipOpen = false;
    _clipSerial++;
    await _player.stop();
    notifyListeners(); // the mini player shows the paused song again
  }

  /// A song or a voice between songs starts: the recording is gone.
  void _dropClip() {
    if (!_clipOpen) return;
    _clipOpen = false;
    _clipSerial++;
    _emitClip(ClipEnd.taken);
  }

  // -- keeping the queue between sessions ---------------------------------

  /// What the saved queue would hold now, or null when there is nothing worth
  /// keeping: no queue, or only a letter's recording playing (the queue she
  /// had before it is still what is saved).
  SavedQueue? snapshot() {
    final song = current;
    if (song == null || song.isLetterRecording) return null;
    if (_queue.length > SavedQueue.maxTracks) return null;
    if (_queue.any((t) => t.isLetterRecording)) return null;
    return SavedQueue(
      tracks: List<Track>.of(_queue),
      index: _currentIndex,
      position: positionToSave,
      order: _order.toJson(),
      sourceName: _source?.name,
      sourcePlaylistId: _source?.playlistId,
      savedAt: DateTime.now(),
    );
  }

  /// How far into the song to save. While one of his voice recordings plays
  /// between songs, the song waiting after it is saved from its start.
  Duration get positionToSave => _interlude ? Duration.zero : position;

  /// Everything about the queue except how far into the song she is. It
  /// changes only when she does something (a new queue, a skip, shuffle,
  /// repeat), so the saved queue is rewritten for those, and for the position
  /// only now and then. Null when there is nothing worth saving.
  String? get saveSignature {
    final song = current;
    if (song == null || song.isLetterRecording) return null;
    return '$_queueVersion|$_currentIndex|${_order.shuffle}|'
        '${_order.repeat.name}|${_source?.name}|${_source?.playlistId}';
  }

  /// Puts back the queue from the last session: the songs, the order, the song
  /// she was on, the playlist it came from, and the second she was at. It
  /// stays paused and loads no audio; the song starts when she presses play.
  /// Does nothing, and returns false, if something has already been played
  /// this time.
  bool restore(SavedQueue saved) {
    if (_queue.isNotEmpty) return false;
    _queue = saved.tracks;
    _addedByHer.clear();
    _queueVersion++;
    final name = saved.sourceName;
    _source = name == null
        ? null
        : PlaySource(name, playlistId: saved.sourcePlaylistId);
    if (!_order.restore(saved.order, length: saved.tracks.length) ||
        _order.currentIndex != saved.index) {
      // The saved order does not fit (songs were dropped, or it is damaged):
      // carry on from the same song with a fresh order.
      _order.start(length: saved.tracks.length, startIndex: saved.index);
    }
    _currentIndex = saved.index;
    _restoredAt = saved.position;
    _played.moveTo(saved.position);
    notifyListeners();
    return true;
  }

  /// Sets the volume and persists it. Dragging the slider to zero is treated
  /// as an implicit mute — the premute memory is only updated for non-zero
  /// values, so unmuting after a drag-to-zero still restores a sensible level.
  Future<void> setVolume(double level) async {
    final clamped = VolumeLevel.clamp(level);
    if (clamped > VolumeLevel.min) _premuteVolume = clamped;
    _volume = clamped;
    await _player.setVolume(clamped);
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_kVolumeKey, clamped);
  }

  /// Mutes when audible, unmutes to the last remembered level when already
  /// muted. The remembered level is also saved so a cold restart unmutes
  /// to the right place.
  Future<void> toggleMute() async {
    final next = VolumeLevel.isMuted(_volume)
        ? VolumeLevel.unmutedLevel(_premuteVolume)
        : VolumeLevel.min;
    await setVolume(next);
  }

  /// Reads the saved volume from SharedPreferences and applies it.
  /// Called once from the constructor; the player defaults to 1.0 until
  /// this resolves, which is quick enough that the user never hears it.
  Future<void> _loadVolume() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getDouble(_kVolumeKey);
    if (saved != null) {
      // Restore muted state too: if saved is 0 the slider shows 0,
      // but _premuteVolume stays at its default so unmuting works.
      _volume = VolumeLevel.clamp(saved);
      await _player.setVolume(_volume);
      notifyListeners();
    }
  }

  /// The single place listening time gets recorded. Two distinct modes:
  ///
  /// - completedNaturally: true  → the track played to the end on its
  ///   own. Always logs the FULL track length, with no threshold — even
  ///   a track shorter than 30 seconds counts if it played in full.
  ///
  /// - completedNaturally: false → the user skipped/switched away mid
  ///   track. Logs exactly how far the playhead got (_player.position,
  ///   not wall-clock time — immune to pauses/buffering skewing the
  ///   number), and only counts if that's 30 seconds or more.
  void _logCurrentListen({required bool completedNaturally}) {
    final track = current;
    if (track == null || _loadedId != track.id) return;
    // A letter's recording is not a song she listened to.
    if (track.isLetterRecording) return;

    final Duration listened;
    if (completedNaturally) {
      final playerDuration = _player.duration;
      listened = (playerDuration != null && playerDuration > Duration.zero)
          ? playerDuration
          : track.duration;
    } else {
      final pos = _player.position;
      final dur = _player.duration;
      // Defensive clamp: position should never exceed duration, but
      // guard against any rare floating-point/backend rounding blip.
      listened = (dur != null && dur > Duration.zero && pos > dur) ? dur : pos;
    }

    if (listened <= Duration.zero) return;
    if (!completedNaturally && listened < _kMinPartialListenThreshold) return;

    statsService.logListen(track, listened);
  }

  /// The player reports a failure while a song is playing (the connection
  /// dropped, the server restarted). A failure while LOADING is reported by
  /// the load itself, so it is ignored here.
  void _onPlaybackError(Object error, [StackTrace? stackTrace]) {
    final track = current;
    if (_clipOpen) return; // not the song's: see openClip
    if (_loading || track == null || _loadedId != track.id) return;

    debugPrint('Playback error on ${track.id}: $error');
    if (_tryAgainQuietly(track, _player.position)) return;
    _resumeAt = _player.position;
    _problem = track.isLocal
        ? PlaybackProblem.unexpected
        : PlaybackProblem.connectionLost;
    notifyListeners();
  }

  /// A YouTube song that is meant to be playing but has stopped moving: its
  /// connection was cut and the player never said. Treated like any other
  /// drop, so it is asked for again from the same place.
  void _checkForStall() {
    if (_clipOpen) return; // a letter's recording is not a stream
    final track = current;
    final position = _player.position;
    final total = _player.duration ?? track?.duration ?? Duration.zero;
    final finishing = total > Duration.zero && position >= total - _kNearTheEnd;
    final stalled = _stalls.tick(
      position: position,
      expectingSound: track != null &&
          !track.isLocal &&
          !_loading &&
          _player.playing &&
          _player.processingState != ProcessingState.completed &&
          !finishing &&
          !(_retryTimer?.isActive ?? false),
      buffering: _player.processingState == ProcessingState.buffering,
      now: DateTime.now(),
    );
    if (stalled && track != null) {
      debugPrint('Playback of ${track.id} stood still at '
          '${position.inSeconds}s (${_player.processingState.name})');
      _onPlaybackError('the song stood still');
    }
  }

  /// Whether the stream of [track] stopped well before the song's length.
  /// [reached] is how far it got (see [_played]), never the player's own
  /// position, which is zero by the time a song has ended.
  bool _endedEarly(Track track, Duration reached) {
    if (track.isLocal) return false;
    return endedEarly(
      reached: reached,
      total: _player.duration ?? track.duration,
      margin: _kEarlyEndMargin,
    );
  }

  /// Asks for [track] again from [at] after a short pause (1, 2, then 4
  /// seconds), without telling the listener. False once it has been tried
  /// enough, or for a local song, so the caller does what it always did.
  bool _tryAgainQuietly(Track track, Duration at) {
    if (track.isLocal || _autoRetries >= _kMaxAutoRetries) return false;
    if (_retryTimer?.isActive ?? false) return true; // already on its way

    final wait = Duration(seconds: 1 << _autoRetries);
    _autoRetries++;
    _retryPoint = at;
    _resumeAt = at;
    debugPrint('Stream of ${track.id} dropped at ${at.inSeconds}s, '
        'trying again in ${wait.inSeconds}s ($_autoRetries of '
        '$_kMaxAutoRetries)');
    _retryTimer = Timer(wait, () {
      if (current?.id != track.id || _loading) return;
      unawaited(_loadAndPlay(resumeAt: at));
    });
    notifyListeners(); // the play button shows it is working on it
    return true;
  }

  @override
  void dispose() {
    _watchdog?.cancel();
    _retryTimer?.cancel();
    _prefetcher?.dispose();
    unawaited(_clipEvents.close());
    unawaited(_autoplayNotices.close());
    // App closing mid-track is the same as a manual skip — same rules.
    _logCurrentListen(completedNaturally: false);
    _player.dispose();
    super.dispose();
  }
}
