#!/usr/bin/env bash
# The android-release job (.github/workflows/android-release.yml) in a clean ubuntu:24.04, minus the upload key
# (debug signing) and the Play upload. Tools live in /tools (a volume, so reruns skip the downloads); the checkout
# and the pub cache are fresh every run, like the runner's.
set -euo pipefail
# disk the job wrote, printed however it ends (the private-repo runner has a 14 GB SSD)
trap 'echo; echo "=== disk used"; du -sh /tools/* /work /root/.gradle /root/.android 2>/dev/null; du -sh --total /tools /work /root/.gradle 2>/dev/null | tail -1' EXIT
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
# downloads persist in the /tools volume; rinf alone is re-extracted so the cargokit patch is tested from the original
rm -rf "$PUB_CACHE"/hosted/pub.dev/rinf-*

step "android sdk"
export ANDROID_HOME=$T/android ANDROID_SDK_ROOT=$T/android
if [ ! -x $ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager ]; then
  curl -sL https://dl.google.com/android/repository/commandlinetools-linux-13114758_latest.zip -o /tmp/clt.zip
  mkdir -p $ANDROID_HOME/cmdline-tools && unzip -q /tmp/clt.zip -d $ANDROID_HOME/cmdline-tools && mv $ANDROID_HOME/cmdline-tools/cmdline-tools $ANDROID_HOME/cmdline-tools/latest
fi
yes | $ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager --licenses >/dev/null 2>&1 || true

step rust
export CARGO_HOME=$T/cargo RUSTUP_HOME=$T/rustup PATH=$T/cargo/bin:$PATH
if [ ! -x $T/cargo/bin/rustup ]; then
  curl -sSf https://sh.rustup.rs | sh -s -- -y -q --default-toolchain stable --profile minimal
fi
rustc --version

step checkout
rm -rf /work && git clone -q /src /work && cd /work && git log --oneline -1

# --- the workflow's own steps from here ---
# the workflow's actions/cache of libhub.so, keyed on the same files (here: a dir in the tools volume)
step "hub cache"
key=$(git ls-files -z Cargo.lock Cargo.toml .cargo/config.toml app/native/hub core protocol host workspace-hack vendor   .github/workflows/android-release.yml | sort -z | xargs -0 sha256sum | sha256sum | cut -c1-16)
H=$T/hub/$key SKIP_HUB=
if [ -d "$H" ]; then
  mkdir -p app/build/rinf/jniLibs && cp -r "$H" app/build/rinf/jniLibs/release
  SKIP_HUB="-x :rinf:cargokitCargoBuildHubRelease"; echo "hit $key"
else echo "miss $key"; fi

# the workflow writes it from a secret; here the laptop's gitignored copy in the mounted working tree
cp /src/app/android/app/google-services.json app/android/app/

step "flutter pub get"
(cd app && flutter pub get >/dev/null)

step "rinf bindings"
command -v rinf >/dev/null || cargo install rinf_cli --version 8.11.0 --locked
(cd app && rinf gen && test -f lib/src/bindings/bindings.dart)

step "patch cargokit"
f=$(ls "$PUB_CACHE"/hosted/pub.dev/rinf-*/cargokit/gradle/plugin.gradle)
sed -i 's/compileSdkVersion.substring(8) as int/compileSdkVersion.substring(8).tokenize(".")[0] as int/' $f
grep -q 'substring(8).tokenize(".")\[0\] as int' $f

step "config only"
(cd app && flutter build apk --config-only)

# the workflow's rust-cache: the cargo target dir the last run left (here: a dir in the tools volume)
R=$T/rust-target
[ -n "$SKIP_HUB" ] || [ ! -d $R ] || { mkdir -p app/build/rinf && cp -a $R app/build/rinf/build; echo "rust target restored"; }

step "bundle"
# the laptop container has ~3.7 GB: 2 cargo jobs, not the runner's 4
export CARGO_BUILD_JOBS=2
(cd app/android && ./gradlew bundleRelease -Ptarget-platform=${PLATFORMS:-android-arm,android-arm64} \
  -x lintVitalAnalyzeRelease -x lintVitalRelease -x lintVitalReportRelease $SKIP_HUB --no-daemon   "-Dorg.gradle.jvmargs=-Xmx2g -XX:MaxMetaspaceSize=768m")
# the repo asks for -Xmx8G (fine on the 16 GB runner); this container has ~3.7 GB, so the local run caps the heap

step "rust hub in the bundle"
unzip -l app/build/app/outputs/bundle/release/app-release.aab | grep 'libhub.so'
[ -d "$H" ] || { mkdir -p $T/hub && cp -r app/build/rinf/jniLibs/release "$H"; du -sh "$H"; }
[ -n "$SKIP_HUB" ] || { rm -rf $R && cp -a app/build/rinf/build $R; du -sh $R; }
echo "CI-LOCAL: PASS"
