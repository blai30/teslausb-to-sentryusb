# shellcheck shell=bash
# migrate prepare: write sentryusb.conf from the teslausb config, then shut the Pi down.
cmd_prepare() {
  local report tesla_conf out=sentryusb.conf tmp_out name value
  local cam_bytes music_bytes lightshow_bytes boombox_bytes
  connect teslausb
  report=$(pi_root report.sh)
  for name in cam music lightshow boombox; do
    value=$(report_value "${name}_bytes" "$report")
    case $value in
      '' | *[!0-9]*) die "report.sh returned a bad ${name}_bytes value: '$value'" ;;
    esac
    printf -v "${name}_bytes" '%s' "$value"
  done
  # A zero CAM_SIZE makes Sentry USB delete the dashcam drive.
  if [ $((10#$cam_bytes)) -eq 0 ]; then
    die "no cam_disk.bin found on $HOST, refusing to write CAM_SIZE=0"
  fi
  tesla_conf=$(mktemp)
  at_exit "rm -f $(printf %q "$tesla_conf")"
  pi_root prepare.sh conf > "$tesla_conf"
  # Build in the output directory so the final mv is atomic.
  tmp_out=$(umask 077 && mktemp "./$out.XXXXXX")
  at_exit "rm -f $(printf %q "$tmp_out")"
  chmod 600 "$tmp_out"
  map_conf "$tesla_conf" \
    $(( 10#$cam_bytes / 1024 )) \
    $(( 10#$music_bytes / 1024 )) \
    $(( 10#$lightshow_bytes / 1024 )) \
    $(( 10#$boombox_bytes / 1024 )) > "$tmp_out"
  if [ -e "$out" ]; then
    log "Replacing existing $out."
  fi
  mv -f "$tmp_out" "$out"
  log "Wrote $out (it has your Wi-Fi and archive passwords, don't share it)."
  grep -E '^export (CAM|MUSIC|LIGHTSHOW|BOOMBOX)_SIZE=' "$out" >&2
  if pi_root prepare.sh shutdown; then
    # The Pi removes the sudo rule itself before powering off.
    # shellcheck disable=SC2034 # read by release_root in common.sh
    ROOT_INSTALLED=0
    log "Shutting down $HOST. Wait for the green LED to stop blinking before unplugging it."
  else
    log "warning: couldn't confirm the shutdown started, check $HOST before unplugging it"
  fi
}
