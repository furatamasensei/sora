// What is open in the viewer: one file at a time (specs/012-integration-chat-states). The chat and the panel share
// this, so a file card can reopen the panel after it was closed.
import 'package:flutter_bloc/flutter_bloc.dart';

/// A file the panel can show: a parsed ```file block.
class ViewerFile {
  const ViewerFile({required this.tool, required this.id, required this.name, required this.url, this.tab});

  /// The block's JSON, or null when it lacks the tool, id, name or url the panel needs.
  static ViewerFile? fromJson(Map<String, dynamic> json) {
    final tool = json['tool'], id = json['id'], name = json['name'], url = json['url'];
    if (tool is! String || id is! String || name is! String || url is! String) return null;
    return ViewerFile(tool: tool, id: id, name: name, url: url, tab: json['tab'] as String?);
  }

  final String tool, id, name, url;

  /// The tab to open, when the change was made to one.
  final String? tab;
}

class ViewerCubit extends Cubit<ViewerFile?> {
  ViewerCubit() : super(null);

  void open(ViewerFile file) => emit(file);
  void closeFile() => emit(null);
}
