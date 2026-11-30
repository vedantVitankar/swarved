import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What the player tells the screen about autoplay, so a pop-up can say so.
enum AutoplayNotice {
  /// The queue ended (or Next was pressed on its last song) and songs like
  /// hers are being looked for.
  starting,

  /// None could be found.
  failed,
}

/// Where the autoplay switch is kept.
abstract interface class AutoplayStore {
  /// The saved choice, or null when she never made one.
  Future<bool?> read();
  Future<void> write(bool enabled);
}

class SharedPrefsAutoplayStore implements AutoplayStore {
  static const _key = 'autoplay_v1';

  @override
  Future<bool?> read() async =>
      (await SharedPreferences.getInstance()).getBool(_key);

  @override
  Future<void> write(bool enabled) async {
    await (await SharedPreferences.getInstance()).setBool(_key, enabled);
  }
}

/// Whether, when her songs run out, the player keeps going with songs like
/// them. On until she turns it off.
class AutoplayService extends ChangeNotifier {
  AutoplayService({required AutoplayStore store}) : _store = store;

  final AutoplayStore _store;
  bool _enabled = true;
  bool _disposed = false;

  bool get enabled => _enabled;

  /// Reads the saved choice. Never throws: a store that can't be read leaves
  /// autoplay on.
  Future<void> load() async {
    try {
      final saved = await _store.read();
      if (saved != null && saved != _enabled) {
        _enabled = saved;
        if (!_disposed) notifyListeners();
      }
    } catch (error) {
      debugPrint('Autoplay setting could not be read: $error');
    }
  }

  Future<void> setEnabled(bool value) async {
    if (value == _enabled) return;
    _enabled = value;
    if (!_disposed) notifyListeners();
    try {
      await _store.write(value);
    } catch (error) {
      debugPrint('Autoplay setting could not be saved: $error');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
