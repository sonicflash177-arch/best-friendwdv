# Self Discipline Friend — Android project sources

This bundle contains the supplied Flutter app source, dependencies, and Android manifest.

## Build an APK

1. Install Flutter (stable) and Android Studio / Android SDK.
2. Open a terminal in this folder.
3. Generate the standard Android project files:
   ```bash
   flutter create --platforms=android .
   ```
   If Flutter asks to overwrite `lib/main.dart` or `pubspec.yaml`, keep the supplied files.
4. Ensure the supplied manifest is at:
   `android/app/src/main/AndroidManifest.xml`
   (restore it there after `flutter create` if the command replaces it).
5. Fetch dependencies:
   ```bash
   flutter pub get
   ```
6. Build the release APK, supplying your own Gemini API key:
   ```bash
   flutter build apk --release --dart-define=GEMINI_API_KEY=YOUR_GEMINI_API_KEY
   ```
7. APK output:
   `build/app/outputs/flutter-apk/app-release.apk`

## Important

- No Gemini API key was included. Photo validation will not work until you provide a valid key.
- Keep the API key private; do not publish it in a public repository or share the APK containing a personal key.
- Android app blocking requires the user to grant the requested Usage Access, overlay, and notification permissions on the device.
- App blocking behavior depends on Android version, manufacturer restrictions, and the `zo_app_blocker` plugin. Test on the target phone.
- This source bundle is not itself an APK. The build requires Flutter and Android SDK tooling.


## Build online with GitHub Actions (no Flutter installation on your computer)

1. Create a GitHub repository and upload the contents of this project folder.
2. In the repository, open **Actions**.
3. Select **Build Android APK** and press **Run workflow**.
4. When the workflow finishes, open its run and download the artifact named
   `self-discipline-friend-apk`.
5. Extract the artifact to get `app-release.apk`.

Optional: add a GitHub Actions repository secret named `GEMINI_API_KEY` with
your Gemini API key before running the workflow. Without it, the APK can still
build, but Gemini image verification will show that an API key is required.
