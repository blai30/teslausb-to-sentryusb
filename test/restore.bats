#!/usr/bin/env bats

setup() {
  # shellcheck source=lib/common.sh
  . "$BATS_TEST_DIRNAME/../lib/common.sh"
  # shellcheck source=lib/logic.sh
  . "$BATS_TEST_DIRNAME/../lib/logic.sh"
  # shellcheck source=lib/cmd-restore.sh
  . "$BATS_TEST_DIRNAME/../lib/cmd-restore.sh"
  set -o pipefail
  # Replace the ssh helpers after sourcing them. Called by cmd_restore.
  # shellcheck disable=SC2329
  connect() { echo connect >> "$calls"; }
  # shellcheck disable=SC2329
  pi_root() { stub_pi_root "$@"; }
  tab=$(printf '\t')
  dir=$BATS_TEST_TMPDIR/backup
  calls=$BATS_TEST_TMPDIR/calls
  : > "$calls"
  pi_highest=219
  pi_free_kb=999999999
  pi_total_kb=999999999
  refused_slot=""
  make_backup
}

# Two snapshots: snap-000003 and snap-000007 (original names), 80 RecentClips minutes in total.
make_backup() {
  local i path
  mkdir -p "$dir/state" "$dir/footage" "$dir/media/music"
  : > "$dir/state/manifest.tsv"
  for i in $(seq 0 39); do
    printf 'RecentClips/2026-05-24_15-%02d-00-front.mp4\t10\tsnap-000003\n' "$i" >> "$dir/state/manifest.tsv"
    printf 'RecentClips/2026-05-24_16-%02d-00-front.mp4\t10\tsnap-000007\n' "$i" >> "$dir/state/manifest.tsv"
  done
  printf 'SavedClips/2026-05-25_10-00-00/event.json\t5\tsnap-000003\n' >> "$dir/state/manifest.tsv"
  printf 'SentryClips/2026-05-26_01-00-00/a-back.mp4\t40\tsnap-000007\n' >> "$dir/state/manifest.tsv"
  while IFS="$tab" read -r path _; do
    mkdir -p "$dir/footage/$(dirname "$path")"
    : > "$dir/footage/$path"
  done < "$dir/state/manifest.tsv"
  echo song > "$dir/media/music/song.mp3"
  : > "$dir/state/backup-verified"
}

stub_pi_root() {
  local script=$1 step=${2:-}
  echo "$*" >> "$calls"
  case "$script $step" in
    "restore.sh start") printf 'highest=%s\nfree_kb=%s\ntotal_kb=%s\n' "$pi_highest" "$pi_free_kb" "$pi_total_kb" ;;
    "restore.sh snap-begin")
      if [ "$3" = "$refused_slot" ]; then
        return 75
      fi
      ;;
    "restore.sh snap-fill")
      tar -tf - | LC_ALL=C sort > "$BATS_TEST_TMPDIR/fill-$(grep -c '^restore.sh snap-fill' "$calls")"
      ;;
    "restore.sh snap-commit") cat > "$BATS_TEST_TMPDIR/commit-$3" ;;
    "restore.sh cam-fill") tar -tf - | LC_ALL=C sort > "$BATS_TEST_TMPDIR/cam-list"; echo "$3" > "$BATS_TEST_TMPDIR/cam-bytes" ;;
    "media.sh unpack") cat > /dev/null ;;
  esac
}

# Usage: expected_list SNAP. The sorted "path<TAB>size" list of one snapshot.
expected_list() {
  awk -F'\t' -v snap="$1" '$3 == snap { print $1 "\t" $2 }' "$dir/state/manifest.tsv" | LC_ALL=C sort
}

@test "restore refuses without a verified backup before connecting" {
  rm "$dir/state/backup-verified"
  run cmd_restore "$dir"
  [ "$status" -eq 1 ]
  [[ $output == *"no verified backup"* ]]
  [ ! -s "$calls" ]
}

