Build a complete Flutter app for iOS and Android called Stillwork. This is a working title. The app turns a focus session into a short timelapse and keeps a private history of the user’s work. Create an original visual design, branding, and copy.

Work directly in the repository. If it is empty, initialize a Flutter project with iOS and Android targets. If it already contains a Flutter app, inspect it and build on it. Implement the app, run the checks available in this environment, fix recoverable issues, and leave the project ready for me to run on a phone. Make routine implementation decisions yourself.

Build in this order.

1. Prove the camera-to-video pipeline.

Start with a camera preview, Start and Finish controls, periodic still capture, and export to a real, playable, silent H.264 MP4. Implement this on both platforms before polishing the UI.

Use Flutter and Dart for the UI, timer, session state, capture scheduling, and history. Start with Flutter’s camera plugin. Use a single Dart export interface. On iOS, implement export using Swift and AVFoundation. On Android, use Kotlin and Media3 Transformer or the platform encoder if it is a better fit. Check current official API documentation and use compatible stable dependencies. Pass ordered file paths to the native exporter. Decode frames incrementally so a long session does not put every image in memory at once.

Add a debug-only 60-second test preset that captures one frame per second. At 25 fps, 60 captured frames should produce about 2.4 seconds of playable video. Keep this preset out of release builds.

2. Build the focus session.

Support three modes: an open-ended stopwatch, a configurable countdown with a 25-minute default, and Pomodoro with 25-minute focus periods and 5-minute breaks. Capture during active focus time. Let the user switch between front and rear cameras before starting, or choose a timer-only session. Ask for camera access when needed. If permission is denied, keep timer-only mode usable.

For a planned 25-minute session, target 250 evenly spaced frames, one every six seconds, for a ten-second clip at 25 fps. For open-ended sessions, use a documented sampling strategy that keeps temporary storage bounded while preserving coverage of the beginning, middle, and end. Short sessions may produce shorter clips. Handle zero-frame and one-frame sessions gracefully.

Use elapsed active time as the source of truth. On pause, app switching, or screen lock, stop capture and pause the focus clock. Returning to the app should show Resume. During an active session, keep the screen awake and offer a dimmed view with a clear way to restore brightness. Do not capture during breaks. Prevent overlapping captures and handle the case where Finish is tapped while a capture is still in flight.

3. Make the full user flow work.

Home: choose a mode, optionally enter a tag such as “Algorithms,” frame the shot, and start.

Recording: show elapsed or remaining time, recording status, Pause, and Finish. Keep the controls legible when the phone is propped up across a desk.

Session summary: show focus duration, tag, and the actual exported video with playback. Provide Save to Photos/Gallery and Share actions using the system interfaces. Show export progress or an honest busy state. If export fails, preserve the source frames and offer Retry. A timer-only session should have a useful summary of its own.

History and stats: persist sessions locally across restarts. Show a chronological history with thumbnails, tags, and durations. Let the user replay and delete a session. Show weekly focus minutes and a current streak, calculated from saved sessions using local calendar dates. Deleting a session should update the stats.

Use app-private storage by default. Recover interrupted sessions as paused drafts and interrupted exports as retryable exports. Clean up temporary frames after successful export or explicit deletion. Avoid duplicate history entries and duplicate exports on retry. The app should work offline.

4. Give it a coherent design.

Use a quiet, camera-first interface with a charcoal recording screen, warm neutral surfaces for history, one restrained accent color, and large readable timer digits. Use accessible contrast and labeled controls. Handle empty, loading, permission-denied, and export-failed states. Use real session data throughout the production UI.

5. Verify and hand off.

Run formatting, static analysis, relevant automated tests, and every platform build the environment supports. Write focused tests for pause/resume timing, frame sampling, and recovery or export retry. Where tooling permits, run an export test with numbered or visibly different input frames and verify the resulting MP4’s duration, dimensions, and frame order. Check portrait orientation and front-camera mirroring so the exported clip matches the intended framing.

Include a short README with exact setup and run commands for Android and iOS, the required toolchain versions, and a physical-device smoke test. Report separately what was implemented, what was actually built or tested, and what still requires a real device or macOS. If the environment cannot build iOS, complete the iOS implementation and give me the exact verification steps.

The deliverable is runnable source code for both platforms. Finish the implementation before giving me a summary. Keep accounts, cloud storage, social feeds, subscriptions, and analytics outside this version.