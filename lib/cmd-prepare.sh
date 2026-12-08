# shellcheck shell=bash
# migrate prepare: write sentryusb.conf from the teslausb config, then shut the Pi down.
cmd_prepare() {
  local report tesla_conf out=sentryusb.conf
  connect teslausb
  report=$(pi_root report.sh)
  tesla_conf=$(mktemp)
  at_exit "rm -f $tesla_conf"
  pi_root prepare.sh conf > "$tesla_conf"
  (
    umask 077
    map_conf "$tesla_conf" \
      $(( $(report_value cam_bytes "$report") / 1024 )) \
      $(( $(report_value music_bytes "$report") / 1024 )) \
      $(( $(report_value lightshow_bytes "$report") / 1024 )) \
      $(( $(report_value boombox_bytes "$report") / 1024 )) > "$out"
  )
  log "Wrote $out (it has your Wi-Fi and archive passwords, don't share it)."
  grep -E '^export (CAM|MUSIC|LIGHTSHOW|BOOMBOX)_SIZE=' "$out" >&2
  log "Shutting down $HOST. Wait for the green LED to stop blinking before unplugging it."
  pi_root prepare.sh shutdown || true
}
