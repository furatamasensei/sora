/// Where a newer version of the app comes from (Play on Android).
abstract interface class AppUpdater {
  /// A newer version can be installed now; throws when the store can't be asked.
  Future<bool> available();

  /// Runs the store's full-screen update; false when it was denied or failed.
  Future<bool> update();
}
