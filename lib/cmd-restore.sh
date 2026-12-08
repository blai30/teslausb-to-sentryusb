# shellcheck shell=bash
# migrate restore: rebuild the teslausb snapshots, media, and car-visible clips on the Sentry USB Pi. Resumable.
cmd_restore() {
  local dir=$1 state=$1/state manifest=$1/state/manifest.tsv report highest free_kb need_kb media_kb snap slot list bytes files start name car_list car_bytes
  [ -f "$state/backup-verified" ] || die "$dir has no verified backup, run backup first"
  connect sentryusb
  # Registered before start so a half-finished start still restarts archiving.
  at_exit "pi_root restore.sh end"
  report=$(pi_root restore.sh start)
  highest=$(report_value highest "$report")
  free_kb=$(report_value free_kb "$report")

  media_kb=$(du -sk "$dir/media" | cut -f1)
  need_kb=$(awk -F'\t' '{ total += $2 + 131072 } END { printf "%d", total / 1024 }' "$manifest")
  need_kb=$((need_kb + media_kb))
  if [ ! -f "$state/restore-done.txt" ] && [ "$need_kb" -ge "$free_kb" ]; then
    die "the Sentry USB drive has $((free_kb / 1048576)) GB free, the backup needs about $((need_kb / 1048576)) GB"
  fi
  touch "$state/restore-done.txt"

  if [ ! -s "$state/restore-slots.tsv" ]; then
    cut -f3 "$manifest" | LC_ALL=C sort -u | assign_slots "$highest" > "$state/restore-slots.tsv"
  fi
  list=$state/restore-list.tsv
  while IFS=$'\t' read -r snap slot <&3; do
    if grep -qxF "$snap" "$state/restore-done.txt"; then
      continue
    fi
    start=$SECONDS
    awk -F'\t' -v snap="$snap" '$3 == snap { print $1 "\t" $2 }' "$manifest" | LC_ALL=C sort > "$list"
    bytes=$(awk -F'\t' '{ total += $2 } END { printf "%d", total }' "$list")
    files=$(wc -l < "$list" | tr -d ' ')
    pi_root restore.sh snap-begin "$slot" "$(image_mib "$bytes" "$files")" < /dev/null
    cut -f1 "$list" | tar -cf - -C "$dir/footage" -T - | pi_root restore.sh snap-fill
    pi_root restore.sh snap-commit "$slot" < "$list"
    echo "$snap" >> "$state/restore-done.txt"
    log "Rebuilt $snap as $(printf 'snap-%06d' "$slot"): $files clips in $((SECONDS - start))s"
  done 3< "$state/restore-slots.tsv"

  for name in music lightshow boombox; do
    if [ ! -d "$dir/media/$name" ] || grep -qxF "media $name" "$state/restore-done.txt"; then
      continue
    fi
    tar -cf - -C "$dir/media/$name" . | pi_root media.sh unpack "$name"
    echo "media $name" >> "$state/restore-done.txt"
    log "Restored ${name}_disk.bin contents"
  done

  if ! grep -qxF "cam" "$state/restore-done.txt"; then
    car_list=$state/car-clips.txt
    { event_paths "$manifest"; recent_last_minutes "$manifest" 60; } > "$car_list"
    car_bytes=$(awk -F'\t' 'NR == FNR { want[$0] = 1; next } $1 in want { total += $2 } END { printf "%d", total }' "$car_list" "$manifest")
    log "Copying $(wc -l < "$car_list" | tr -d ' ') event and recent clips into the cam disk for the car..."
    tar -cf - -C "$dir/footage" -T "$car_list" | pi_root restore.sh cam-fill "$car_bytes"
    echo "cam" >> "$state/restore-done.txt"
  fi
  log "Restore complete. Run ./migrate finish $HOST next."
}
