// One Gemini Live client for phone, computer and browser (specs/035-drop-rust T025): the io build runs it on
// web_socket_channel + the device's mic and speaker; a browser tab keeps its own audio (live_web.dart).
export 'live_client_web.dart' if (dart.library.io) 'live_client_io.dart';
