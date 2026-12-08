# shellcheck shell=bash
# migrate backup: copy every clip and the media images from the teslausb Pi to DIR. Resumable.
cmd_backup() {
  local dir=$1 state=$1/state report chunk start name expected actual
  connect teslausb
  mkdir -p "$state" "$dir/footage" "$dir/media"
  touch "$state/done.txt"
  rm -f "$state/backup-verified"

  if [ ! -s "$state/manifest.tsv" ]; then
    log "Building the manifest from every snapshot..."
    pi_root manifest.sh | filter_clips > "$state/manifest.tsv.tmp"
    mv "$state/manifest.tsv.tmp" "$state/manifest.tsv"
  fi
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
  expected=$(cut -f1,2 "$state/manifest.tsv" | LC_ALL=C sort)
  actual=$(local_sizes "$dir/footage")
  if [ "$expected" != "$actual" ]; then
    diff <(printf '%s\n' "$expected") <(printf '%s\n' "$actual") > "$state/mismatch.txt" || true
    die "backup doesn't match the manifest, see $state/mismatch.txt (rerun backup to retry)"
  fi
  touch "$state/backup-verified"
  log "Backup verified: $(wc -l < "$state/manifest.tsv" | tr -d ' ') clips in $dir"
}
