#!/usr/bin/env bash
# Incident 2: a full disk, and a deleted file that still holds space.
# Runs in a throwaway container with a 100 MB tmpfs.
set -euo pipefail

docker run --rm --tmpfs /data:size=100m alpine:3.22 sh -c '
  echo "== 1. a log file fills the disk"
  dd if=/dev/zero of=/data/app.log bs=1M count=95 2>/dev/null
  df -h /data
  echo "== 2. find what is using the space"
  du -ah /data | sort -rh | head -5
  echo "== 3. a process keeps the log open, then someone deletes it"
  sleep 300 < /data/app.log &
  holder=$!
  rm /data/app.log
  df -h /data
  du -sh /data
  echo "== 4. find the deleted but open file"
  ls -l /proc/[0-9]*/fd 2>/dev/null | grep "(deleted)"
  echo "== 5. stop the holder and check again"
  kill $holder
  wait $holder 2>/dev/null || true
  df -h /data
'
