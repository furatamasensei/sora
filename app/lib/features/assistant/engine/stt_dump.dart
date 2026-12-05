// Debug builds: the last clips sent to speech-to-text, kept in the app's cache so a wrong transcript can be pulled
// (`adb exec-out run-as org.atomiklabs.sora cat cache/stt-<n>.wav`) and replayed against other models.
export 'stt_dump_stub.dart' if (dart.library.io) 'stt_dump_io.dart';
