/// Every word the app says to Swarnima in its own voice lives in this file.
/// Plain interface labels (tabs, chips, buttons) live in labels.dart.
/// Edit freely: the screens only ever read from here.
class Words {
  Words._();

  /// Shown in place of the next song while one of his recordings plays between
  /// songs (the mini player, Now Playing and the lock screen).
  static const voiceBreakTitle = 'A little voice, just for you';
  static const voiceBreakFrom = 'From Ved, with love';
  static const voiceBreakHeading = 'A message for you';

  // The names. Each one has its own moments, so none of them wears out.
  static const swarnima = 'Swarnima';
  static const swara = 'Swara';
  static const precious = 'Precious';
  static const sweetheart = 'Sweetheart';
  static const baby = 'baby';

  /// Greeting at the top of Home, by the hour of the day.
  /// The line breaks after the comma, as in the preview.
  /// Pass a local time (DateTime.now()), not UTC.
  ///
  /// With [oneLine] the break becomes a space, for windows wide enough to
  /// hold the whole greeting on one line.
  static String greeting(DateTime now, {bool oneLine = false}) {
    final hour = now.hour;
    final String text;
    if (hour >= 5 && hour < 12) {
      text = 'Good morning,\n$swarnima';
    } else if (hour >= 12 && hour < 17) {
      text = 'Hey,\n$swara';
    } else if (hour >= 17 && hour < 22) {
      text = 'Good evening,\n$swara';
    } else {
      text = 'Still up,\n$baby?';
    }
    return oneLine ? text.replaceFirst('\n', ' ') : text;
  }

  // The welcome screen, unless he writes his own in assets/welcome/welcome.json
  // (its own file, apart from content.json). The name above the line is
  // always hers.
  static const welcomeLine =
      'I made this for you, every corner of it. Take your time.';
  static const welcomeSignature = '— Ved';

  // The rest of the welcome: the song, why he made it, a few notes, and a
  // short tour. His own words, in welcome.json, take over.
  static const welcomeSongLine = 'Press play, baby.';
  static const welcomeSongText =
      'Close your eyes for a moment. This song is me, holding you from far '
      'away. Keep it playing while you read, and let every note tell you '
      'what you mean to me.';
  static const welcomeStoryTitle = 'Why I made this';
  static const welcomeStory = <String>[
    'We both love music. It is the one thing we always share, even from far away.',
    'So I wanted you to have a place for it, where every song can carry a little of me.',
    'Anything I could not say out loud, I put in here for you to find.',
  ];

  static const welcomeNotesTitle = 'A few things I wanted to say';
  static const welcomeNoteLabel = 'For you, $precious';
  static const welcomeNotes = <String>[
    "I'll always keep choosing you.",
    "You're my home, a place where I can always come to.",
    'Thank you for being the Swarnima you are.',
    'I wish to be so close to you that even our atoms get confused about who they belong to.',
  ];

  // The tour of Home. His own captions, under "tutorial" in
  // assets/welcome/welcome.json, take over.
  static const tutorialSongFolder = 'Our first song';
  static const tutorialFolders = 'Your folders live here. Tap one to open it.';
  static const tutorialFoldersEmpty =
      'Your folders will live here, once you add one. We will do that in a moment.';
  static const tutorialChips =
      'Show everything, only your folders, or only my notes.';
  static const tutorialPlayer =
      'Whatever is playing stays right here. Tap it to open the full player.';
  static const tutorialSearch =
      'Search finds anything. Play it, or save it to keep.';
  static const tutorialLibrary = 'Library is your own songs, folder by folder.';
  static const tutorialAddFolder =
      'Tap here and pick the folder where your songs live, baby. '
      'They never leave this phone.';
  static const tutorialNotNow = 'Not now';
  static const tutorialUs =
      'Us is ours: the logbook, our memories, and the year in songs.';
  static const tutorialDone = 'Start listening';

  static const welcomeTourTitle = 'What is inside';
  static const tourHome =
      'Your folders, a song of the day picked by me, and a note that changes each day.';
  static const tourSearch =
      'Look for anything. Play it at once, and save the ones you love.';
  static const tourLibrary =
      'Your own songs, folder by folder. Add a folder whenever you like.';
  static const tourUs =
      'Our logbook, our memories, and the year we spent in songs.';
  static const tourClosing =
      'Some songs carry a note in my handwriting. Watch for them.';

  // The Library tab, before a music folder is chosen. The app works without
  // one: search and playing from YouTube need nothing on this device.
  static const emptyTitle = 'No archive yet';
  static const emptyBody =
      'Got songs of your own? Point SwarVed at the folder where they live. They stay on this device.';
  static const problemNoPermission =
      'Let SwarVed see your songs, $baby. They never leave this device.';
  static const problemUnreadableFolder =
      "That folder wouldn't open. Let's try another one.";

  /// A folder is chosen, but nothing is in it yet.
  static const libraryFolderEmpty =
      'Nothing in this folder yet. Songs you save will land here.';

