/// A language she can choose to hear new music in.
class MusicLanguage {
  const MusicLanguage(this.code, this.name);

  /// A short code, like "hi". Kept in her saved choice.
  final String code;

  /// The name shown on its chip.
  final String name;
}

/// The languages she can choose from, in the order they are shown. Hindi and
/// English come first and are on until she changes them.
const List<MusicLanguage> musicLanguages = [
  MusicLanguage('hi', 'Hindi'),
  MusicLanguage('en', 'English'),
  MusicLanguage('pa', 'Punjabi'),
  MusicLanguage('ta', 'Tamil'),
  MusicLanguage('te', 'Telugu'),
  MusicLanguage('bn', 'Bengali'),
  MusicLanguage('mr', 'Marathi'),
  MusicLanguage('gu', 'Gujarati'),
  MusicLanguage('kn', 'Kannada'),
  MusicLanguage('ml', 'Malayalam'),
  MusicLanguage('ur', 'Urdu'),
  MusicLanguage('es', 'Spanish'),
  MusicLanguage('fr', 'French'),
  MusicLanguage('pt', 'Portuguese'),
  MusicLanguage('ko', 'Korean'),
  MusicLanguage('ja', 'Japanese'),
  MusicLanguage('ar', 'Arabic'),
];

/// What is on before she ever chooses.
const List<String> defaultMusicLanguages = ['hi', 'en'];
