#!/bin/bash
# Usage: media.sh pack NAME    tar of NAME_disk.bin's files to stdout (teslausb Pi)
#        media.sh unpack NAME  tar from stdin into NAME_disk.bin (Sentry USB Pi, USB disconnected)
# shellcheck source=remote/lib.sh
. "$(dirname "$0")/lib.sh"

action=${1:?pack or unpack}
name=${2:?image name}
image=/backingfiles/${name}_disk.bin
dir=/tmp/teslausb-migrate-$name
[ -f "$image" ] || die "$image not found"
trap 'unmount_image "$dir"' EXIT

case $action in
  pack)
    require_teslausb
    mount_image "$image" "$dir" ro
    tar -cf - -C "$dir" .
    ;;
  unpack)
    require_sentryusb
    mount_image "$image" "$dir" rw
    tar -xf - -C "$dir" --no-same-owner --no-same-permissions
    ;;
esac
