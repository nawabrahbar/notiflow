/// An explicitly configured VIP identity shared by Rules-managed app profiles.
class GlobalVip {
  final String id;
  final String name;
  final List<String> aliases;
  final bool enabled;

  const GlobalVip({
    required this.id,
    required this.name,
    this.aliases = const [],
    this.enabled = true,
  });

  bool matchesConfiguredName(String candidate) {
    final normalized = candidate.trim().toLowerCase();
    return normalized.isNotEmpty &&
        [
          name,
          ...aliases,
        ].any((value) => value.trim().toLowerCase() == normalized);
  }

  bool matchesSender(String title, String conversationTitle, String subText) {
    if (!enabled) return false;
    return [title, conversationTitle, subText].any(matchesConfiguredName);
  }

  GlobalVip copyWith({
    String? id,
    String? name,
    List<String>? aliases,
    bool? enabled,
  }) => GlobalVip(
    id: id ?? this.id,
    name: name ?? this.name,
    aliases: aliases ?? this.aliases,
    enabled: enabled ?? this.enabled,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'aliases': aliases,
    'enabled': enabled,
  };

  factory GlobalVip.fromJson(Map<String, dynamic> json) => GlobalVip(
    id: json['id'] as String,
    name: json['name'] as String,
    aliases: List<String>.unmodifiable(
      (json['aliases'] as List? ?? const []).cast<String>(),
    ),
    enabled: json['enabled'] as bool? ?? true,
  );
}

/// Returns existing VIP entries (excluding [excludingId]) that share at least
/// one normalized (trimmed, case-insensitive) name or alias with [name] or
/// [aliases].
List<GlobalVip> findOverlappingVips({
  required Iterable<GlobalVip> existing,
  required String name,
  Iterable<String> aliases = const [],
  String? excludingId,
}) {
  final candidates = <String>{
    for (final raw in [name, ...aliases])
      if (raw.trim().isNotEmpty) raw.trim().toLowerCase(),
  };
  if (candidates.isEmpty) return const [];
  return existing
      .where(
        (vip) =>
            vip.id != excludingId && candidates.any(vip.matchesConfiguredName),
      )
      .toList(growable: false);
}
