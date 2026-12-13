#!/usr/bin/env bash
# Runs inside the CI emulator: the device journey, then a launch of the real
# release APK.
set -euxo pipefail
flutter test integration_test -d emulator-5554
adb uninstall ca.fadyf.budget_plan || true
adb install build/app/outputs/flutter-apk/app-release.apk
adb logcat -c
adb shell monkey -p ca.fadyf.budget_plan -c android.intent.category.LAUNCHER 1
sleep 20
adb shell pidof ca.fadyf.budget_plan
mkdir -p shots
adb exec-out screencap -p > shots/android-release-launch.png
adb shell settings put system accelerometer_rotation 0
adb shell settings put system user_rotation 1
sleep 8
adb exec-out screencap -p > shots/android-release-rotated.png
adb shell pidof ca.fadyf.budget_plan
if adb logcat -d | grep -E "FATAL EXCEPTION|Unhandled Exception"; then exit 1; fi
