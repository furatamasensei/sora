/// One thing the phone lends Sora: an OpenAI function spec (sent to the brain on connect) and its
/// implementation. Results are short text the model turns into a spoken answer; a failure throws its reason.
abstract class PhoneTool {
  const PhoneTool();
  String get name;
  String get description;
  Map<String, dynamic> get properties;
  List<String> get required => const [];

  /// Run by name (by core) but never offered to the model.
  bool get hidden => false;

  /// Capability keys (research.md R3) asked for before [run]; none means no permission needed.
  List<String> get permissions => const [];

  Future<String> run(ToolArgs args);

  Map<String, dynamic> get spec => {
    'type': 'function',
    'function': {
      'name': name,
      'description': '$description (on the phone)', // l10n-ignore: tool spec sent to the model
      'parameters': {'type': 'object', 'properties': properties, 'required': required},
    },
  };
}

/// A string parameter's schema.
Map<String, dynamic> stringParam(String d) => {'type': 'string', 'description': d};

/// The model's arguments for one call.
extension type ToolArgs(Map<String, dynamic> raw) {
  /// A text argument, trimmed ('' when absent).
  String text(String k) => (raw[k] ?? '').toString().trim();
  Object? operator [](String k) => raw[k];
}
