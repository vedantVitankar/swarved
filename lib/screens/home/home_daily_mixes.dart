import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../content/labels.dart';
import '../../content/words.dart';
import '../../models/daily_mix.dart';
import '../../services/daily_mix_service.dart';
import '../../theme/colors.dart';
import '../../theme/shape.dart';
import '../../theme/typography.dart';
import '../../widgets/mix_cover.dart';
import '../mix/mix_screen.dart';

/// "Daily mixes": the Daily Mixes (each from one of her playlists), "New for
/// you", and the mixes made from her listening (her usual hour, On repeat,
/// Throwback), as a row of covers on Home.
/// Brings its own gap above, and nothing at all until there are mixes (she
/// doesn't know enough songs yet, or the server could not be reached), so
/// Home looks as it did before.
class HomeDailyMixes extends StatefulWidget {
  const HomeDailyMixes({super.key});

  static const double _cover = 132;

  @override
  State<HomeDailyMixes> createState() => _HomeDailyMixesState();
}

class _HomeDailyMixesState extends State<HomeDailyMixes> {
  @override
  Widget build(BuildContext context) {
    final service = context.watch<DailyMixService>();
    final mixes = service.mixes;

    // Makes today's mixes when there are none. Cheap when they are there.
    if (!service.loading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) context.read<DailyMixService>().ensureFresh();
      });
    }

    if (mixes.isEmpty && !service.loading) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(Labels.dailyMixes, style: AppType.sectionLabel),
              ),
              if (!service.loading && mixes.isNotEmpty)
                TextButton(
                  onPressed: service.refresh,
                  child: Text(Labels.refreshMixes, style: AppType.goldLabel),
                ),
            ],
          ),
          if (mixes.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(Words.mixesMaking, style: AppType.bodyMuted),
            )
          else ...[
            const SizedBox(height: 6),
            // The row is as tall as its cards need, whatever the text size,
            // so the words under a cover can never overflow.
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < mixes.length; i++) ...[
                    if (i > 0) const SizedBox(width: 12),
                    _MixCard(mix: mixes[i]),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MixCard extends StatelessWidget {
  final DailyMix mix;

  const _MixCard({required this.mix});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: HomeDailyMixes._cover,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppShape.panel),
          onTap: () => MixScreen.open(context, mix.id),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MixCover(
                tracks: mix.tracks,
                size: HomeDailyMixes._cover,
                radius: AppShape.panel,
              ),
              const SizedBox(height: 6),
              Text(
                mix.title,
                style: AppType.body.copyWith(color: AppColors.textPrimary),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                mix.subtitle,
                style: AppType.caption,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
