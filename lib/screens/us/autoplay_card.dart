import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../content/labels.dart';
import '../../services/autoplay_service.dart';
import '../../theme/colors.dart';
import '../../theme/shape.dart';
import '../../theme/typography.dart';

/// The Autoplay switch: when her songs run out, songs like them keep
/// playing.
class AutoplayCard extends StatelessWidget {
  const AutoplayCard({super.key});

  @override
  Widget build(BuildContext context) {
    final autoplay = context.watch<AutoplayService>();

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
        decoration: BoxDecoration(
          color: AppColors.surface,
          border: Border.all(color: AppColors.hairline),
          borderRadius: BorderRadius.circular(AppShape.card),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(Labels.autoplayTitle, style: AppType.sectionLabel),
                  const SizedBox(height: 4),
                  Text(Labels.autoplayHelp, style: AppType.bodyMuted),
                ],
              ),
            ),
            SwitchTheme(
              data: SwitchThemeData(
                thumbColor: WidgetStateProperty.resolveWith(
                  (states) => states.contains(WidgetState.selected)
                      ? AppColors.accent
                      : AppColors.textSecondary,
                ),
                trackColor: WidgetStateProperty.resolveWith(
                  (states) => states.contains(WidgetState.selected)
                      ? AppColors.accent.withValues(alpha: 0.35)
                      : AppColors.hairline,
                ),
              ),
              child: Switch(
                value: autoplay.enabled,
                onChanged: autoplay.setEnabled,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
