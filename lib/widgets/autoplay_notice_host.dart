import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../content/words.dart';
import '../services/autoplay_service.dart';
import '../services/player_service.dart';

/// Shows a short pop-up when autoplay starts (the queue ended, or Next was
/// pressed on the last song) and another if it can't. It wraps the whole app,
/// so it is shown on every screen, over the mini player's own controls too.
class AutoplayNoticeHost extends StatefulWidget {
  final Widget child;

  const AutoplayNoticeHost({super.key, required this.child});

  @override
  State<AutoplayNoticeHost> createState() => _AutoplayNoticeHostState();
}

class _AutoplayNoticeHostState extends State<AutoplayNoticeHost> {
  StreamSubscription<AutoplayNotice>? _subscription;

  @override
  void initState() {
    super.initState();
    _subscription = context.read<PlayerService>().autoplayNotices.listen(_show);
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    super.dispose();
  }

  void _show(AutoplayNotice notice) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    final text = switch (notice) {
      AutoplayNotice.starting => Words.autoplayStarting,
      AutoplayNotice.failed => Words.autoplayFailed,
    };
    // A new message replaces the one still showing.
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(text), duration: const Duration(seconds: 3)),
      );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
