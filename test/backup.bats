#!/usr/bin/env bats

setup() {
  # shellcheck source=lib/common.sh
  . "$BATS_TEST_DIRNAME/../lib/common.sh"
  # shellcheck source=lib/logic.sh
  . "$BATS_TEST_DIRNAME/../lib/logic.sh"
  # shellcheck source=lib/cmd-backup.sh
  . "$BATS_TEST_DIRNAME/../lib/cmd-backup.sh"
  set -o pipefail
  # Replace the ssh helpers after sourcing them. Called by cmd_backup.
  # shellcheck disable=SC2329
  connect() { :; }
  # shellcheck disable=SC2329
  pi_root() { stub_pi_root "$@"; }
  tab=$(printf '\t')
  dest=$BATS_TEST_TMPDIR/backup
  pack_calls=$BATS_TEST_TMPDIR/pack-calls
  : > "$pack_calls"
  wrong_size_path=""
  fail_path=""

  cat > "$BATS_TEST_TMPDIR/manifest.tsv" <<EOT
RecentClips/2026-05-24_15-26-15-front.mp4${tab}10${tab}snap-000001
RecentClips/2026-05-24_15-27-15-front.mp4${tab}20${tab}snap-000002
SavedClips/2026-05-25_10-00-00/2026-05-25_09-59-00-front.mp4${tab}30${tab}snap-000002
SavedClips/2026-05-25_10-00-00/event.json${tab}5${tab}snap-000002
SentryClips/2026-05-26_01-00-00/2026-05-26_00-59-00-back.mp4${tab}40${tab}snap-000003
EncryptedClips/2026-05-26/secret.mp4${tab}50${tab}snap-000003
EOT
}



stub_pi_root() {
  local script=$1
  shift
  case $script in
    manifest.sh) cat "$BATS_TEST_TMPDIR/manifest.tsv" ;;
    report.sh) printf 'music_bytes=1\nlightshow_bytes=0\nboombox_bytes=0\n' ;;
    pack.sh) fake_pack ;;
    media.sh) fake_media "$@" ;;
  esac
}

