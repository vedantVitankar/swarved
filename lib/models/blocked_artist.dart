/// An artist she asked never to be picked for her. Every song they are
/// credited on is left out, like a blocked song. The name is kept to show
/// the list and undo it; [key] (see `artistKey`) is what songs are matched
/// by.
class BlockedArtist {
  const BlockedArtist({
    required this.key,
    required this.name,
    required this.at,
  });

  final String key;
  final String name;
  final DateTime at;

  Map<String, Object?> toJson() => {
    'key': key,
    'name': name,
    'at': at.toUtc().toIso8601String(),
  };

  /// Null when the entry can't be understood, so one bad entry never spoils
  /// the rest.
  static BlockedArtist? tryParse(Object? json) {
    if (json is! Map) return null;
    final key = json['key'];
    final name = json['name'];
    final at = json['at'];
    if (key is! String || key.isEmpty || name is! String || at is! String) {
      return null;
    }
    final time = DateTime.tryParse(at);
    if (time == null) return null;
    return BlockedArtist(key: key, name: name, at: time);
  }
}
