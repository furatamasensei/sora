// The tools that must run on this device (specs/035-drop-rust, T015): what the server asks for with a `device_call`,
// and the runner behind it. A phone answers with its own tools (features/assistant/phone_tools); a browser tab and,
// for now, a computer offer none.
import '../phone_tools/phone_tools.dart';

/// One device call's answer: the text the model reads, and a photo (camera, screen) when there is one.
typedef DeviceResult = ({String text, String? image});

class DeviceTools {
  const DeviceTools({this.specs = const [], this.runner});

  /// The phone's own tools, offered to the model with every chat request.
  factory DeviceTools.phone(PhoneTools tools) => DeviceTools(
    specs: tools.specs,
    runner: (name, args) async =>
        (text: await tools.run(name, args), image: null),
  );

  /// No device tool: a browser tab, and a computer until its own tools land.
  static const none = DeviceTools();

  /// OpenAI function specs, sent as `device_tools`; at most 24 to stay inside the server's limit.
  final List<Map<String, dynamic>> specs;

  final Future<DeviceResult> Function(String name, Map<String, dynamic> args)?
  runner;

  /// Runs one tool. A failure (a refused permission, a dead channel) becomes the text the model reads, never a crash.
  Future<DeviceResult> run(String name, Map<String, dynamic> args) async {
    final run = runner;
    if (run == null) {
      return (text: 'tool $name does not exist on this device', image: null); // l10n-ignore: tool result read by the model
    }
    try {
      return await run(name, args);
    } catch (e) {
      return (
        text: '$e',
        image: null,
      ); // l10n-ignore: tool result read by the model
    }
  }
}
