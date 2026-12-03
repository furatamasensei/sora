// Whether Sora is the phone's default assistant: a phone can be, a browser cannot (see assistant_role_io.dart).
export 'assistant_role_io.dart' if (dart.library.js_interop) 'assistant_role_web.dart';
