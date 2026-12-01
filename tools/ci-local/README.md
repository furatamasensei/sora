# Run the android-release job locally

The release workflow (`.github/workflows/android-release.yml`) in a clean `ubuntu:24.04`, minus the upload key (debug
signing) and the Play upload. Prove a CI change here before pushing a tag.

```sh
docker build -t sora-ci-base tools/ci-local            # once: the runner's base packages
docker run --rm -v "$PWD:/src:ro" -v "$PWD/tools/ci-local:/ci:ro" -v sora-ci-tools:/tools sora-ci-base bash /ci/ci-local.sh
```

It clones the committed state of `/src` (commit first). Tools (JDK, Flutter, Android SDK/NDK, Rust, Gradle and pub
caches) persist in the `sora-ci-tools` volume; only `rinf` is re-extracted each run so the cargokit patch is tested
from the original. Ends with `CI-LOCAL: PASS` and the `libhub.so` entries of the bundle. Docker needs ~6 GB
(`~/.wslconfig`: `memory=6GB`); Gradle runs with a 2 GB heap.
