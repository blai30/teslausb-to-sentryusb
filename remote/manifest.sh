#!/bin/bash
# Prints the clip manifest (path, size, owning snapshot) built from every snapshot's TOC.
# shellcheck source=remote/lib.sh
. "$(dirname "$0")/lib.sh"
require_teslausb

cd /backingfiles/snapshots
for snap in snap-*; do
  [ -f "$snap/snap.bin" ] || continue
  if [ -f "$snap/snap.bin.toc" ]; then
    awk -v snap="$snap" '{ size = $1; sub(/^[0-9]+ /, ""); print snap "\t" size "\t" $0 }' "$snap/snap.bin.toc"
  else
    # No TOC: list the mounted image. snap.bin exists, so the autofs lookup is safe.
    find "/tmp/snapshots/$snap/" -type f -printf "$snap\t%s\t%P\n"
  fi
done | build_manifest