@test "a full run rebuilds every snapshot, media and the car clips" {
  cmd_restore "$dir"
  run_exit_hooks
  grep -q '^restore.sh snap-begin 220 ' "$calls"
  grep -q '^restore.sh snap-begin 221 ' "$calls"
  [ "$(grep -c '^restore.sh snap-begin' "$calls")" -eq 2 ]
  [ "$(grep -c '^restore.sh snap-fill' "$calls")" -eq 2 ]
  [ "$(grep -c '^restore.sh snap-commit' "$calls")" -eq 2 ]
  [ "$(printf 'snap-000003\t220\nsnap-000007\t221\n')" = "$(cat "$dir/state/restore-slots.tsv")" ]
  [ "$(expected_list snap-000003)" = "$(cat "$BATS_TEST_TMPDIR/commit-220")" ]
  [ "$(expected_list snap-000007)" = "$(cat "$BATS_TEST_TMPDIR/commit-221")" ]
  [ "$(expected_list snap-000003 | cut -f1)" = "$(cat "$BATS_TEST_TMPDIR/fill-1")" ]
  grep -q '^media.sh unpack music' "$calls"
  grep -qxF "media music" "$dir/state/restore-done.txt"
  # 2 events plus the newest 60 RecentClips minutes (40 from snap-000007, 20 from snap-000003).
  [ "$(wc -l < "$BATS_TEST_TMPDIR/cam-list")" -eq 62 ]
  grep -qxF "SavedClips/2026-05-25_10-00-00/event.json" "$BATS_TEST_TMPDIR/cam-list"
  grep -qxF "RecentClips/2026-05-24_15-20-00-front.mp4" "$BATS_TEST_TMPDIR/cam-list"
  [ "$(grep -cxF "RecentClips/2026-05-24_15-19-00-front.mp4" "$BATS_TEST_TMPDIR/cam-list" || true)" -eq 0 ]
  [ "$(cat "$BATS_TEST_TMPDIR/cam-bytes")" -eq $((60 * 10 + 5 + 40)) ]
  [ "$(tail -1 "$calls")" = "restore.sh end" ]
}

@test "a rerun skips finished snapshots, media and cam" {
  cmd_restore "$dir"
  : > "$calls"
  cmd_restore "$dir"
  run_exit_hooks
  [ "$(grep -c '^restore.sh snap-begin' "$calls")" -eq 0 ]
  [ "$(grep -c '^media.sh' "$calls" || true)" -eq 0 ]
  [ "$(grep -c '^restore.sh cam-fill' "$calls" || true)" -eq 0 ]
  grep -qxF 'restore.sh end' "$calls"
}

@test "a rerun redoes only the snapshot that wasn't finished" {
  cmd_restore "$dir"
  grep -vxF snap-000007 "$dir/state/restore-done.txt" > "$BATS_TEST_TMPDIR/done"
  cp "$BATS_TEST_TMPDIR/done" "$dir/state/restore-done.txt"
  : > "$calls"
  cmd_restore "$dir"
  [ "$(grep -c '^restore.sh snap-begin' "$calls")" -eq 1 ]
  grep -q '^restore.sh snap-begin 221 ' "$calls"
}

@test "not enough free space dies before any snapshot is created" {
  pi_free_kb=1000
  run cmd_restore "$dir"
  [ "$status" -eq 1 ]
  [[ $output == *"needs about"* ]]
  [ "$(grep -c '^restore.sh snap-begin' "$calls" || true)" -eq 0 ]
}

@test "free space inside Sentry USB's reserve doesn't count" {
  # 330 GiB drive: Sentry USB keeps 10 GiB plus 10 GiB free. The restore itself needs about 1 GiB.
  pi_total_kb=$((330 * 1048576))
  pi_free_kb=$((20 * 1048576))
  run cmd_restore "$dir"
  [ "$status" -eq 1 ]
  [[ $output == *"plus the 20 GB Sentry USB keeps free, 2 GB short"* ]]
  [ "$(grep -c '^restore.sh snap-begin' "$calls" || true)" -eq 0 ]
  pi_free_kb=$((22 * 1048576))
  : > "$calls"
  cmd_restore "$dir"
  grep -q '^restore.sh snap-begin 220 ' "$calls"
}

