#!/usr/bin/env bats

setup() {
  # shellcheck source=lib/logic.sh
  . "$BATS_TEST_DIRNAME/../lib/logic.sh"
  tab=$(printf '\t')
}

@test "build_manifest keeps the largest copy and strips TeslaCam/" {
  run build_manifest <<EOT
snap-000001${tab}100${tab}TeslaCam/RecentClips/2026-05-24_15-26-15-front.mp4
snap-000002${tab}300${tab}TeslaCam/RecentClips/2026-05-24_15-26-15-front.mp4
snap-000003${tab}200${tab}TeslaCam/RecentClips/2026-05-24_15-26-15-front.mp4
EOT
  [ "$status" -eq 0 ]
  [ "$output" = "RecentClips/2026-05-24_15-26-15-front.mp4${tab}300${tab}snap-000002" ]
}

@test "build_manifest breaks size ties with the newest snapshot" {
  run build_manifest <<EOT
snap-000002${tab}100${tab}TeslaCam/SavedClips/2025-11-02_11-40-55/event.json
snap-000001${tab}100${tab}TeslaCam/SavedClips/2025-11-02_11-40-55/event.json
EOT
  [ "$output" = "SavedClips/2025-11-02_11-40-55/event.json${tab}100${tab}snap-000002" ]
}

@test "build_manifest ignores paths outside TeslaCam" {
  run build_manifest <<EOT
snap-000001${tab}5${tab}TeslaTrackMode/lap.mp4
snap-000001${tab}6${tab}TeslaCam/RecentClips/a-front.mp4
EOT
  [ "$output" = "RecentClips/a-front.mp4${tab}6${tab}snap-000001" ]
}

@test "build_manifest handles several paths across snapshots" {
  run build_manifest <<EOT
snap-000003${tab}50${tab}TeslaCam/SentryClips/e/b-back.mp4
snap-000001${tab}100${tab}TeslaCam/RecentClips/a-front.mp4
snap-000002${tab}70${tab}TeslaCam/SentryClips/e/b-back.mp4
snap-000002${tab}100${tab}TeslaCam/RecentClips/a-front.mp4
snap-000001${tab}9${tab}TeslaCam/SavedClips/f/c-left_repeater.mp4
EOT
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 3 ]
  [ "${lines[0]}" = "RecentClips/a-front.mp4${tab}100${tab}snap-000002" ]
  [ "${lines[1]}" = "SavedClips/f/c-left_repeater.mp4${tab}9${tab}snap-000001" ]
  [ "${lines[2]}" = "SentryClips/e/b-back.mp4${tab}70${tab}snap-000002" ]
}

@test "build_manifest prints nothing for empty input" {
  run build_manifest < /dev/null
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "filter_clips drops EncryptedClips and stray files" {
  run filter_clips <<EOT
EncryptedClips/x.mp4${tab}1${tab}snap-000001
RecentClips/a-front.mp4${tab}2${tab}snap-000001
SavedClips/e/b-back.mp4${tab}3${tab}snap-000001
SentryClips/e/c-back.mp4${tab}4${tab}snap-000001
TeslaTrackMode/d.mp4${tab}5${tab}snap-000001
README.txt${tab}6${tab}snap-000001
EOT
  [ "${#lines[@]}" -eq 4 ]
  [ "${lines[0]}" = "RecentClips/a-front.mp4${tab}2${tab}snap-000001" ]
  [ "${lines[3]}" = "TeslaTrackMode/d.mp4${tab}5${tab}snap-000001" ]
}

@test "chunk_paths groups by folder and date" {
  run chunk_paths <<EOT
RecentClips/2026-06-05_10-00-00-front.mp4${tab}1${tab}snap-000001
SavedClips/2025-11-02_11-40-55/2025-11-02_11-29-43-back.mp4${tab}2${tab}snap-000002
EOT
  [ "${lines[0]}" = "RecentClips 2026-06-05${tab}RecentClips/2026-06-05_10-00-00-front.mp4" ]
  [ "${lines[1]}" = "SavedClips/2025-11-02_11-40-55 2025-11-02${tab}SavedClips/2025-11-02_11-40-55/2025-11-02_11-29-43-back.mp4" ]
}

@test "local_sizes lists relative paths and byte sizes" {
  dir=$(mktemp -d)
  mkdir -p "$dir/RecentClips" "$dir/SavedClips/e"
  printf 'abc' > "$dir/RecentClips/a-front.mp4"
  printf 'hello' > "$dir/SavedClips/e/event.json"
  run local_sizes "$dir"
  rm -rf "$dir"
  [ "${lines[0]}" = "RecentClips/a-front.mp4${tab}3" ]
  [ "${lines[1]}" = "SavedClips/e/event.json${tab}5" ]
}

@test "local_sizes prints nothing for an empty folder" {
  dir=$(mktemp -d)
  run local_sizes "$dir"
  rmdir "$dir"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}
