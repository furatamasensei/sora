#!/bin/sh
# Build + flash the checker firmware. Uses the XMC-patched bootloader: the stock ESP-IDF
# bootloader boot-loops on this board's XM25QH128A flash chip (RDID 0x207018).
set -e
cd "$(dirname "$0")"
. "$HOME/export-esp.sh"
cargo build --release
espflash flash --chip esp32s3 -p "${1:-/dev/ttyACM0}" -B 921600 --flash-size 16mb \
  --bootloader bootloader/bootloader-xmc-patched.bin --partition-table partitions.csv \
  target/xtensa-esp32s3-espidf/release/checker-fw
