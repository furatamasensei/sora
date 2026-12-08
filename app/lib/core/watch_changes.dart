import 'dart:async';

/// Subscribes to a repository's broadcast [Stream] and invokes [onChange] on each event.
/// Guards against unstubbed test mocks whose getter throws when accessed.
StreamSubscription<void>? watchChanges(Stream<void> Function() stream, void Function() onChange) {
  try {
    return stream().listen((_) => onChange());
  } catch (_) {
    return null;
  }
}
