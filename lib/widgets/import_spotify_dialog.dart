import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../content/labels.dart';
import '../content/words.dart';
import '../models/playlist.dart';
import '../models/spotify_import.dart';
import '../models/youtube_result.dart';
import '../services/server_api.dart';
import '../services/spotify_matcher.dart';
import '../theme/colors.dart';
import '../theme/shape.dart';
import '../theme/typography.dart';
import 'import_playlist_dialog.dart' show PlaylistImportChoice;

/// Asks for a Spotify playlist link, has the server read it, finds each song
/// on YouTube Music while a progress line counts, then shows the playlist's
/// name (she can change it), how many songs were found, and which were not.
/// Answers the choice, or null when she cancels. Nothing is made here: the
/// caller makes the playlist.
Future<PlaylistImportChoice?> showImportSpotifyDialog(BuildContext context) {
  return showDialog<PlaylistImportChoice>(
    context: context,
    builder: (_) => const _SpotifyDialog(),
  );
}

enum _Step { link, reading, matching, confirm }

class _SpotifyDialog extends StatefulWidget {
  const _SpotifyDialog();

  @override
  State<_SpotifyDialog> createState() => _SpotifyDialogState();
}

class _SpotifyDialogState extends State<_SpotifyDialog> {
  /// The most not-found songs listed by name.
  static const _listedMissing = 6;

  final _link = TextEditingController();
  final _name = TextEditingController();

  _Step _step = _Step.link;
  String? _message;
  bool _cancelled = false;

  SpotifyPlaylist? _playlist;
  int _answered = 0;
  List<YoutubeResult> _found = const [];
  List<SpotifySong> _missing = const [];

  @override
  void dispose() {
    _cancelled = true;
    _link.dispose();
    _name.dispose();
    super.dispose();
  }

