# Run the android-release job locally

The release workflow (`.github/workflows/android-release.yml`) in a clean `ubuntu:24.04`, minus the upload key (debug
signing) and the Play upload. Prove an Android release workflow change here before pushing a tag.

```sh
docker build -t sora-ci-base tools/ci-local            # once: the runner's base packages
docker run --rm -v "$PWD:/src:ro" -v "$PWD/tools/ci-local:/ci:ro" -v sora-ci-tools:/tools sora-ci-base bash /ci/ci-local.sh
```

It clones the committed state of `/src` (commit first). JDK, Flutter, Android SDK/NDK, Gradle and pub caches persist
in the `sora-ci-tools` volume. Ends with `CI-LOCAL: PASS` after verifying the generated Android App Bundle. Docker
needs ~6 GB (`~/.wslconfig`: `memory=6GB`); Gradle runs with a 2 GB heap.