  /// Home, while there are no folders to show.
  static const homeNoFolders =
      'Songs you save, and any folder you add in Library, will gather here.';

  // Used whenever he hasn't written a note of his own for these places.
  // His notes, from content.json, take over from these.
  static const homeSubline = 'Thinking of you, as always';
  static const noteForYouLabel = 'A note for you, $precious';
  static const noteForYou = 'I’ll always keep choosing you.';
  static const dedicationLabel = 'For you, $sweetheart';

  // The gold labels above his notes in each place.
  static const usNoteLabel = 'Just us, $baby';
  static const libraryNoteLabel = 'On your shelf, $precious';
  static const folderNoteLabel = 'About this one, $precious';

  static const noPlaysYet = 'Nothing yet. Play me something, $baby.';

  /// The small gold line on the song of the day, unless he writes his own.
  static const songOfTheDayLabel = 'Song of the day, $sweetheart';

  /// The playlist every listener has, and the heart fills it.
  static const likedSongs = 'Liked songs';

  // The heart and the playlist popup. His own lines can replace these later.
  static const likedAdded = 'Kept in Liked songs.';
  static const likedRemoved = 'Taken out of Liked songs.';
  static const playlistsSaved = 'Saved to your playlists.';
  static const playlistSavedToLibrary = 'Saved to your library.';
  static const playlistAlreadySaved = 'Already in your library.';
  static const downloadsCleared =
      'Deleted. They will come back when you open them.';

  // A playlist's page and the Playlists view in the Library.
  static const playlistEmpty =
      'Nothing here yet. Tap the heart on any song to add it.';
  static const playlistReorderHint = 'Hold a song to move it.';
  static const playlistGone = 'This playlist is gone.';
  static const songNotOnDevice = "That song isn't on this device.";
  static const playlistsHint =
      'Make one with New playlist, or from the heart on any song.';
  static String playlistDeleted(String playlist) => 'Deleted $playlist.';

  // Importing a YouTube playlist.
  static const importReading = 'Reading the playlist...';
  static String importSongs(int count) =>
      count == 1 ? 'Import 1 song' : 'Import $count songs';
  static String importCount(int count) =>
      count == 1 ? '1 song' : '$count songs';
  static String importSkipped(int count) => count == 1
      ? "1 song wasn't available and was left out."
      : "$count songs weren't available and were left out.";
  static const importTruncated =
      'The playlist is longer, so only the first songs come.';
  static const importBadLink =
      "That doesn't look like a YouTube playlist link.";
  static const importMix =
      "YouTube's automatic Mix playlists can't be imported. "
      'Try a playlist that someone saved.';
  static const importPrivate =
      'Liked music and Watch later are private to a YouTube account. '
      'Put the songs in a playlist and share it first.';
  static const importUnavailable =
      "That playlist is private, empty or not there. "
      'Public and unlisted playlists can be imported.';
  static const importUnreachable =
      "Couldn't reach the server. Try again in a moment.";
  static const importUnauthorized = "The server didn't accept the app's key.";
  static const importFailed = 'Something went wrong reading that playlist.';

  // Discover new genre. The first two can be replaced from the admin site.
  static const genreHeading = 'Discover new genre';
  static const genreSearchHint = 'What is your heart craving tonight?';
  static const genreFinding = 'Finding songs...';
  static const genreEmpty = 'Nothing came up for that. Try other words.';
  static const genreBadQuery = 'Try a few more words.';
  static const genreGone = "That genre isn't there any more.";
  static const genreAnyLanguage = 'Every language';
  static const genreMood = 'Mood';

  // Settings.
  static const settingsHint = 'Languages for new music, and your taste';
  static const musicLanguagesHelp =
      'The genres and mixes you discover come in these languages.';
  static const keepOneLanguage = 'Keep at least one language on.';

  // Daily mixes.
  static const mixesMaking = 'Making your mixes...';
  static const mixGone = "That mix isn't here any more. Today's are on Home.";
  static String mixSaved(String playlist) => 'Saved as $playlist.';

  // Suggested songs under a playlist.
  static const suggestedHeader = 'Suggested songs';
  static const suggestedFinding = 'Finding songs like these...';
  static const suggestedSource = 'Suggested songs';
  static String suggestionAdded(String playlist) => 'Added to $playlist.';

  // Autoplay and radio.
  static const autoplaySource = 'Autoplay';
  static const autoplayStarting = 'Autoplay is starting';
  static const autoplayFailed = "Couldn't start autoplay.";
  static String radioSource(String song) => '$song radio';
  static const radioNone = 'No songs like this one were found.';
  static const radioFailed = "Couldn't start the radio. Try again in a moment.";

  // The song menu.
  static const addedToQueue = 'Added to the queue.';
  static const songBlocked = "Got it. This song won't be picked for you again.";
  static const songAllowed = 'This song can be picked for you again.';

