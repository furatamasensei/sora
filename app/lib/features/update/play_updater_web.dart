import 'app_updater.dart';

/// A browser has no store check to run: the page is always the version the server served.
class PlayUpdater implements AppUpdater {
  const PlayUpdater();

  @override
  Future<bool> available() async => false;

  @override
  Future<bool> update() async => false;
}
