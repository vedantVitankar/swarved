import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../content/labels.dart';
import '../../content/words.dart';
import '../../models/note_slot.dart';
import '../../models/playlist.dart';
import '../../models/song_of_the_day.dart';
import '../../models/track.dart';
import '../../services/content_service.dart';
import '../../services/library_service.dart';
import '../../services/playlist_service.dart';
import '../../services/stats_service.dart';
import '../../theme/responsive.dart';
import '../../theme/typography.dart';
import '../../tutorial/tutorial_controller.dart';
import '../../tutorial/tutorial_reveal.dart';
import '../../tutorial/tutorial_step.dart';
import '../../utils/home_tiles.dart';
import '../../utils/recent_folders.dart';
import '../../widgets/page_body.dart';
import '../../widgets/panel/panel_blocks.dart';
import '../../widgets/slot_note_card.dart';
import '../../widgets/slot_text.dart';
import '../../widgets/swar_chips.dart';
import '../folder/folder_screen.dart';
import '../playlist/playlist_screen.dart';
import 'home_daily_mixes.dart';
import 'home_discover_genre.dart';
import 'home_made_for_you.dart';
import 'home_tile_grid.dart';
import 'home_song_of_the_day.dart';
import 'home_update_card.dart';

enum _HomeFilter { all, folders, notes }

/// The note on Home: his own, or the default one.
class _HomeNote extends StatelessWidget {
  const _HomeNote();

