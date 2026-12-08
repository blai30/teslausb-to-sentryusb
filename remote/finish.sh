#!/bin/bash
# Relinks every snapshot into /mutable/TeslaCam, then checks that every clip has a working link.
# shellcheck source=remote/lib.sh
. "$(dirname "$0")/lib.sh"
require_sentryusb

restart_archive() {
  systemctl start sentryusb-archive.service || log "warning: couldn't restart sentryusb-archive, reboot the Pi"
}

log "Relinking all snapshots (a few minutes on large drives)..."
systemctl stop sentryusb-archive.service
trap restart_archive EXIT
touch /mutable/.rebuild_snapshot_symlinks
/opt/sentryusb/sentryusb-current snapshot make > /dev/null
[ ! -e /mutable/.rebuild_snapshot_symlinks ] || die "Sentry USB didn't run the relink"

expected=$(mktemp)
linked=$(mktemp)
trap 'rm -f "$expected" "$linked"; restart_archive' EXIT
for snap in /backingfiles/snapshots/snap-*; do
  if [ -f "$snap/snap.bin" ] && [ -f "$snap/snap.bin.toc" ]; then
    sed -n 's#^[0-9]* TeslaCam/##p' "$snap/snap.bin.toc"
  fi
done | clip_key | LC_ALL=C sort -u > "$expected"
[ -s "$expected" ] || die "no clips found in any committed snapshot"
find /mutable/TeslaCam -type l -printf '%P\n' | clip_key | LC_ALL=C sort -u > "$linked"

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
[ "$missing" -eq 0 ] && [ "$broken" -eq 0 ]
