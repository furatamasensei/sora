// Opening a file the task carries: the system's viewer on a phone or a computer, nothing in a browser.
export 'open_attachment_io.dart' if (dart.library.js_interop) 'open_attachment_web.dart' show openFile;
