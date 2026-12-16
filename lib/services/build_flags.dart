/// True for builds for F-Droid (or another store that signs and updates the app):
/// `--dart-define=FDROID_BUILD=true`. The store handles updates, so the in-app
/// updater is off and the APK install permission is not declared.
const bool kFdroidBuild = bool.fromEnvironment('FDROID_BUILD');
