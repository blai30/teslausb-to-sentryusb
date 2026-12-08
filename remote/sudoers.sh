#!/bin/bash
# Installs or removes the temporary passwordless sudo rule for the ssh user.
# Usage: sudo bash sudoers.sh install|remove
set -euo pipefail

file=/etc/sudoers.d/zz-teslausb-migrate
user=${SUDO_USER:?run this with sudo}

# Both teslausb and Sentry USB keep the root filesystem read-only.
was_ro=no
rule=""
restore_ro() {
  rm -f "$rule"
  if [ "$was_ro" = yes ]; then
    sync
    mount -o remount,ro / 2> /dev/null || true
  fi
}
trap restore_ro EXIT

if grep -qE '(^|,)ro(,|$)' <<< "$(findmnt -no OPTIONS /)"; then
  # Set first so the trap restores even if the remount fails midway.
  was_ro=yes
  if [ -x /root/bin/remountfs_rw ]; then
    /root/bin/remountfs_rw > /dev/null
  else
    mount -o remount,rw /
  fi
fi

case ${1:?install or remove} in
  install)
    rule=$(mktemp)
    echo "$user ALL=(ALL) NOPASSWD: ALL" > "$rule"
    visudo -cqf "$rule"
    install -m 440 "$rule" "$file"
    ;;
  remove)
    rm -f "$file"
    ;;
esac
