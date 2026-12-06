#!/usr/bin/env bash
# The android-release job (.github/workflows/android-release.yml) in a clean ubuntu:24.04, minus the upload key
# (debug signing) and the Play upload. Tools live in /tools (a volume, so reruns skip the downloads); the checkout
# and the pub cache are fresh every run, like the runner's.
set -euo pipefail
# disk the job wrote, printed however it ends
trap 'echo; echo "=== disk used"; du -sh /tools/* /work 2>/dev/null; du -sh --total /tools /work 2>/dev/null | tail -1' EXIT
export DEBIAN_FRONTEND=noninteractive
step() { echo; echo "=== $* ($(date +%T))"; }

# base packages come from the sora-ci-base image (Dockerfile next to this script)

T=/tools
mkdir -p $T
step "jdk 25"
if [ ! -x $T/jdk/bin/java ]; then
  curl -sL "https://api.adoptium.net/v3/binary/latest/25/ga/linux/x64/jdk/hotspot/normal/eclipse" -o /tmp/jdk.tgz
  mkdir -p $T/jdk && tar -xzf /tmp/jdk.tgz -C $T/jdk --strip-components=1
fi
export JAVA_HOME=$T/jdk PATH=$T/jdk/bin:$PATH
java -version 2>&1 | sed -n 1p

step "flutter 3.50.1"
if [ ! -x $T/flutter/bin/flutter ]; then
  git clone -q --depth 1 --branch 3.50.1 https://github.com/flutter/flutter.git $T/flutter
fi
git config --global --add safe.directory '*'
export PATH=$T/flutter/bin:$PATH
flutter --version 2>&1 | sed -n 1p
# flutter-action exports both; the job's later steps see them
export FLUTTER_ROOT=$T/flutter PUB_CACHE=$T/pub-cache GRADLE_USER_HOME=$T/gradle
step "android sdk"
export ANDROID_HOME=$T/android ANDROID_SDK_ROOT=$T/android
if [ ! -x $ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager ]; then
  curl -sL https://dl.google.com/android/repository/commandlinetools-linux-13114758_latest.zip -o /tmp/clt.zip
  mkdir -p $ANDROID_HOME/cmdline-tools && unzip -q /tmp/clt.zip -d $ANDROID_HOME/cmdline-tools && mv $ANDROID_HOME/cmdline-tools/cmdline-tools $ANDROID_HOME/cmdline-tools/latest
fi
yes | $ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager --licenses >/dev/null 2>&1 || true

step checkout
rm -rf /work && git clone -q /src /work && cd /work && git log --oneline -1

# --- the workflow's own steps from here ---
# the workflow writes it from a secret; here the laptop's gitignored copy in the mounted working tree
cp /src/app/android/app/google-services.json app/android/app/

step "flutter pub get"
(cd app && flutter pub get >/dev/null)

step "config only"
(cd app && flutter build apk --config-only --build-number=37001)

step "bundle"
(cd app/android && ./gradlew bundleRelease -Ptarget-platform=${PLATFORMS:-android-arm64} \
  -x lintVitalAnalyzeRelease -x lintVitalRelease -x lintVitalReportRelease --no-daemon \
  "-Dorg.gradle.jvmargs=-Xmx2g -XX:MaxMetaspaceSize=768m")

step "verify bundle"
test -s app/build/app/outputs/bundle/release/app-release.aab
echo "CI-LOCAL: PASS"
