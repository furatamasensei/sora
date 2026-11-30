#!/bin/sh
# Speaks every line of lines.txt with Sora's TTS from the repo's .env into <name>.pcm (24 kHz mono PCM16).
# Costs TTS tokens once; the app only plays these files.
set -e
cd "$(dirname "$0")"
grep -v '^#' lines.txt | while IFS='=' read -r name text; do
  [ -n "$name" ] && cargo run -q -p sora-core --features ureq --example say -- "$PWD/$name.pcm" "$text" </dev/null
done
