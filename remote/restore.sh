#!/bin/bash
# Steps of migrate restore on the Sentry USB Pi.
#   start                 stop archiving, disconnect USB, print highest=, free_kb= and total_kb=
#   snap-begin SLOT MIB   create snap-SLOT's image and mount it for filling
#   snap-fill             tar from stdin into the mounted snapshot
#   snap-commit SLOT      stdin "path<TAB>size" list: verify, fsck, write the TOC
#   cam-fill BYTES        tar from stdin into cam_disk.bin, keeping existing files
#   end                   unmount anything left and start archiving (reconnects USB)
# shellcheck source=remote/lib.sh
. "$(dirname "$0")/lib.sh"
require_sentryusb

snapshots=/backingfiles/snapshots
stage=/tmp/teslausb-migrate-stage

# Usage: release_loop LOOP. Unmounts the stage if it's mounted, then detaches the loop device.
release_loop() {
  unmount_image "$stage" || true
  losetup -d "$1" 2> /dev/null || true
}

# Takes Sentry USB's snapshots-dir lock (an flock on the directory) on fd 9.
lock_snapshots() {
  mkdir -p "$snapshots"
  exec 9< "$snapshots"
  flock -w 60 9 || die "Sentry USB is holding the snapshots lock, try again"
}

snap_name() {
  printf 'snap-%06d' "$1"
}

case ${1:?step} in
  start)
    systemctl stop sentryusb-archive.service
    for udc in /sys/kernel/config/usb_gadget/*/UDC; do
      if [ -s "$udc" ]; then
        echo "" > "$udc"
      fi
    done
    # A missing directory or non-numeric snap-* names don't count.
    highest=$(find "$snapshots" -mindepth 1 -maxdepth 1 -name 'snap-*' -printf '%f\n' 2> /dev/null | sed -n 's/^snap-\([0-9][0-9]*\)$/\1/p' | sort -n | tail -1 || true)
    echo "highest=$((10#${highest:-0}))"
    echo "free_kb=$(df -k --output=avail /backingfiles | tail -1 | tr -d ' ')"
    echo "total_kb=$(df -k --output=size /backingfiles | tail -1 | tr -d ' ')"
    ;;
  snap-begin)
    dir=$snapshots/$(snap_name "$2")
    unmount_image "$stage"
    lock_snapshots
    # Never look up /tmp/snapshots/<snap> here: Sentry USB's autofs map releases a snapshot whose image is missing.
    # Status 75 means the slot isn't ours to reuse. A committed snapshot is never deleted by a rerun, so if a commit succeeded but the local done record didn't, the next slot gets a duplicate.
    if [ -e "$dir" ] && { [ ! -e "$dir/.teslausb-migrate" ] || [ -e "$dir/snap.bin.toc" ]; }; then
      echo "error: $(snap_name "$2") exists and wasn't created by teslausb-to-sentryusb, or is already committed" >&2
      exit 75
    fi
    rm -rf "$dir"
    mkdir -p "$dir"
    # The marker stays, so snapshots we made remain identifiable.
    touch "$dir/.teslausb-migrate"
    truncate -s "${3}M" "$dir/snap.bin"
    # Sentry USB appends past a slot that has an image. The lock can go.
    exec 9<&-
    echo 'start=2048, type=7' | sfdisk -q "$dir/snap.bin"
    loop=$(losetup -P --show -f "$dir/snap.bin")
    trap 'release_loop "$loop"' EXIT
    # The p1 node can appear late.
    udevadm settle || true
    mkfs.exfat -L CAM "${loop}p1" > /dev/null
    mkdir -p "$stage"
    mount -t exfat -o rw,umask=000,time_offset=-420 "${loop}p1" "$stage"
    mkdir -p "$stage/TeslaCam"
    # The stage stays mounted for snap-fill.
    trap - EXIT
    ;;
  snap-fill)
    mountpoint -q "$stage" || die "nothing is mounted at $stage"
    tar -xf - -C "$stage/TeslaCam" --no-same-owner --no-same-permissions
    ;;
  snap-commit)
    name=$(snap_name "$2")
    dir=$snapshots/$name
    loop=$(findmnt -n -o SOURCE "$stage") || die "nothing is mounted at $stage"
    trap 'release_loop "${loop%p1}"' EXIT
    actual=$(cd "$stage/TeslaCam" && find . -type f -printf '%P\t%s\n' | LC_ALL=C sort)
    expected=$(LC_ALL=C sort)
    [ "$expected" = "$actual" ] || die "$name doesn't match the backup"
    find "$stage" -type f -printf '%s %P\n' > "$dir/snap.bin.toc_"
    sync
    umount "$stage"
    fsck.exfat -n "$loop" > /dev/null
    losetup -d "${loop%p1}"
    trap - EXIT
    ln -sfn "/tmp/snapshots/$name" "$dir/mnt"
    lock_snapshots
    # Owe the links before the commit, like Sentry USB, so it links the snapshot on its own.
    : > "$dir/snap.bin.relink_pending"
    # The TOC goes last. Sentry USB only treats a snapshot with a TOC as committed.
    mv "$dir/snap.bin.toc_" "$dir/snap.bin.toc"
    ;;
  cam-fill)
    trap 'unmount_image "$stage"' EXIT
    mount_image /backingfiles/cam_disk.bin "$stage" rw,time_offset=-420
    free=$(df -B1 --output=avail "$stage" | tail -1 | tr -d ' ')
    [ "$2" -lt "$free" ] || die "the cam disk has $free bytes free, $2 needed"
    mkdir -p "$stage/TeslaCam"
    tar -xf - -C "$stage/TeslaCam" --skip-old-files --no-same-owner --no-same-permissions
    ;;
  end)
    unmount_image "$stage" || log "warning: couldn't unmount $stage"
    # Detach loop devices left behind by a failed run.
    { losetup -l -n -O NAME,BACK-FILE || true; } | while read -r name backing; do
      case $backing in
        /backingfiles/snapshots/*) losetup -d "$name" || true ;;
      esac
    done
    systemctl start sentryusb-archive.service
    ;;
esac
