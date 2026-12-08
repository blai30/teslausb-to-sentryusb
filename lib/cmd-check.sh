# shellcheck shell=bash
# migrate check: read-only report on the teslausb Pi, then the steps for its layout.
cmd_check() {
  local dir=$1 report manifest model board dev layout clips clip_bytes encrypted media_bytes name bytes conf_size free_bytes ntp archive
  connect teslausb
  report=$(pi_root report.sh)
  manifest=$(mktemp)
  at_exit "rm -f $manifest"
  log "Reading snapshot TOCs..."
  pi_root manifest.sh > "$manifest"

  model=$(report_value model "$report")
  board=$(board_support "$model")
  if [ "$board" = unsupported ]; then
    die "$model can't run Sentry USB (no USB gadget support or no Sentry USB build)"
  fi
  dev=$(report_value backingfiles_dev "$report")
  case $dev in
    "") die "no partition labeled backingfiles found, is teslausb fully set up?" ;;
    /dev/mmcblk*) layout=sd ;;
    *) layout=external ;;
  esac
  clips=$(filter_clips < "$manifest" | wc -l | tr -d ' ')
  clip_bytes=$(filter_clips < "$manifest" | awk -F'\t' '{ total += $2 } END { printf "%d", total }')
  encrypted=$(grep -c '^EncryptedClips/' "$manifest" || true)

  echo
  echo "Board:     $model"
  if [ "$board" = slow ]; then
    echo "           (works with Sentry USB, archives slower)"
  elif [ "$board" = unknown ]; then
    echo "           (not a board Sentry USB lists, check its README before continuing)"
  fi
  if [ "$layout" = sd ]; then
    echo "Storage:   SD card only ($dev)"
  else
    echo "Storage:   external drive ($dev)"
  fi
  echo "Snapshots: $(report_value snapshots "$report"), $clips clips ($(gb "$clip_bytes"))"
  media_bytes=0
  for name in cam music lightshow boombox; do
    bytes=$(report_value "${name}_bytes" "$report")
    conf_size=$(report_value "conf_$name" "$report")
    if [ "$bytes" -gt 0 ]; then
      echo "Image:     ${name}_disk.bin $(gb "$bytes") (config says ${conf_size:-unset})"
      if [ "$name" != cam ]; then
        media_bytes=$((media_bytes + bytes))
      fi
    fi
  done

  echo
  if [ "$encrypted" -gt 0 ]; then
    echo "Warning: $encrypted encrypted clips will be skipped (Sentry USB can't read them)."
  fi
  archive=$(report_value archive_system "$report")
  if [ -n "$archive" ] && [ "$archive" != none ]; then
    echo "Warning: archiving is set to $archive. Sentry USB keeps the setting and archives on its own schedule."
  fi
  ntp=$(report_value ntp_synced "$report")
  if [ "$ntp" != yes ]; then
    echo "Warning: the Pi's clock isn't synced (NTPSynchronized=$ntp)."
  fi

  echo
  if [ "$layout" = external ]; then
    echo "Steps (external drive, footage stays on the drive):"
    echo "  1. ./migrate prepare $HOST"
    echo "  2. Flash Sentry USB onto a NEW SD card. Keep the teslausb card as your rollback."
    echo "  3. Boot the Pi with the same drive attached and upload sentryusb.conf in the setup wizard."
    echo "  4. ./migrate finish USER@SENTRYUSB_HOST"
    return
  fi

  echo "Backup size: about $(gb $((clip_bytes + media_bytes))) (clips plus media images, an upper bound)"
  if [ -n "$dir" ]; then
    mkdir -p "$dir"
    free_bytes=$(( $(df -Pk "$dir" | awk 'NR == 2 { print $4 }') * 1024 ))
    echo "Free in $dir: $(gb "$free_bytes")"
    if [ "$free_bytes" -lt $((clip_bytes + media_bytes)) ]; then
      echo "Warning: $dir doesn't have enough free space."
    fi
  fi
  echo "The new SD card needs to be at least as large as the current one."
  echo
  echo "Steps (SD card only, footage goes through this computer):"
  echo "  1. ./migrate backup $HOST ${dir:-DIR}"
  echo "  2. ./migrate prepare $HOST"
  echo "  3. Flash Sentry USB onto a NEW SD card. Keep the teslausb card as your rollback."
  echo "  4. Boot the new card and upload sentryusb.conf in the setup wizard."
  echo "  5. ./migrate restore USER@SENTRYUSB_HOST ${dir:-DIR}"
  echo "  6. ./migrate finish USER@SENTRYUSB_HOST"
}
