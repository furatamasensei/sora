/// One fact Sora remembers about the owner: the id the server keeps it by, its words, and when it was first said.
class MemoryFact {
  const MemoryFact({required this.id, required this.text, required this.created});

  final String id;
  final String text;
  final int created;

  factory MemoryFact.fromJson(String id, Object? json) {
    final m = json is Map ? json : const {};
    return MemoryFact(id: id, text: '${m['text'] ?? ''}', created: m['created'] is int ? m['created'] as int : 0);
  }

  Map<String, Object?> toJson() => {'text': text, 'created': created};
}