# Reads snap-N/mnt/TeslaCam/<path> lines and tars fake files of the manifest's sizes.
fake_pack() {
  local root line path size failed=0
  echo call >> "$pack_calls"
  root=$(mktemp -d "$BATS_TEST_TMPDIR/pack.XXXXXX")
  while IFS= read -r line; do
    path=${line#snap-*/mnt/TeslaCam/}
    size=$(awk -F'\t' -v path="$path" '$1 == path { print $2 }' "$BATS_TEST_TMPDIR/manifest.tsv")
    if [ "$path" = "$fail_path" ]; then
      failed=1
    fi
    if [ "$path" = "$wrong_size_path" ]; then
      size=$((size + 1))
    fi
    mkdir -p "$root/$(dirname "$path")"
    head -c "$size" /dev/zero > "$root/$path"
  done
  if [ "$failed" -eq 1 ]; then
    return 1
  fi
  tar -cf - -C "$root" .
}

# Usage: fake_media pack NAME
fake_media() {
  local root
  root=$(mktemp -d "$BATS_TEST_TMPDIR/media.XXXXXX")
  echo song > "$root/song.mp3"
  tar -cf - -C "$root" .
}

# Runs cmd_backup in a separate bash with errexit on, like migrate itself. bats runs functions with errexit ignored.
run_backup_strict() {
  export BATS_TEST_TMPDIR pack_calls wrong_size_path fail_path
  export -f stub_pi_root fake_pack fake_media
  run bash -c 'set -euo pipefail
    . "$1/lib/common.sh"
    . "$1/lib/logic.sh"
    . "$1/lib/cmd-backup.sh"
    connect() { :; }
    pi_root() { stub_pi_root "$@"; }
    cmd_backup "$2"' _ "$BATS_TEST_DIRNAME/.." "$dest"
}

@test "a full backup copies every clip and verifies it" {
  run cmd_backup "$dest"
  [ "$status" -eq 0 ]
  [ -f "$dest/state/backup-verified" ]
  [ "$(wc -c < "$dest/footage/RecentClips/2026-05-24_15-27-15-front.mp4")" -eq 20 ]
  [ "$(wc -c < "$dest/footage/SavedClips/2026-05-25_10-00-00/event.json")" -eq 5 ]
  [ -f "$dest/footage/SentryClips/2026-05-26_01-00-00/2026-05-26_00-59-00-back.mp4" ]
  [ -f "$dest/media/music/song.mp3" ]
  [ ! -e "$dest/media/lightshow" ]
  grep -qxF "media music" "$dest/state/done.txt"
}

@test "a second run skips finished chunks" {
  cmd_backup "$dest"
  first=$(wc -l < "$pack_calls")
  [ "$first" -eq 3 ]
  run cmd_backup "$dest"
  [ "$status" -eq 0 ]
  [ "$(wc -l < "$pack_calls")" -eq "$first" ]
  [ -f "$dest/state/backup-verified" ]
}

@test "a rerun only copies the chunk that was missing" {
  cmd_backup "$dest"
  grep -vxF "SentryClips/2026-05-26_01-00-00 2026-05-26" "$dest/state/done.txt" > "$BATS_TEST_TMPDIR/done" || true
  cp "$BATS_TEST_TMPDIR/done" "$dest/state/done.txt"
  rm -rf "$dest/footage/SentryClips"
  : > "$pack_calls"
  run cmd_backup "$dest"
  [ "$status" -eq 0 ]
  [ "$(wc -l < "$pack_calls")" -eq 1 ]
  [ -f "$dest/footage/SentryClips/2026-05-26_01-00-00/2026-05-26_00-59-00-back.mp4" ]
}

@test "EncryptedClips is excluded" {
  run cmd_backup "$dest"
  [ "$status" -eq 0 ]
  [ ! -e "$dest/footage/EncryptedClips" ]
  [ "$(grep -c EncryptedClips "$dest/state/manifest.tsv" || true)" -eq 0 ]
}

@test "a size mismatch fails and leaves no backup-verified" {
  wrong_size_path=SavedClips/2026-05-25_10-00-00/event.json
  run_backup_strict
  [ "$status" -eq 1 ]
  [[ $output == *"Rerun backup"* ]]
  [ ! -e "$dest/state/backup-verified" ]
  [ -s "$dest/state/mismatch.txt" ]
}

@test "a failed chunk isn't recorded and a rerun finishes it" {
  # The first chunk fails, so nothing after its copy may run.
  fail_path=RecentClips/2026-05-24_15-26-15-front.mp4
  run_backup_strict
  [ "$status" -ne 0 ]
  [ "$(wc -l < "$pack_calls")" -eq 1 ]
  [ ! -s "$dest/state/done.txt" ]
  [ ! -e "$dest/state/mismatch.txt" ]
  [ ! -e "$dest/state/backup-verified" ]
  fail_path=""
  run_backup_strict
  [ "$status" -eq 0 ]
  [ -f "$dest/state/backup-verified" ]
}

@test "a mismatched chunk is forgotten and only it is copied again" {
  wrong_size_path=SavedClips/2026-05-25_10-00-00/event.json
  run_backup_strict
  [ "$status" -eq 1 ]
  [[ $output == *"Rerun backup"* ]]
  [ "$(grep -cxF "SavedClips/2026-05-25_10-00-00 2026-05-25" "$dest/state/done.txt" || true)" -eq 0 ]
  grep -qxF "SentryClips/2026-05-26_01-00-00 2026-05-26" "$dest/state/done.txt"
  wrong_size_path=""
  : > "$pack_calls"
  run cmd_backup "$dest"
  [ "$status" -eq 0 ]
  [ "$(wc -l < "$pack_calls")" -eq 1 ]
  [ -f "$dest/state/backup-verified" ]
}

@test "a clip added since the last run is copied by a rerun" {
  cmd_backup "$dest"
  printf 'RecentClips/2026-05-24_15-28-15-front.mp4	15	snap-000004
' >> "$BATS_TEST_TMPDIR/manifest.tsv"
  run_backup_strict
  [ "$status" -eq 1 ]
  [[ $output == *"Rerun backup"* ]]
  [ ! -e "$dest/state/backup-verified" ]
  run cmd_backup "$dest"
  [ "$status" -eq 0 ]
  [ "$(wc -c < "$dest/footage/RecentClips/2026-05-24_15-28-15-front.mp4")" -eq 15 ]
  [ -f "$dest/state/backup-verified" ]
}

@test "an extra local file outside the manifest doesn't block verification" {
  cmd_backup "$dest"
  echo old > "$dest/footage/RecentClips/pruned.mp4"
  run cmd_backup "$dest"
  [ "$status" -eq 0 ]
  [[ $output == *"1 local files aren't in the current manifest"* ]]
  [ -f "$dest/state/backup-verified" ]
}
