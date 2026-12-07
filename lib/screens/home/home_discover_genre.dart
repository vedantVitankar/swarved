import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../content/labels.dart';
import '../../content/text_keys.dart';
import '../../content/words.dart';
import '../../models/genre.dart';
import '../../models/music_language.dart';
import '../../services/content_service.dart';
import '../../services/genre_service.dart';
import '../../services/settings_service.dart';
import '../../theme/colors.dart';
import '../../theme/shape.dart';
import '../../theme/swar_glyphs.dart';
import '../../theme/typography.dart';
import '../../utils/genre_picks.dart';
import '../../widgets/compact_icon_button.dart';
import '../../widgets/content_text.dart';
import '../genre/genre_screen.dart';

/// "Discover new genre" on Home: a search bar that asks what she wants to
/// hear, and eight genres to open, picked at random from the languages she
/// chose. Its heading and the bar's words can be replaced from the admin
/// site. Nothing is drawn until the genres are there (the server could not
/// be reached, say), so Home looks as it did before.
class HomeDiscoverGenre extends StatefulWidget {
  const HomeDiscoverGenre({super.key});

  @override
  State<HomeDiscoverGenre> createState() => _HomeDiscoverGenreState();
}

class _HomeDiscoverGenreState extends State<HomeDiscoverGenre> {
  @override
  Widget build(BuildContext context) {
    final service = context.watch<GenreService>();
    // A language turned on or off in Settings changes which genres fit.
    context.watch<SettingsService>();
    final genres = service.picks;

    // Gets the genres when there are none for today. Cheap when they are
    // there, and it waits after a try that found nothing.
    if (!service.loading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) context.read<GenreService>().ensureFresh();
      });
    }

    if (genres.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: ContentText(
                  textKey: TextKeys.genreHeading,
                  fallback: Words.genreHeading,
                  style: AppType.sectionLabel,
                ),
              ),
              TextButton(
                onPressed: service.loading ? null : service.refresh,
                child: Text(Labels.refreshGenres, style: AppType.goldLabel),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const _GenreSearchBar(),
          const SizedBox(height: 14),
          _GenreGrid(genres: genres),
        ],
      ),
    );
  }
}

/// The rose-tinted bar. Its question is his to word.
class _GenreSearchBar extends StatefulWidget {
  const _GenreSearchBar();

  @override
  State<_GenreSearchBar> createState() => _GenreSearchBarState();
}

class _GenreSearchBarState extends State<_GenreSearchBar> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _search() {
    final text = _controller.text.trim();
    if (text.length < 2) return;
    FocusScope.of(context).unfocus();
    GenreScreen.openSearch(context, text);
  }

  @override
  Widget build(BuildContext context) {
    final hint = context.select<ContentService, String>(
      (content) => content.textFor(TextKeys.genreSearchHint, Words.genreSearchHint),
    );
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppShape.button),
      borderSide: BorderSide(color: AppColors.accent.withValues(alpha: 0.35)),
    );

    return TextField(
      controller: _controller,
      textInputAction: TextInputAction.search,
      style: AppType.body,
      cursorColor: AppColors.accent,
      onSubmitted: (_) => _search(),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: AppType.bodyMuted,
        filled: true,
        fillColor: AppColors.accent.withValues(alpha: 0.10),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        border: border,
        enabledBorder: border,
        focusedBorder: border.copyWith(
          borderSide: const BorderSide(color: AppColors.accent),
        ),
        suffixIcon: CompactIconButton(
          icon: SwarGlyph.search,
          iconSize: 20,
          boxSize: 40,
          color: AppColors.accent,
          tooltip: Labels.searchGenre,
          onPressed: _search,
        ),
      ),
    );
  }
}

/// The cards, in rows that are as tall as their tallest card.
class _GenreGrid extends StatelessWidget {
  final List<Genre> genres;

  const _GenreGrid({required this.genres});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth < 420
            ? 2
            : constraints.maxWidth < 640
                ? 3
                : 4;
        final rows = <Widget>[];
        for (var start = 0; start < genres.length; start += columns) {
          final end =
              start + columns < genres.length ? start + columns : genres.length;
          rows.add(Padding(
            padding: EdgeInsets.only(top: start == 0 ? 0 : 10),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = start; i < start + columns; i++) ...[
                    if (i > start) const SizedBox(width: 10),
                    Expanded(
                      child: i < end
                          ? _GenreCard(genre: genres[i])
                          : const SizedBox.shrink(),
                    ),
                  ],
                ],
              ),
            ),
          ));
        }
        return Column(children: rows);
      },
    );
  }
}

class _GenreCard extends StatelessWidget {
  final Genre genre;

  const _GenreCard({required this.genre});

  String get _caption {
    if (genre.isMood) return Words.genreMood;
    if (genre.isAnyLanguage) return Words.genreAnyLanguage;
    for (final language in musicLanguages) {
      if (language.code == genre.language) return language.name;
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    // The same genre is always the same colour.
    final color = HSLColor.fromAHSL(
      1,
      genreHue(genre.id).toDouble(),
      0.34,
      0.22,
    ).toColor();

    return Material(
      color: color,
      borderRadius: BorderRadius.circular(AppShape.panel),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => GenreScreen.openGenre(context, genre),
        child: Container(
          constraints: const BoxConstraints(minHeight: 76),
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
          decoration: BoxDecoration(
            border: Border.all(color: AppColors.hairline),
            borderRadius: BorderRadius.circular(AppShape.panel),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                genre.name,
                style: AppType.body.copyWith(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 8),
              Text(
                _caption,
                style: AppType.caption,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
