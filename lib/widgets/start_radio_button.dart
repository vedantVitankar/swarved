import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../content/labels.dart';
import '../content/words.dart';
import '../models/track.dart';
import '../services/player_service.dart';
import '../services/radio_service.dart';
import '../theme/colors.dart';
import '../theme/typography.dart';

/// "Start radio": the song carries on, and songs like it follow. For a
/// YouTube song only: nothing is drawn for a local one, which can't start a
/// radio. Says so below when it didn't work.
class StartRadioButton extends StatefulWidget {
  final Track track;

  const StartRadioButton({super.key, required this.track});

  @override
  State<StartRadioButton> createState() => _StartRadioButtonState();
}

class _StartRadioButtonState extends State<StartRadioButton> {
  bool _busy = false;

  Future<void> _start() async {
    if (_busy) return;
    final player = context.read<PlayerService>();
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);

    final result = await player.startRadio(widget.track);

    if (mounted) setState(() => _busy = false);
    final message = switch (result) {
      RadioStart.started => null,
      RadioStart.noneFound => Words.radioNone,
      RadioStart.couldNotAsk => Words.radioFailed,
    };
    if (message != null) {
      messenger.showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.track.isLocal) return const SizedBox.shrink();
    return TextButton(
      onPressed: _busy ? null : _start,
      child: Text(
        Labels.startRadio,
        style: AppType.body.copyWith(
          color: _busy ? AppColors.textFaint : AppColors.accent,
        ),
      ),
    );
  }
}
