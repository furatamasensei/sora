---
name: phone-test
description: Use when asked to test, reproduce a bug, verify a change, fill the app with data, or take screenshots of the Sora Android app on the real phone (adb over wifi), or when the app on the phone shows a black screen, refuses an install, or fails Google sign-in.
---

# Testing the Sora app on the phone

Drive the real app from the shell: build → install → tap/type with adb → read logs → screenshot and look at it.
Evidence is the screenshot or the log line, never the command's exit code.

## Device

- `adb devices -l` → serial like `192.168.100.8:5555` (wifi). Screen 1220×2712. App id `org.atomiklabs.sora`.
- Git Bash on Windows rewrites `/sdcard/...` into a Windows path: prefix device paths with `MSYS_NO_PATHCONV=1`.

## Getting the current code onto the phone

A bug report about the installed app: reproduce on what is installed first (no build). Build only to test a change.

| Need | Do |
|------|----|
| New code on a Play-installed phone, keep data | bump `version:` in `app/pubspec.yaml` and merge to main: the `android-release` workflow uploads to internal testing (~30 min); the user updates from Play |
| UI/Dart change, keep data | one `flutter run -d <serial>` in the background + Dart MCP hot reload (root `AGENTS.md` build rules first) |
| Release behaviour (no debug demo data, real signing) | `cd app/android && FLUTTER_ROOT='C:\Users\donny\dev\flutter' ./gradlew assembleRelease -Ptarget-platform=android-arm64 -x lintVitalAnalyzeRelease -x lintVitalRelease -x lintVitalReportRelease` |

Before installing a release APK, check it holds the Rust hub: `unzip -l app/build/app/outputs/apk/release/app-release.apk | rg libhub`.
No `libhub.so` = `FLUTTER_ROOT` was missing; the app opens to a black screen (logcat: `dlopen failed: library "libhub.so" not found`).

Install with `adb install -r <apk>` (keeps data). Never uninstall on your own.

| Install / run symptom | Cause | Fix |
|---|---|---|
| `INSTALL_FAILED_UPDATE_INCOMPATIBLE ... signatures do not match` | installed copy came from Play (`dumpsys package org.atomiklabs.sora` → `installerPackageName=com.android.vending`), signed by the Play app-signing key | ask the user: update through Play internal testing (keeps data) or uninstall (wipes data) |
| Sign-in: `masuk Google gagal: canceled [16] Account reauth failed` | the signing cert's SHA-1 is not on an Android OAuth client in project sora-516305 | debug key `82:7B:D1:41:...:8F:CB`, upload key `DE:8F:B5:E5:...:1D:79`, Play app-signing key (Play installs) `F5:AC:5D:B9:...:D9:C0`; GMS logs `UNREGISTERED_ON_API_CONSOLE`. Adding the SHA in Firebase does not create the client: the user adds an Android OAuth client in Cloud Console |
| Sign-in: `token google ditolak: InvalidAudience` | the deployed server's `GOOGLE_CLIENT_IDS` lacks the app's `webClientId` | compare `az containerapp show -n sorarin-api -g sorarin` env with `app/lib/core/config.dart` |
| Copy step fails `PathExistsException` / errno 183 in `compileFlutterBuild*` | two Gradle builds share `app/build` | check `GradleWrapperMain` processes, wait for the other build, rerun |

## Driving the UI

```bash
# what is on screen: clickable nodes with their bounds (Flutter semantics labels show up as text)
ui() { MSYS_NO_PATHCONV=1 adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1
  MSYS_NO_PATHCONV=1 adb shell cat /sdcard/ui.xml | python -c "
import sys,re
for n in re.findall(r'<node [^>]*>', sys.stdin.read()):
    g=lambda k: re.search(k+r'=\"([^\"]*)\"', n).group(1)
    if g(' text') or g('content-desc') or 'clickable=\"true\"' in n:
        print('C' if 'clickable=\"true\"' in n else ' ', g('bounds'), (g(' text') or g('content-desc'))[:80])"; }
adb shell input tap X Y                      # centre of a node's bounds
adb shell input text "tadi%sbeli%skopi"      # %s = space; commas and ? are fine
adb shell input keyevent 4                   # back (also hides the keyboard)
```

- The dump can lag behind the screen (it showed a closed dialog as still open). After an action, trust a fresh screenshot.
- Reading a screenshot shows it scaled (the note says "multiply by 1.05"): multiply what you see before tapping.
- Fixed spots (1220×2712): drawer button `84 204`; drawer rows Percakapan baru `480 372`, Agenda `480 546`, To-do `480 678`,
  Catatan `480 810`, Keuangan `480 942`. Chat field `520 2592`; with the keyboard up the send button is `1098 1610`.
- Native date picker: open it, tap `Next month`, re-dump for the day's bounds, tap the day, then `OK`.

## Data (it lives on the server, per account)

There is no seed script. The quickest real way to create records is to ask Sora in chat; it calls the same tools a
user would (finance, to-do due dates, notes): `"kemarin bayar listrik 450 ribu, bensin 50 ribu"`, `"geser tenggat
tugas yang lewat ke minggu ini"`, `"bikin catatan judulnya ..."`. Each message is a paid AI call on the user's quota
(cents); say how many you sent. Wait ~20 s per reply, then screenshot to check what it did.
Debug builds mix example transactions into Keuangan (`FinancePage(demo: kDebugMode)`); use a release build when the
numbers are the evidence.

## Logs and screenshots

```bash
P=$(adb shell pidof org.atomiklabs.sora | tr -d '\r')
adb logcat -d -t 3000 --pid=$P | rg -i "flutter|exception|error"   # app prints and Dart errors
adb exec-out screencap -p > <scratchpad>/shot.png                    # then Read the PNG
```

Store screenshots: status bar demo mode, then `exit` when done:

```bash
d() { MSYS_NO_PATHCONV=1 adb shell am broadcast -a com.android.systemui.demo -e command "$@" >/dev/null; }
adb shell settings put global sysui_demo_allowed 1; d enter; d clock -e hhmm 0941
d battery -e level 100 -e plugged false; d notifications -e visible false   # ... d exit
```

Play wants 9:16: scale to 1920 high and pad the sides with the app's own background colour (PIL), not crop.
