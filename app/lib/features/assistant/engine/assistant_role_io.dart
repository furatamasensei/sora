import 'assist_bridge.dart';

/// Whether Sora is the phone's default assistant (the settings row).
Future<bool> isDefaultAssistant() => AssistBridge.isAssistant();

/// The system page where the user picks the default assistant.
Future<void> openAssistantSettings() => AssistBridge.openSettings();
