import 'package:in_app_update/in_app_update.dart';

import 'app_updater.dart';

/// Google Play's in-app updates, immediate flow.
class PlayUpdater implements AppUpdater {
  const PlayUpdater();

  @override
  Future<bool> available() async {
    final info = await InAppUpdate.checkForUpdate();
    // an update accepted before the app was closed is resumed, as Play requires
    return info.updateAvailability == UpdateAvailability.developerTriggeredUpdateInProgress ||
        (info.updateAvailability == UpdateAvailability.updateAvailable && info.immediateUpdateAllowed);
  }

  @override
  Future<bool> update() async {
    try {
      return await InAppUpdate.performImmediateUpdate() == AppUpdateResult.success;
    } catch (_) {
      return false;
    }
  }
}
