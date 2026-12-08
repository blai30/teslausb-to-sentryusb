# shellcheck shell=bash
# migrate restore: rebuild the teslausb snapshots, media, and car-visible clips on the Sentry USB Pi. Resumable.
# Restarts archiving on the Pi. Registered as an exit hook, so it only warns on failure.
restore_end_hook() {
  pi_root restore.sh end || log "warning: couldn't restart archiving on $HOST, rerun restore or reboot the Pi"
}

cmd_restore() {
  local dir=$1 state=$1/state manifest=$1/state/manifest.tsv slots=$1/state/restore-slots.tsv done_file=$1/state/restore-done.txt
  local report highest free_kb total_kb reserve_kb short_kb need_kb media_kb snap slot list bytes files start name car_list car_bytes attempt status mib
  [ -f "$state/backup-verified" ] || die "$dir has no verified backup, run backup first"
  connect sentryusb
  # Registered before start so a half-finished start still restarts archiving.
  at_exit restore_end_hook
  report=$(pi_root restore.sh start)
  highest=$(report_value highest "$report")
  free_kb=$(report_value free_kb "$report")
  total_kb=$(report_value total_kb "$report")
  case $highest in '' | *[!0-9]*) die "the Pi reported an invalid highest snapshot number: '$highest'" ;; esac
  case $free_kb in '' | *[!0-9]*) die "the Pi reported an invalid free space value: '$free_kb'" ;; esac
  case $total_kb in '' | *[!0-9]*) die "the Pi reported an invalid drive size: '$total_kb'" ;; esac
  touch "$done_file" "$slots"

  car_list=$state/car-clips.txt
  car_bytes=0
  if ! grep -qxF "cam" "$done_file"; then
    { event_paths "$manifest"; recent_last_minutes "$manifest" 60; } > "$car_list"
    car_bytes=$(awk -F'\t' 'FILENAME == ARGV[1] { want[$0] = 1; next } $1 in want { total += $2 } END { printf "%d", total }' "$car_list" "$manifest")
  fi

  # Only the work that's left counts: unfinished snapshots, media, and the car clips, plus a 1 GiB margin.
  need_kb=$(awk -F'\t' -v extra="$car_bytes" 'FILENAME == ARGV[1] { finished[$0] = 1; next } !($3 in finished) { total += $2 + 131072 } END { printf "%d", (total + extra) / 1024 + 1048576 }' "$done_file" "$manifest")
  for name in music lightshow boombox; do
    if [ -d "$dir/media/$name" ] && ! grep -qxF "media $name" "$done_file"; then
      media_kb=$(du -sk "$dir/media/$name" | cut -f1)
      need_kb=$((need_kb + media_kb))
    fi
  done
  # Sentry USB deletes the oldest snapshots until 10 GiB plus 1/33 of the drive is free.
  reserve_kb=$((10485760 + total_kb / 33))
  short_kb=$((need_kb + reserve_kb - free_kb))
  if [ "$short_kb" -ge 0 ]; then
    die "the Sentry USB drive has $((free_kb / 1048576)) GB free, the rest of the restore needs about $((need_kb / 1048576)) GB plus the $((reserve_kb / 1048576)) GB Sentry USB keeps free, $((short_kb / 1048576 + 1)) GB short"
  fi

  cut -f3 "$manifest" | LC_ALL=C sort -u > "$state/restore-snaps.txt"
  list=$state/restore-list.tsv
  while IFS= read -r snap <&3; do
    if grep -qxF "$snap" "$done_file"; then
      continue
    fi
    start=$SECONDS
    awk -F'\t' -v snap="$snap" '$3 == snap { print $1 "\t" $2 }' "$manifest" | LC_ALL=C sort > "$list"
    bytes=$(awk -F'\t' '{ total += $2 } END { printf "%d", total }' "$list")
    files=$(wc -l < "$list" | tr -d ' ')
    mib=$(image_mib "$bytes" "$files")
    slot=$(awk -F'\t' -v snap="$snap" '$1 == snap { print $2 }' "$slots")
    if [ -z "$slot" ]; then
      # Sentry USB numbers its snapshots after the highest one, so go past both it and our own.
      slot=$(awk -F'\t' -v base="$highest" '$2 > base { base = $2 } END { print base + 1 }' "$slots")
    fi
    attempt=0
    while true; do
      # Record the slot before snap-begin so a rerun after a crash reuses it.
      { awk -F'\t' -v snap="$snap" '$1 != snap' "$slots"; printf '%s\t%d\n' "$snap" "$slot"; } > "$slots.tmp"
      mv "$slots.tmp" "$slots"
      status=0
      pi_root restore.sh snap-begin "$slot" "$mib" < /dev/null || status=$?
      [ "$status" -ne 0 ] || break
      [ "$status" -eq 75 ] || die "snap-begin failed for $snap with status $status"
      attempt=$((attempt + 1))
      [ "$attempt" -le 5 ] || die "couldn't find a free snapshot slot for $snap after 5 tries"
      log "$(printf 'snap-%06d' "$slot") belongs to Sentry USB, trying $(printf 'snap-%06d' $((slot + 1)))"
      slot=$((slot + 1))
    done
    cut -f1 "$list" | COPYFILE_DISABLE=1 tar -cf - --no-xattrs -C "$dir/footage" -T - | pi_root restore.sh snap-fill
    pi_root restore.sh snap-commit "$slot" < "$list"
    echo "$snap" >> "$done_file"
    log "Rebuilt $snap as $(printf 'snap-%06d' "$slot"): $files clips in $((SECONDS - start))s"
  done 3< "$state/restore-snaps.txt"

  for name in music lightshow boombox; do
    if [ ! -d "$dir/media/$name" ] || grep -qxF "media $name" "$done_file"; then
      continue
    fi
    COPYFILE_DISABLE=1 tar -cf - --no-xattrs -C "$dir/media/$name" . | pi_root media.sh unpack "$name"
    echo "media $name" >> "$done_file"
    log "Restored ${name}_disk.bin contents"
  done

  if ! grep -qxF "cam" "$done_file"; then
    log "Copying $(wc -l < "$car_list" | tr -d ' ') event and recent clips into the cam disk for the car..."
    COPYFILE_DISABLE=1 tar -cf - --no-xattrs -C "$dir/footage" -T "$car_list" | pi_root restore.sh cam-fill "$car_bytes"
    echo "cam" >> "$done_file"
  fi
  log "Restore complete. Run ./migrate finish $HOST next."
}
