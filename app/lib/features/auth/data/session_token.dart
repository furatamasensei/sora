import '../../../core/model_choice.dart';

/// What Sora's settings need from the session: it is every provider's key (the server holds the real ones), and the
/// model the plan's owner picked (the server refuses one the plan does not pay for). The hub reads its config at
/// start, so a new pick applies from the next start.
String sessionEnv(String token) =>
    [
      for (final p in ['OPENROUTER', 'GROQ', 'OPENCODE', 'TAVILY']) '${p}_API_KEY=$token',
      'OPENROUTER_MODEL=${modelChoice.value}',
    ].join('\n');