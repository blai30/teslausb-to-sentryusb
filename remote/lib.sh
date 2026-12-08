# shellcheck shell=bash
# Shared helpers for the scripts migrate runs on the Pi as root.
set -euo pipefail

# shellcheck source=lib/logic.sh
. "$(dirname "$0")/logic.sh"

log() {
  echo "$(date +%T) $*" >&2
}

die() {
  echo "error: $*" >&2
  exit 1
}

# Sentry USB writes this marker when its setup wizard finishes.
is_sentryusb() {
  [ -e /sentryusb/SENTRYUSB_SETUP_FINISHED ] || [ -e /boot/firmware/SENTRYUSB_SETUP_FINISHED ] || [ -e /boot/SENTRYUSB_SETUP_FINISHED ]
}

# Prints the path of the teslausb config, or fails if there isn't one.
teslausb_conf() {
  local file
  for file in /root/teslausb_setup_variables.conf /boot/teslausb_setup_variables.conf /boot/firmware/teslausb_setup_variables.conf; do
    if [ -f "$file" ]; then
      echo "$file"
      return 0
    fi
  done
  return 1
}

require_teslausb() {
  if is_sentryusb; then
    die "this Pi already runs Sentry USB"
  fi
  teslausb_conf > /dev/null || die "no teslausb config found, is this a teslausb Pi?"
}

require_sentryusb() {
  is_sentryusb || die "this Pi doesn't run Sentry USB, or its setup hasn't finished"
  mountpoint -q /backingfiles || die "/backingfiles isn't mounted, Sentry USB setup hasn't finished"
}

# Usage: mount_image IMAGE DIR OPTIONS. Mounts partition 1 of a disk image.
mount_image() {
  local image=$1 dir=$2 options=$3 loop flags=()
  if [[ $options == ro* ]]; then
    flags=(-r)
  fi
  mkdir -p "$dir"
  loop=$(losetup -P --show -f "${flags[@]}" "$image")
  # The p1 node can appear late.
  udevadm settle || true
  if ! mount -o "$options" "${loop}p1" "$dir"; then
    losetup -d "$loop"
    return 1
  fi
}

# Usage: unmount_image DIR. Does nothing if DIR isn't mounted.
unmount_image() {
  local source
  source=$(findmnt -n -o SOURCE "$1") || return 0
  sync
  umount "$1"
  losetup -d "${source%p1}"
}
