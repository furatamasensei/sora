/// What Sora's settings need from the session: it is every provider's key (the server holds the real ones).
String sessionEnv(String token) => ['OPENROUTER', 'GROQ', 'OPENCODE', 'TAVILY'].map((p) => '${p}_API_KEY=$token').join('\n');
