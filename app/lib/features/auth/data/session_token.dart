import '../../../core/config.dart';

/// What Sora's settings need from the session: it is every provider's key (the server holds the real ones), and the
/// one model every plan runs on.
String sessionEnv(String token) =>
    [
      for (final p in ['OPENROUTER', 'GROQ', 'OPENCODE', 'TAVILY']) '${p}_API_KEY=$token',
      'OPENROUTER_MODEL=$soraModel',
    ].join('\n');