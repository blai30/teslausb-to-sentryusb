# shellcheck shell=bash
# migrate backup: copy every clip and the media images from the teslausb Pi to DIR. Resumable.
cmd_backup() {
  local dir=$1 state=$1/state report chunk start name missing extra count
  connect teslausb
  mkdir -p "$state" "$dir/footage" "$dir/media"
  touch "$state/done.txt"
  rm -f "$state/backup-verified"

  # Rebuild every run: teslausb keeps recording and pruning snapshots.
  log "Building the manifest from every snapshot..."
  pi_root manifest.sh | filter_clips > "$state/manifest.tsv.tmp"
  mv "$state/manifest.tsv.tmp" "$state/manifest.tsv"
  log "Manifest: $(wc -l < "$state/manifest.tsv" | tr -d ' ') clips"

  chunk_paths < "$state/manifest.tsv" > "$state/chunks.tsv"
  while IFS= read -r chunk <&3; do
    if grep -qxF "$chunk" "$state/done.txt"; then
      continue
    fi
    start=$SECONDS
    awk -F'\t' -v chunk="$chunk" 'NR == FNR { if ($1 == chunk) want[$2] = 1; next } $1 in want { print $3 "/mnt/TeslaCam/" $1 }' \
      "$state/chunks.tsv" "$state/manifest.tsv" \
      | pi_root pack.sh \
      | tar -xf - -C "$dir/footage"
    echo "$chunk" >> "$state/done.txt"
    log "Copied $chunk in $((SECONDS - start))s"
  done 3< <(cut -f1 "$state/chunks.tsv" | LC_ALL=C sort -u)

  report=$(pi_root report.sh)
  for name in music lightshow boombox; do
    if [ "$(report_value "${name}_bytes" "$report")" -eq 0 ] || grep -qxF "media $name" "$state/done.txt"; then
      continue
    fi
    rm -rf "${dir:?}/media/$name"
    mkdir -p "$dir/media/$name"
    pi_root media.sh pack "$name" < /dev/null | tar -xf - -C "$dir/media/$name"
    echo "media $name" >> "$state/done.txt"
    log "Copied ${name}_disk.bin contents"
  done

  log "Checking every file size against the manifest..."
  cut -f1,2 "$state/manifest.tsv" | LC_ALL=C sort > "$state/expected.tsv"
  local_sizes "$dir/footage" > "$state/actual.tsv"

  # Extra local files (for example clips teslausb pruned) are fine, restore only reads manifest paths.
  extra=$(awk -F'	' 'NR == FNR { known[$1] = 1; next } !($1 in known)' "$state/expected.tsv" "$state/actual.tsv" | wc -l | tr -d ' ')
  if [ "$extra" -gt 0 ]; then
    log "$extra local files aren't in the current manifest, they'll be ignored"
  fi

  # Manifest lines with no identical path and size locally: missing or the wrong size.
  LC_ALL=C comm -23 "$state/expected.tsv" "$state/actual.tsv" > "$state/mismatch.txt"
  count=$(wc -l < "$state/mismatch.txt" | tr -d ' ')
  if [ "$count" -gt 0 ]; then
    # Forget the chunks holding those files so a rerun copies them again.
    missing=$(awk -F'	' 'NR == FNR { bad[$1] = 1; next } $2 in bad { print $1 }' "$state/mismatch.txt" "$state/chunks.tsv" | LC_ALL=C sort -u)
    printf '%s
' "$missing" > "$state/redo.txt"
    grep -vxF -f "$state/redo.txt" "$state/done.txt" > "$state/done.txt.tmp" || true
    mv "$state/done.txt.tmp" "$state/done.txt"
    die "$count clips are missing or the wrong size (see $state/mismatch.txt). Rerun backup to copy them again."
  fi
  touch "$state/backup-verified"
  log "Backup verified: $(wc -l < "$state/manifest.tsv" | tr -d ' ') clips in $dir"
}
