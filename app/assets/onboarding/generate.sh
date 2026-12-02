#!/bin/sh
# Speaks one language's lines into assets/onboarding/<lang>/<key>.pcm (24 kHz mono PCM16): id, en, ja or pt.
# Costs TTS tokens once; the app only plays these files.
set -e
cd "$(dirname "$0")"
lang=${1:?usage: ./generate.sh id|en|ja|pt}
case "$lang" in
  id) src=lines.txt ;;
  *) src="lines_${lang}.txt" ;;
esac
mkdir -p "$lang"
grep -v '^#' "$src" | while IFS='=' read -r name text; do
  [ -n "$name" ] && cargo run -q -p sora-core --features ureq --example say -- "$PWD/$lang/$name.pcm" "$text" </dev/null
done