  String get _cleanName => Playlist.cleanName(_name.text);

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim();
    if (text == null || text.isEmpty || !mounted) return;
    setState(() {
      _link.text = text;
      _link.selection = TextSelection.collapsed(offset: text.length);
      _message = null;
    });
  }

  void _cancel() {
    _cancelled = true;
    Navigator.of(context).pop();
  }

  void _backToLink(String message) {
    setState(() {
      _step = _Step.link;
      _message = message;
    });
  }

  Future<void> _read() async {
    final link = _link.text.trim();
    if (link.isEmpty || _step != _Step.link) return;
    final api = context.read<ServerApi>();
    setState(() {
      _step = _Step.reading;
      _message = null;
    });

    final result = await api.readSpotifyPlaylist(link);
    if (!mounted || _cancelled) return;

    switch (result) {
      case ServerOk(:final value):
        final playlist = value.playlist;
        if (playlist == null) {
          _backToLink(_problemText(value.problem));
          return;
        }
        _playlist = playlist;
        await _match(api, playlist);
      case ServerUnauthorized():
        _backToLink(Words.importUnauthorized);
      case ServerUnavailable():
        _backToLink(Words.importUnreachable);
      case ServerUnexpected():
        _backToLink(Words.importFailed);
    }
  }

  Future<void> _match(ServerApi api, SpotifyPlaylist playlist) async {
    setState(() {
      _step = _Step.matching;
      _answered = 0;
    });

    final outcome = await matchSpotifySongs(
      playlist.songs,
      ask: api.matchSpotifySongs,
      onProgress: (answered) {
        if (mounted && !_cancelled) setState(() => _answered = answered);
      },
      isCancelled: () => !mounted || _cancelled,
    );
    if (!mounted || _cancelled) return;

    switch (outcome) {
      case SpotifyMatchCancelled():
        return;
      case SpotifyMatchStopped(:final reason):
        _backToLink(switch (reason) {
          ServerUnauthorized() => Words.importUnauthorized,
          ServerUnavailable() => Words.importUnreachable,
          _ => Words.importFailed,
        });
      case SpotifyMatched(:final matches):
        final found = <YoutubeResult>[];
        final missing = <SpotifySong>[];
        for (var i = 0; i < matches.length; i++) {
          final song = matches[i].song;
          if (song != null) {
            found.add(song);
          } else {
            missing.add(playlist.songs[i]);
          }
        }
        if (found.isEmpty) {
          _backToLink(Words.spotifyNothingFound);
          return;
        }
        setState(() {
          _found = found;
          _missing = missing;
          _name.text = Playlist.cleanName(
            playlist.title.isEmpty
                ? Labels.importSpotifyDefaultName
                : playlist.title,
          );
          _step = _Step.confirm;
        });
    }
  }

  String _problemText(SpotifyImportProblem? problem) {
    return switch (problem) {
      SpotifyImportProblem.badLink => Words.spotifyBadLink,
      SpotifyImportProblem.shortLink => Words.spotifyShortLink,
      SpotifyImportProblem.unavailable || null => Words.spotifyUnavailable,
    };
  }

  void _confirm() {
    final name = _cleanName;
    if (_found.isEmpty || name.isEmpty) return;
    Navigator.of(context).pop(PlaylistImportChoice(name: name, songs: _found));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppShape.card),
        side: const BorderSide(color: AppColors.hairline),
      ),
      title: Text(Labels.importFromSpotify, style: AppType.trackTitle),
      content: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 280, maxWidth: 420),
        child: switch (_step) {
          _Step.link => _linkContent(),
          _Step.reading => _workingContent(Words.importReading),
          _Step.matching => _workingContent(
              Words.spotifyMatching(_answered, _playlist?.songs.length ?? 0),
              progress: _playlist == null || _playlist!.songs.isEmpty
                  ? null
                  : _answered / _playlist!.songs.length,
            ),
          _Step.confirm => _confirmContent(),
        },
      ),
      actions: _actions(),
    );
  }

  Widget _linkContent() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _link,
          autofocus: true,
          keyboardType: TextInputType.url,
          style: AppType.body,
          cursorColor: AppColors.accent,
          onChanged: (_) => setState(() => _message = null),
          onSubmitted: (_) => _read(),
          decoration: InputDecoration(
            hintText: Labels.importSpotifyHint,
            hintStyle: AppType.bodyMuted,
            enabledBorder: const UnderlineInputBorder(
              borderSide: BorderSide(color: AppColors.hairline),
            ),
            focusedBorder: const UnderlineInputBorder(
              borderSide: BorderSide(color: AppColors.accent),
            ),
          ),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: _paste,
            child: Text(
              Labels.importPaste,
              style: AppType.body.copyWith(color: AppColors.accent),
            ),
          ),
        ),
        if (_message != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              _message!,
              style: AppType.bodyMuted.copyWith(color: AppColors.danger),
            ),
          ),
      ],
    );
  }

  /// A line of words with a spinner, or with a bar once there is progress.
  Widget _workingContent(String text, {double? progress}) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppColors.accent,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(child: Text(text, style: AppType.bodyMuted)),
          ],
        ),
        if (progress != null) ...[
          const SizedBox(height: 16),
          LinearProgressIndicator(
            value: progress,
            minHeight: 3,
            color: AppColors.accent,
            backgroundColor: AppColors.hairline,
          ),
        ],
      ],
    );
  }

  Widget _confirmContent() {
    final playlist = _playlist!;
    final shownMissing = _missing.take(_listedMissing).toList();
    final hiddenMissing = _missing.length - shownMissing.length;
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _name,
            maxLength: Playlist.maxNameLength,
            textCapitalization: TextCapitalization.sentences,
            style: AppType.body,
            cursorColor: AppColors.accent,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _confirm(),
            decoration: InputDecoration(
              hintText: Labels.playlistNameHint,
              hintStyle: AppType.bodyMuted,
              counterText: '',
              enabledBorder: const UnderlineInputBorder(
                borderSide: BorderSide(color: AppColors.hairline),
              ),
              focusedBorder: const UnderlineInputBorder(
                borderSide: BorderSide(color: AppColors.accent),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            Words.spotifyFound(_found.length, playlist.songs.length),
            style: AppType.body,
          ),
          if (_missing.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(Words.spotifyNotFound, style: AppType.bodyMuted),
            const SizedBox(height: 4),
            for (final song in shownMissing)
              Text(
                song.artist.isEmpty ? song.title : '${song.title} - ${song.artist}',
                style: AppType.caption,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            if (hiddenMissing > 0)
              Text(Words.spotifyMore(hiddenMissing), style: AppType.caption),
          ],
          if (playlist.skipped > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                Words.importSkipped(playlist.skipped),
                style: AppType.bodyMuted,
              ),
            ),
          if (playlist.truncated)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(Words.spotifyTruncated, style: AppType.bodyMuted),
            ),
        ],
      ),
    );
  }

  List<Widget> _actions() {
    final cancel = TextButton(
      onPressed: _cancel,
      child: Text(
        Labels.cancel,
        style: AppType.body.copyWith(color: AppColors.textSecondary),
      ),
    );
    switch (_step) {
      case _Step.reading:
      case _Step.matching:
        return [cancel];
      case _Step.link:
        final ready = _link.text.trim().isNotEmpty;
        return [
          cancel,
          TextButton(
            onPressed: ready ? _read : null,
            child: Text(
              Labels.importRead,
              style: AppType.body.copyWith(
                color: ready ? AppColors.accent : AppColors.textFaint,
              ),
            ),
          ),
        ];
      case _Step.confirm:
        final ready = _cleanName.isNotEmpty;
        return [
          cancel,
          TextButton(
            onPressed: ready ? _confirm : null,
            child: Text(
              Words.importSongs(_found.length),
              style: AppType.body.copyWith(
                color: ready ? AppColors.accent : AppColors.textFaint,
              ),
            ),
          ),
        ];
    }
  }
}
