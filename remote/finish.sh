#!/bin/bash
# Gets Sentry USB to link every committed snapshot into /mutable/TeslaCam, then checks that every clip has a working link.
# shellcheck source=remote/lib.sh
. "$(dirname "$0")/lib.sh"
require_sentryusb

# Sentry USB skips a snapshot listed here until the next boot.
failed_this_boot=/tmp/.sentryusb-relink-failed

restart_archive() {
  systemctl start sentryusb-archive.service || log "warning: couldn't restart sentryusb-archive, reboot the Pi"
}

committed_snapshots() {
  local snap
  for snap in /backingfiles/snapshots/snap-*; do
    if [ -f "$snap/snap.bin" ] && [ -f "$snap/snap.bin.toc" ]; then
      echo "$snap"
    fi
  done
}

# Usage: toc_keys SNAPSHOT_DIR. Prints the sorted link keys of the snapshot's clips.
toc_keys() {
  sed -n 's#^[0-9]* TeslaCam/##p' "$1/snap.bin.toc" | clip_key | LC_ALL=C sort -u
}

list_links() {
  find /mutable/TeslaCam -type l -printf '%P\n' | clip_key | LC_ALL=C sort -u
}

# Usage: snapshots_with FILE. Prints the names of committed snapshots that have FILE.
snapshots_with() {
  local snap
  committed_snapshots | while IFS= read -r snap; do
    if [ -e "$snap/$1" ]; then
      echo "${snap##*/}"
    fi
  done
}

# Snapshots that owe links and that Sentry USB will still try this boot.
owing_count() {
  local failed=$failed_this_boot
  if [ ! -e "$failed" ]; then
    failed=/dev/null
  fi
  snapshots_with snap.bin.relink_pending | { grep -vxF -f "$failed" || true; } | wc -l
}

expected=$(mktemp)
linked=$(mktemp)
systemctl stop sentryusb-archive.service
trap 'rm -f "$expected" "$linked"; restart_archive' EXIT

# Mark each snapshot that has a clip with no link as owing links, the way Sentry USB marks its own.
list_links > "$linked"
committed_snapshots | while IFS= read -r snap; do
  if [ -e "$snap/snap.bin.relink_pending" ] || [ -e "$snap/snap.bin.relink_gave_up" ]; then
    continue
  fi
  if [ -n "$(toc_keys "$snap" | LC_ALL=C comm -23 - "$linked" | head -1)" ]; then
    : > "$snap/snap.bin.relink_pending"
  fi
done

# Each snapshot make links up to two owing snapshots, even when it discards its own snapshot as a duplicate.
owing=$(owing_count)
tries=$((owing + 2))
if [ "$owing" -gt 0 ]; then
  log "Linking $owing snapshots (a few minutes each on large drives)..."
fi
while [ "$owing" -gt 0 ] && [ "$tries" -gt 0 ]; do
  # The cam disk needs no fsck per pass. archiveloop passes nofsck the same way.
  /opt/sentryusb/sentryusb-current snapshot make nofsck > /dev/null || log "warning: Sentry USB's snapshot run failed"
  tries=$((tries - 1))
  left=$(owing_count)
  [ "$left" -lt "$owing" ] || break
  owing=$left
done

committed_snapshots | while IFS= read -r snap; do
  toc_keys "$snap"
done | LC_ALL=C sort -u > "$expected"
[ -s "$expected" ] || die "no clips found in any committed snapshot"
list_links > "$linked"

log "Checking links (this mounts every snapshot)..."
broken=$(find /mutable/TeslaCam -xtype l | wc -l)
missing=$(LC_ALL=C comm -23 "$expected" "$linked" | wc -l)

echo "Snapshots: $(find /backingfiles/snapshots -mindepth 1 -maxdepth 1 -name 'snap-*' | wc -l)"
echo "Clips in snapshots: $(wc -l < "$expected")"
echo "Linked: $(LC_ALL=C comm -12 "$expected" "$linked" | wc -l)"
echo "Missing links: $missing"
echo "Broken links: $broken"
if [ "$missing" -gt 0 ]; then
  echo "First missing:"
  # head closing the pipe early would otherwise fail the pipeline.
  LC_ALL=C comm -23 "$expected" "$linked" | head -10 || true
fi
pending=$(snapshots_with snap.bin.relink_pending)
if [ "$missing" -gt 0 ] && [ -n "$pending" ]; then
  echo "Snapshots that still owe links:"
  echo "$pending"
  echo "Sentry USB retries them on its next snapshots. You can also reboot the Pi and run finish again."
fi
gave_up=$(snapshots_with snap.bin.relink_gave_up)
if [ -n "$gave_up" ]; then
  echo "Snapshots Sentry USB gave up linking:"
  echo "$gave_up"
fi
[ "$missing" -eq 0 ] && [ "$broken" -eq 0 ]
