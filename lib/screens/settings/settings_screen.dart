import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../content/labels.dart';
import '../../content/words.dart';
import '../../models/music_language.dart';
import '../../services/settings_service.dart';
import '../../theme/colors.dart';
import '../../theme/responsive.dart';
import '../../theme/shape.dart';
import '../../theme/swar_glyphs.dart';
import '../../theme/typography.dart';
import '../../widgets/mini_player_bar.dart';
import '../../widgets/swar_icon.dart';
import '../taste/taste_screen.dart';

/// Her settings. The first draft: the languages new music comes in. More
/// will be added here as the app grows.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  static void open(BuildContext context) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => const SettingsScreen(),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.base,
      appBar: AppBar(
        backgroundColor: AppColors.base,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: const SwarIcon(
            glyph: SwarGlyph.back,
            size: 24,
            color: AppColors.textPrimary,
          ),
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ),
      bottomNavigationBar: const MiniPlayerBar(padBottom: true),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: Responsive.contentMaxWidth,
          ),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            children: const [
              _Title(),
              SizedBox(height: 20),
              _TasteEntry(),
              SizedBox(height: 24),
              _LanguagesSection(),
            ],
          ),
        ),
      ),
    );
  }
}

class _Title extends StatelessWidget {
  const _Title();

  @override
  Widget build(BuildContext context) {
    return Text(Labels.settings, style: AppType.display);
  }
}

/// The way into the Your taste page.
class _TasteEntry extends StatelessWidget {
  const _TasteEntry();

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(AppShape.card),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => TasteScreen.open(context),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            border: Border.all(color: AppColors.hairline),
            borderRadius: BorderRadius.circular(AppShape.card),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(Labels.yourTaste, style: AppType.sectionLabel),
                    const SizedBox(height: 4),
                    Text(Words.tasteHint, style: AppType.bodyMuted),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: AppColors.textSecondary),
            ],
          ),
        ),
      ),
    );
  }
}

/// The language chips. Hindi and English are on until she changes them, and
/// one always stays on.
class _LanguagesSection extends StatelessWidget {
  const _LanguagesSection();

  Future<void> _toggle(
    BuildContext context,
    SettingsService settings,
    MusicLanguage language,
    bool on,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final changed = await settings.setLanguage(language.code, on);
    if (!changed && !on && settings.isOn(language.code)) {
      messenger.showSnackBar(
        const SnackBar(content: Text(Words.keepOneLanguage)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsService>();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(Labels.musicLanguages, style: AppType.sectionLabel),
        const SizedBox(height: 4),
        Text(Words.musicLanguagesHelp, style: AppType.bodyMuted),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final language in musicLanguages)
              FilterChip(
                label: Text(
                  language.name,
                  style: AppType.body.copyWith(
                    color: settings.isOn(language.code)
                        ? AppColors.accent
                        : AppColors.textPrimary,
                  ),
                ),
                selected: settings.isOn(language.code),
                onSelected: (on) => _toggle(context, settings, language, on),
                backgroundColor: AppColors.surface,
                selectedColor: AppColors.accent.withValues(alpha: 0.18),
                checkmarkColor: AppColors.accent,
                side: BorderSide(
                  color: settings.isOn(language.code)
                      ? AppColors.accent
                      : AppColors.hairline,
                ),
              ),
          ],
        ),
      ],
    );
  }
}
