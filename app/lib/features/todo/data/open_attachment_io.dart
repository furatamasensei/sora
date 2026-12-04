import 'package:open_filex/open_filex.dart';

/// Whether the system opened [path]; a file with no app for it says false.
Future<bool> openFile(String path, String mime) async => (await OpenFilex.open(path, type: mime)).type == ResultType.done;
