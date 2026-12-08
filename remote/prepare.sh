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
    systemctl stop teslausb.service 2> /dev/null || true
    sync
    systemctl poweroff --no-block
    ;;
esac
