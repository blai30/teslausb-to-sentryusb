#!/bin/bash
# Steps of migrate restore on the Sentry USB Pi.
#   start                 stop archiving, disconnect USB, print highest= and free_kb=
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
    highest=$(find "$snapshots" -mindepth 1 -maxdepth 1 -name 'snap-*' -printf '%f\n' | sed 's/^snap-//' | sort -n | tail -1)
    echo "highest=$((10#${highest:-0}))"
    echo "free_kb=$(df -k --output=avail /backingfiles | tail -1 | tr -d ' ')"
    ;;
  snap-begin)
    dir=$snapshots/$(snap_name "$2")
    unmount_image "$stage"
    # Never look up /tmp/snapshots/<snap> here: Sentry USB's autofs map releases a snapshot whose image is missing.
    rm -rf "$dir"
    mkdir -p "$dir"
    truncate -s "${3}M" "$dir/snap.bin"
    echo 'start=2048, type=7' | sfdisk -q "$dir/snap.bin"
    loop=$(losetup -P --show -f "$dir/snap.bin")
    mkfs.exfat -L CAM "${loop}p1" > /dev/null
    mkdir -p "$stage"
    mount -t exfat -o rw,umask=000,time_offset=-420 "${loop}p1" "$stage"
    mkdir -p "$stage/TeslaCam"
    ;;
  snap-fill)
    tar -xf - -C "$stage/TeslaCam" --no-same-owner --no-same-permissions
    ;;
  snap-commit)
    name=$(snap_name "$2")
    dir=$snapshots/$name
    actual=$(cd "$stage/TeslaCam" && find . -type f -printf '%P\t%s\n' | LC_ALL=C sort)
    expected=$(LC_ALL=C sort)
    [ "$expected" = "$actual" ] || die "$name doesn't match the backup"
    find "$stage" -type f -printf '%s %P\n' > "$dir/snap.bin.toc_"
    loop=$(findmnt -n -o SOURCE "$stage")
    sync
    umount "$stage"
    fsck.exfat -n "$loop" > /dev/null
    losetup -d "${loop%p1}"
    ln -sfn "/tmp/snapshots/$name" "$dir/mnt"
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
    unmount_image "$stage"
    systemctl start sentryusb-archive.service
    ;;
esac
