#!/bin/bash
# Usage: prepare.sh conf     prints the teslausb config
#        prepare.sh shutdown stops teslausb and powers the Pi off
# shellcheck source=remote/lib.sh
. "$(dirname "$0")/lib.sh"
require_teslausb

case ${1:?conf or shutdown} in
  conf)
    cat "$(teslausb_conf)"
    ;;
  shutdown)
    if ! systemctl stop teslausb.service; then
      log "warning: couldn't stop teslausb.service, killing archiveloop instead"
      # Older setups start archiveloop from rc.local instead of a unit.
      pkill -f archiveloop || true
    fi
    sync
    # Removed here because the local side can't remove it once the Pi is off.
    bash "$(dirname "$0")/sudoers.sh" remove || log "warning: couldn't remove /etc/sudoers.d/zz-teslausb-migrate"
    systemctl poweroff --no-block
    ;;
esac
