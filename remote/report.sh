#!/bin/bash
# Prints facts about the teslausb Pi as key=value lines for migrate check.
# shellcheck source=remote/lib.sh
. "$(dirname "$0")/lib.sh"
require_teslausb

conf=$(teslausb_conf)

# Usage: conf_value NAME [LEGACY_NAME]. Reads a key from the teslausb config.
conf_value() {
  (
    set +eu
    # shellcheck disable=SC1090
    . "$conf" > /dev/null 2>&1
    value=${!1:-}
    if [ -z "$value" ] && [ -n "${2:-}" ]; then
      value=${!2:-}
    fi
    printf '%s' "$value"
  )
}

echo "model=$(tr -d '\0' < /proc/device-tree/model)"
echo "backingfiles_dev=$(findfs LABEL=backingfiles 2> /dev/null || true)"
for name in cam music lightshow boombox; do
  file=/backingfiles/${name}_disk.bin
  if [ -f "$file" ]; then
    echo "${name}_bytes=$(stat -c %s "$file")"
  else
    echo "${name}_bytes=0"
  fi
done
echo "conf_cam=$(conf_value CAM_SIZE camsize)"
echo "conf_music=$(conf_value MUSIC_SIZE musicsize)"
echo "conf_lightshow=$(conf_value LIGHTSHOW_SIZE lightshowsize)"
echo "conf_boombox=$(conf_value BOOMBOX_SIZE boomboxsize)"
echo "archive_system=$(conf_value ARCHIVE_SYSTEM archivesystem)"
echo "ntp_synced=$(timedatectl show -p NTPSynchronized --value 2> /dev/null || echo unknown)"
echo "snapshots=$(find /backingfiles/snapshots -mindepth 1 -maxdepth 1 -name 'snap-*' 2> /dev/null | wc -l)"