  // The Your taste page.
  static const tasteHint = 'What the app thinks you like, and what to leave out';
  static const tasteHelp =
      'This is what your mixes, autoplay and radio are made from. Block an '
      "artist or a song and it won't be picked for you again.";
  static const tasteEmpty = 'Listen for a while and this fills up.';
  static const tasteNothingBlocked = 'Nothing blocked.';
  static const tasteNothingSkipped = 'No song you keep skipping.';
  static const topSongsSource = 'Your top songs';
  static String songCountOf(int count) =>
      count == 1 ? '1 song you like' : '$count songs you like';
  static const artistBlocked =
      "Got it. Songs by this artist won't be picked for you again.";
  static const artistAllowed = 'This artist can be picked for you again.';
  static const skipsForgotten = 'This song can come back into your mixes.';

  // Importing a Spotify playlist.
  static String spotifyMatching(int done, int total) =>
      'Finding songs... $done of $total';
  static String spotifyFound(int found, int total) =>
      'Found $found of $total songs';
  static const spotifyNotFound = "These weren't found and are left out:";
  static String spotifyMore(int count) => 'and $count more';
  static const spotifyTruncated =
      'Spotify only shares the first 100 songs of a playlist.';
  static const spotifyBadLink =
      "That doesn't look like a Spotify playlist link.";
  static const spotifyShortLink =
      'That is a short Spotify link. Open the playlist, choose Share, '
      'then Copy link, and paste that one.';
  static const spotifyUnavailable =
      'That playlist is private, empty or not there. '
      'Public playlists can be imported.';
  static const spotifyNothingFound =
      'None of those songs could be found on YouTube Music.';
  static String songTakenOut(String playlist) => 'Taken out of $playlist.';

  // Search.
  static const searchTitle = 'What shall we hear?';
  static const searchSubline =
      'Your own songs first, then the whole wide world.';
  static const searchIdle =
      'A song, an artist, anything at all. SwarVed looks here first, then out in the world.';
  static const searchRecentHeader = 'Recent searches';
  static const searchLocalHeader = 'Already yours';
  static const searchYoutubeHeader = 'Out in the world';
  static const searching = 'Looking for it…';
  static String searchNothingFor(String query) =>
      'Nothing found for “$query”. Try another spelling, or the artist’s name.';
  static const searchAllOwned =
      'Everything we found is already in your library.';
  static const searchNoToken =
      'Add your server token in Us to search beyond this device.';
  static const searchBadToken =
      'The server didn’t accept your token. You can check it in Us.';
  static const searchUnreachable =
      'Couldn’t reach the server just now. Your own songs are still right here.';
  static const searchUnexpected = 'Something went sideways with that search.';

  // Memory lane.
  static const memoryLaneTitle = 'Memory lane';
  static const memoryLaneBlurb =
      'Where we have been, in the order it happened.';
  static String memoryCount(int n) => n == 1 ? '1 memory' : '$n memories';

  // The recap.
  static const recapTitle = 'Our year in songs, $swarnima';
  static const recapBlurb = 'Something I saved up for you.';
  static const recapClosing = "I'd choose every one of these days again.";
  static const recapTopSong = 'The song you kept choosing';
  static const recapTopArtist = 'The voice you kept coming back to';
  static const recapTotal = 'Time with the music';
  static const recapBusiestDay = 'Your fullest day';
  static const recapLateNight = 'Your late-night song';
  static String recapPlays(int n) => n == 1 ? 'played once' : 'played $n times';

  static const usSubline = 'This corner is just for the two of us.';

  // When a newer SwarVed is waiting for her on Home.
  static const updateTitle = 'Something new for us';
  static String updateBody(String version) =>
      'I added a little something to SwarVed (version $version). It only '
      'takes a moment, and then it opens again by itself.';
  static const updateGetting = 'Getting it ready...';
  static const updateOpening = 'Opening it now...';
  static const updateFailed =
      'That did not work this time. Try again in a moment?';

  // The right-hand section of Home.
  static const pinnedDefaultLabel = 'Pinned for you';
  static const countdownDefaultLabel = 'Until I see you';
  static const countdownToday = 'Today';
  static String countdownUnit(int days) => days == 1 ? 'day' : 'days';
  static const lettersTitle = 'Open when...';
  static const letterNew = 'New';
  static String letterOpensOn(String day) => 'Opens on $day';
  static const letterPlayVoice = 'Hear me say it';
  static const letterVoiceMissing =
      'The recording is not here yet. Try again in a moment.';
  static const letterVoiceFailed =
      'That recording would not play. Try again in a moment.';
  static const letterClose = 'Close';
  static const photoNotesTitle = 'Photo notes';
  static const photoNotesEmpty =
      'The pictures I keep for you will gather here.';
  static const onThisDayLabel = 'On this day';
  static String onThisDayWhen(int yearsAgo) =>
      yearsAgo == 1 ? 'A year ago today' : '$yearsAgo years ago today';
  static String onThisDaySong(String title, String artist) =>
      artist.isEmpty ? 'You played $title.' : 'You played $title, $artist.';
}