  @override
  Widget build(BuildContext context) {
    return const SlotNoteCard(
      slot: NoteSlot.homeNote,
      defaultLabel: Words.noteForYouLabel,
      fallbackNote: Words.noteForYou,
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  _HomeFilter _filter = _HomeFilter.all;

  static const _chipLabels = [
    Labels.chipAll,
    Labels.chipFolders,
    Labels.chipNotes,
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // The greeting depends on the hour, so refresh it when the app returns.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) setState(() {});
  }

  /// The Home grid: Liked songs, her newest playlists and the folders she
  /// played last, six in all.
  Widget _tiles(
    LibraryService library,
    List<Playlist> playlists,
    StatsService stats, {
    required int columns,
  }) {
    final byFolder = library.byFolder;
    final tiles = pickHomeTiles(
      playlists: playlists,
      foldersByRecency: foldersByRecency(
        byFolder,
        stats.entries.map((entry) => entry.trackPath),
      ),
    );
    if (tiles.isEmpty) {
      return Text(Words.homeNoFolders, style: AppType.bodyMuted);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        HomeTileGrid(
          tiles: tiles,
          columns: columns,
          onOpen: (tile) => _open(tile, byFolder),
        ),
        // Liked songs is always there, so say where folders will gather.
        if (byFolder.isEmpty) ...[
          const SizedBox(height: 10),
          Text(Words.homeNoFolders, style: AppType.bodyMuted),
        ],
      ],
    );
  }

  /// A playlist tile opens its page, a folder tile opens the folder.
  void _open(HomeTile tile, Map<String, List<Track>> byFolder) {
    if (tile.kind == HomeTileKind.playlist) {
      PlaylistScreen.open(context, tile.id);
      return;
    }
    final tracks = byFolder[tile.id];
    if (tracks == null) return;
    FolderScreen.open(context, title: tile.id, tracks: tracks);
  }

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryService>();
    final playlists = context.watch<PlaylistService>().playlists;
    final stats = context.watch<StatsService>();

    final showFolders = _filter != _HomeFilter.notes;
    final showNote = _filter != _HomeFilter.folders;

    // During the first-time intro Home starts blank and fills in. With no
    // intro, tutorial is null or off and everything simply shows.
    final tutorial = TutorialScope.maybeOf(context);
    final greetingShown = tutorial == null || tutorial.greetingVisible;
    // His greeting for this hour, and the gold line he gave it, if any.
    final now = DateTime.now();
    final goldLine = context
        .select<ContentService, String?>((c) => c.greetingFor(now)?.gold);

    // A wide window has room for the whole greeting on one line, three
    // folders across, and the song of the day beside the note.
    final windowWidth = MediaQuery.sizeOf(context).width;
    final wide = Responsive.of(windowWidth) == ScreenClass.expanded;
    // Without room for the right-hand section, what it holds comes at the
    // bottom of Home instead.
    final panelBelow = !Responsive.hasRightPanel(windowWidth);
    final pick =
        context.select<ContentService, SongOfTheDay?>((c) => c.songOfTheDay);
    final hasSong = pick?.resolve(library.tracks) != null;

    return PageBody(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // A newer SwarVed, when one is waiting: nothing otherwise. Like the
          // note, it stays out of the first-time intro.
          const TutorialReveal(
            part: TutorialPart.note,
            child: HomeUpdateCard(),
          ),
          // Laid out from the start so the intro can find its place, but
          // not drawn until the typed greeting has glided into it.
          Opacity(
            opacity: greetingShown ? 1 : 0,
            child: Text(
              context.select<ContentService, String>(
                (c) => c.greetingText(now, oneLine: wide),
              ),
              key: tutorial?.greetingKey,
              style: AppType.display,
            ),
          ),
          const SizedBox(height: 4),
          TutorialReveal(
            order: 0,
            // The greeting's own gold line when it has one, else the usual
            // lines for this place.
            child: goldLine != null
                ? Text(goldLine, style: AppType.goldLabel)
                : SlotText(
                    slot: NoteSlot.homeLine,
                    fallback: Words.homeSubline,
                    style: AppType.goldLabel,
                  ),
          ),
          const SizedBox(height: 12),
          TutorialReveal(
            order: 1,
            child: KeyedSubtree(
              key: tutorial?.keyFor(TutorialStep.chips),
              child: SwarChips(
                labels: _chipLabels,
                selected: _filter.index,
                onSelected: (i) =>
                    setState(() => _filter = _HomeFilter.values[i]),
              ),
            ),
          ),
          if (showFolders) ...[
            const SizedBox(height: 12),
            TutorialReveal(
              order: 2,
              child: KeyedSubtree(
                key: tutorial?.keyFor(TutorialStep.folders),
                child: _tiles(
                  library,
                  playlists,
                  stats,
                  columns: wide ? 3 : 2,
                ),
              ),
            ),
          ],
          if (showNote) ...[
            // Brings its own gap above, and nothing when there is no pick.
            // Left out of the tutorial, like the note below it: the two
            // fade in together once the tutorial is over and Home is on
            // screen.
            if (wide && hasSong)
              const Padding(
                padding: EdgeInsets.only(top: 14),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        flex: 3,
                        child: TutorialReveal(
                          part: TutorialPart.note,
                          child: HomeSongOfTheDay(topGap: 0),
                        ),
                      ),
                      SizedBox(width: 14),
                      Expanded(
                        flex: 2,
                        child: TutorialReveal(
                          part: TutorialPart.note,
                          child: _HomeNote(),
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else ...[
              const TutorialReveal(
                part: TutorialPart.note,
                child: HomeSongOfTheDay(),
              ),
              const SizedBox(height: 14),
              const TutorialReveal(
                part: TutorialPart.note,
                child: _HomeNote(),
              ),
            ],
          ],
          // Last on Home, below the note, and like the note it stays out of
          // the first-time intro and fades in once the intro is over. Brings
          // its own gap above, and nothing when he has made none.
          if (showFolders)
            const TutorialReveal(
              part: TutorialPart.note,
              child: HomeMadeForYou(),
            ),
          // Her daily mixes, made from what she likes. Like the row above it
          // stays out of the first-time intro, and shows nothing until there
          // are mixes.
          if (showFolders)
            const TutorialReveal(
              part: TutorialPart.note,
              child: HomeDailyMixes(),
            ),
          // New genres to discover, and a bar to ask for one in her own words.
          // Like the rows above it stays out of the first-time intro, and
          // shows nothing until the genres are there.
          if (showFolders)
            const TutorialReveal(
              part: TutorialPart.note,
              child: HomeDiscoverGenre(),
            ),
          if (showNote && panelBelow)
            const TutorialReveal(
              part: TutorialPart.note,
              child: Padding(
                padding: EdgeInsets.only(top: 14),
                child: PanelBlocks(photoNoteLimit: 3),
              ),
            ),
        ],
      ),
    );
  }
}
