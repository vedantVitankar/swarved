import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/music_language.dart';

/// Where her settings are kept between runs.
abstract interface class SettingsStore {
  /// The saved language codes, or null when she never chose.
  Future<List<String>?> readLanguages();
  Future<void> writeLanguages(List<String> codes);
}

class SharedPrefsSettingsStore implements SettingsStore {
  static const _languagesKey = 'music_languages_v1';

  @override
  Future<List<String>?> readLanguages() async =>
      (await SharedPreferences.getInstance()).getStringList(_languagesKey);

  @override
  Future<void> writeLanguages(List<String> codes) async {
    await (await SharedPreferences.getInstance())
        .setStringList(_languagesKey, codes);
  }
}

/// Her settings. For now: the languages new music comes in. Hindi and
/// English until she changes them, and always at least one.
class SettingsService extends ChangeNotifier {
  SettingsService({required SettingsStore store}) : _store = store;

  final SettingsStore _store;
  Set<String> _languages = {...defaultMusicLanguages};
  bool _disposed = false;

  /// The codes of the languages that are on, in the order they are listed.
  List<String> get languages => [
        for (final language in musicLanguages)
          if (_languages.contains(language.code)) language.code,
      ];

  bool isOn(String code) => _languages.contains(code);

  /// Reads what she chose before. Never throws: anything unreadable, or
  /// naming languages that no longer exist, falls back to the usual ones.
  Future<void> load() async {
    try {
      final saved = await _store.readLanguages();
      if (saved == null) return;
      final known = {for (final language in musicLanguages) language.code};
      final kept = {
        for (final code in saved)
          if (known.contains(code)) code,
      };
      if (kept.isEmpty || setEquals(kept, _languages)) return;
      _languages = kept;
      if (!_disposed) notifyListeners();
    } catch (error) {
      debugPrint('Settings could not be read: $error');
    }
  }

  /// Turns [code] on or off. Answers false when nothing changed: an unknown
  /// language, or the last one that is on (there is always at least one).
  Future<bool> setLanguage(String code, bool on) async {
    if (!musicLanguages.any((language) => language.code == code)) return false;
    if (on == _languages.contains(code)) return false;
    if (!on && _languages.length == 1) return false;

    _languages = on ? {..._languages, code} : ({..._languages}..remove(code));
    if (!_disposed) notifyListeners();
    try {
      await _store.writeLanguages(languages);
    } catch (error) {
      debugPrint('Settings could not be saved: $error');
    }
    return true;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
