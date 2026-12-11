# Still

Still pairs an offline focus timer with a private portrait timelapse. Open either camera to frame a shot, or choose **Timer only**. The app saves focus time locally and makes a copy of the clip only when you use a system save or share action.

## Toolchain

Install **Flutter 3.50.x stable** (Dart 3.14.x). The app supports Android 10+ and iPhone on iOS 15+. Android builds use JDK 17, Android SDK 36, Build Tools 36.0.0, NDK 28.2.13676358, AGP 9.3.1, Gradle 9.5.0, and Kotlin 2.4.20. The Flutter CLI installs the Gradle wrapper files when it first builds. For iOS, use macOS with Xcode 26.x and the iOS platform installed. Flutter uses Swift Package Manager by default. Use CocoaPods 1.16.2 if Flutter resolves a plugin through its CocoaPods fallback. [Flutter SDK archive](https://docs.flutter.dev/install/archive) · [Android build tool requirements](https://docs.flutter.dev/release/breaking-changes/android-build-tool-minimum-versions) · [iOS setup](https://docs.flutter.dev/platform-integration/ios/setup) · [Swift Package Manager](https://docs.flutter.dev/packages-and-plugins/swift-package-manager/for-app-developers)

### Android

Install the Android CLI with `winget install --id Google.AndroidCLI`, then open a new PowerShell window. You can also install the same SDK packages through Android Studio's SDK Manager. Include Command-line Tools because Flutter uses them to check SDK licenses. [Android CLI installation](https://developer.android.com/tools/agents/android-cli/download) · [Android SDK package commands](https://developer.android.com/tools/agents/android-cli/commands/sdk_install) · [Flutter Android setup](https://docs.flutter.dev/platform-integration/android/setup)

Run these commands from the repository root. Replace the bracketed values with your JDK location and the ID printed by `flutter devices`. Enable USB debugging on the phone before running the app on it.

```powershell
$stillAndroidSdk = Join-Path $env:LOCALAPPDATA "Android\Sdk"
New-Item -ItemType Directory -Force -Path $stillAndroidSdk | Out-Null
android "--sdk=$stillAndroidSdk" sdk install platform-tools platforms/android-36 build-tools/36.0.0 ndk/28.2.13676358 cmdline-tools/latest
flutter config --android-sdk "$stillAndroidSdk"
flutter config --jdk-dir "<JDK_17_DIR>"
flutter doctor --android-licenses
flutter precache --android
flutter doctor -v
flutter pub get
flutter devices
flutter run -d "<ANDROID_DEVICE_ID>"
flutter build apk --debug
flutter build apk --release
```

The release APK uses the local debug signing key for sideloading. Set your own signing configuration for distribution.

### iOS

Connect and trust the iPhone, enable Developer Mode, then run these commands on the Mac.

```sh
sudo xcode-select --switch /Applications/Xcode.app/Contents/Developer
sudo xcodebuild -runFirstLaunch
xcodebuild -downloadPlatform iOS
flutter doctor -v
flutter pub get
flutter build ios --simulator --debug
flutter build ios --release --no-codesign
open ios/Runner.xcworkspace
```

In Xcode, select **Runner → Signing & Capabilities**, enable automatic signing, and select your team. If the bundle identifier is unavailable to your team, replace `com.stillwork.app` with an identifier you control. Select the iPhone and run from Xcode or use Flutter from the repository root.

```sh
flutter devices
flutter run -d "<IOS_DEVICE_ID>"
```

## Checks

```sh
dart format lib test integration_test
flutter analyze --no-fatal-infos
flutter test
flutter test integration_test/native_export_test.dart -d "<DEVICE_ID>"
```

The device test exports 60 numbered frames, checks playback dimensions and duration, and exercises one-frame export. It leaves `stillwork-verification.mp4` in the app's support directory. On a debug Android build, copy it out with the following command in a macOS/Linux shell or Windows Command Prompt.

```sh
adb exec-out run-as com.stillwork.app cat files/stillwork-verification.mp4 > stillwork-verification.mp4
```

On iOS, use **Xcode → Window → Devices and Simulators**, select the installed app, and choose **Download Container** from the app's action menu. Copy `AppData/Library/Application Support/stillwork-verification.mp4` out of the downloaded container. With Python 3 and FFmpeg 6+ on PATH, verify the video stream, order, orientation, dimensions, and duration.

```sh
python3 tool/verify_export.py stillwork-verification.mp4
```

### Physical-device smoke test

1. Deny camera permission and complete a tagged timer-only session. Verify the duration, restart the app, and open the session in History.
2. Grant camera access and run the debug **60-second camera test** with the rear lens. Use an upright sheet with asymmetric text or markers. Verify ordered, upright playback matching the preview and roughly 2.4 seconds if all 60 captures complete. Repeat with the front lens and check that the clip matches the preview's left-right mirroring. Test **Save to Photos/Gallery** and **Share**.
3. During a camera session, dim and restore the screen, pause and resume, then switch away or lock the phone. Return and confirm the timer is paused. Tap Finish near a capture boundary and check that one session appears. In a 25-minute countdown, expect about 10 seconds if all 250 frames arrive. In Pomodoro, verify the 5-minute break stops capture and adds zero focus time.
4. Terminate the app during an active session and reopen its paused draft. Terminate again while a longer clip is exporting. Reopen it and use **Retry export** if the final clip is still pending. Verify one history entry. Delete a completed session and verify the focus total updates. In a release APK or iOS release build, verify the camera test preset is absent.

## Capture and storage

Countdown capture uses elapsed focus time and evenly spaced slots, capped at 250 frames with a minimum one-second interval. The 25-minute default schedules a frame at the start and every six seconds after that. For Stopwatch and Pomodoro, the app starts with a six-second grid. It doubles the spacing of the retained grid as the session grows, keeping the first and most recent successful frames and at most 250 normalized JPEGs per draft. Slow captures skip elapsed slots. Empty sessions save their focus time. A sole frame is held for two video frames (80 ms).

Frames and clips use a center crop at 480 × 640. The app exports silent H.264 MP4 at 25 fps with AVFoundation on iOS and MediaCodec/MediaMuxer on Android. Draft time is checkpointed about once per active second and immediately on pause. The final MP4 path acts as the export commit marker. Private files are excluded from system backup. Weekly minutes use a Monday start and each session's local start date. A streak counts consecutive dates with positive saved focus time, ending today or yesterday. [AVFoundation pixel-buffer encoding](https://developer.apple.com/documentation/avfoundation/avassetwriterinputpixelbufferadaptor) · [Android MediaCodec](https://developer.android.com/reference/android/media/MediaCodec) · [Android MediaMuxer](https://developer.android.com/reference/android/media/MediaMuxer)