@test "a rerun checks free space too" {
  cmd_restore "$dir"
  grep -vxF snap-000007 "$dir/state/restore-done.txt" > "$BATS_TEST_TMPDIR/done"
  cp "$BATS_TEST_TMPDIR/done" "$dir/state/restore-done.txt"
  pi_free_kb=1000
  : > "$calls"
  run cmd_restore "$dir"
  [ "$status" -eq 1 ]
  [[ $output == *"needs about"* ]]
  [ "$(grep -c '^restore.sh snap-begin' "$calls" || true)" -eq 0 ]
}

@test "an invalid report from the Pi dies" {
  pi_free_kb=lots
  run cmd_restore "$dir"
  [ "$status" -eq 1 ]
  [[ $output == *"invalid free space"* ]]
}

@test "a begun but unfinished snapshot reuses its recorded slot" {
  cmd_restore "$dir"
  grep -vxF snap-000007 "$dir/state/restore-done.txt" > "$BATS_TEST_TMPDIR/done"
  cp "$BATS_TEST_TMPDIR/done" "$dir/state/restore-done.txt"
  pi_highest=500
  : > "$calls"
  cmd_restore "$dir"
  [ "$(grep -c '^restore.sh snap-begin' "$calls")" -eq 1 ]
  grep -q '^restore.sh snap-begin 221 ' "$calls"
}

@test "a never begun snapshot gets a slot after the current highest" {
  printf 'snap-000003\t220\n' > "$dir/state/restore-slots.tsv"
  pi_highest=300
  cmd_restore "$dir"
  grep -q '^restore.sh snap-begin 220 ' "$calls"
  grep -q '^restore.sh snap-begin 301 ' "$calls"
  [ "$(printf 'snap-000003\t220\nsnap-000007\t301\n')" = "$(cat "$dir/state/restore-slots.tsv")" ]
}

@test "a slot that belongs to Sentry USB moves the snapshot to the next one" {
  refused_slot=220
  cmd_restore "$dir"
  grep -q '^restore.sh snap-begin 220 ' "$calls"
  grep -q '^restore.sh snap-begin 221 ' "$calls"
  grep -q '^restore.sh snap-begin 222 ' "$calls"
  [ "$(printf 'snap-000003\t221\nsnap-000007\t222\n')" = "$(cat "$dir/state/restore-slots.tsv")" ]
  [ -s "$BATS_TEST_TMPDIR/commit-221" ]
}

@test "the end step still runs when a snapshot fails" {
  # A separate bash with errexit on, like migrate itself. bats runs functions with errexit ignored.
  cat > "$BATS_TEST_TMPDIR/failing.sh" <<'SCRIPT'
set -euo pipefail
. "$ROOT/lib/common.sh"
. "$ROOT/lib/logic.sh"
. "$ROOT/lib/cmd-restore.sh"
connect() { :; }
pi_root() {
  echo "$*" >> "$calls"
  case "$1 $2" in
    "restore.sh start") printf 'highest=1\nfree_kb=999999999\ntotal_kb=999999999\n' ;;
    "restore.sh snap-begin")
      if [ "$3" = "$refused_slot" ]; then
        return 75
      fi
      ;;
    "restore.sh snap-fill")
      tar -tf - | LC_ALL=C sort > "$BATS_TEST_TMPDIR/fill-$(grep -c '^restore.sh snap-fill' "$calls")"
      ;;
    "restore.sh snap-commit") return 1 ;;
  esac
}
trap run_exit_hooks EXIT
cmd_restore "$dir"
SCRIPT
  run env ROOT="$BATS_TEST_DIRNAME/.." calls="$calls" dir="$dir" refused_slot= BATS_TEST_TMPDIR="$BATS_TEST_TMPDIR" bash "$BATS_TEST_TMPDIR/failing.sh"
  [ "$status" -ne 0 ]
  # The failure must come from the commit, not an earlier step.
  grep -q '^restore.sh snap-commit ' "$calls"
  [ "$(tail -1 "$calls")" = "restore.sh end" ]
  [ "$(grep -c '^restore.sh snap-begin 3' "$calls" || true)" -eq 0 ]
  [ "$(grep -cxF "snap-000003" "$dir/state/restore-done.txt" || true)" -eq 0 ]
}
