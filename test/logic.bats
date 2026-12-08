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

@test "size_value pins sizes in kilobytes and keeps 0 as 0" {
  [ "$(size_value 104857600)" = "104857600K" ]
  [ "$(size_value 0)" = "0" ]
}

@test "map_conf renames the hostname and pins image sizes" {
  conf=$(mktemp)
  cat > "$conf" <<'EOF'
export ARCHIVE_SYSTEM=none
export TESLAUSB_HOSTNAME=teslausb-car
export CAM_SIZE=40%
export camsize=30G
# export MUSIC_SIZE=4G
export SSID='home'
EOF
  run map_conf "$conf" 104857600 31457280 0 102400
  rm -f "$conf"
  [ "$status" -eq 0 ]
  [[ "$output" == *"export ARCHIVE_SYSTEM=none"* ]]
  [[ "$output" == *"export SENTRYUSB_HOSTNAME=teslausb-car"* ]]
  [[ "$output" != *"TESLAUSB_HOSTNAME"* ]]
  [[ "$output" != *"CAM_SIZE=40%"* ]]
  [[ "$output" != *"camsize"* ]]
  [[ "$output" == *"export SSID='home'"* ]]
  [[ "$output" == *"export CAM_SIZE=104857600K"* ]]
  [[ "$output" == *"export MUSIC_SIZE=31457280K"* ]]
  [[ "$output" == *"export LIGHTSHOW_SIZE=0"* ]]
  [[ "$output" == *"export BOOMBOX_SIZE=102400K"* ]]
}

@test "board_support classifies Raspberry Pi models" {
  [ "$(board_support 'Raspberry Pi 4 Model B Rev 1.4')" = supported ]
  [ "$(board_support 'Raspberry Pi 5 Model B Rev 1.0')" = supported ]
  [ "$(board_support 'Raspberry Pi Zero 2 W Rev 1.0')" = slow ]
  [ "$(board_support 'Raspberry Pi 3 Model A Plus Rev 1.0')" = slow ]
  [ "$(board_support 'Raspberry Pi 3 Model B Plus Rev 1.3')" = unsupported ]
  [ "$(board_support 'Raspberry Pi 3 Model B Rev 1.2')" = unsupported ]
  [ "$(board_support 'Raspberry Pi 2 Model B Rev 1.1')" = unsupported ]
  [ "$(board_support 'Raspberry Pi Zero W Rev 1.1')" = unsupported ]
  [ "$(board_support 'Raspberry Pi Model B Plus Rev 1.2')" = unsupported ]
  [ "$(board_support 'Radxa ROCK 4C+')" = unknown ]
}

@test "recent_last_minutes picks every camera of the newest timestamps" {
  manifest=$(mktemp)
  for stamp in 2026-11-21_11-20-37 2026-11-21_11-21-38 2026-11-21_11-22-38; do
    for camera in front back left_repeater; do
      printf 'RecentClips/%s-%s.mp4\t1\tsnap-000001\n' "$stamp" "$camera" >> "$manifest"
    done
  done
  printf 'RecentClips/-README_en.txt\t1\tsnap-000001\n' >> "$manifest"
  printf 'SavedClips/2026-11-21_11-30-00/2026-11-21_11-29-00-front.mp4\t1\tsnap-000001\n' >> "$manifest"
  run recent_last_minutes "$manifest" 2
  rm -f "$manifest"
  [ "${#lines[@]}" -eq 6 ]
  [[ "$output" != *"11-20-37"* ]]
  [[ "$output" == *"RecentClips/2026-11-21_11-22-38-left_repeater.mp4"* ]]
  [[ "$output" != *"SavedClips"* ]]
}

@test "recent_last_minutes prints nothing without RecentClips" {
  manifest=$(mktemp)
  printf 'SavedClips/e/a-front.mp4\t1\tsnap-000001\n' > "$manifest"
  run recent_last_minutes "$manifest" 60
  rm -f "$manifest"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "event_paths lists Saved and Sentry clips only" {
  manifest=$(mktemp)
  printf 'RecentClips/a-front.mp4\t1\tsnap-000001\nSavedClips/e/event.json\t2\tsnap-000001\nSentryClips/f/b-back.mp4\t3\tsnap-000002\n' > "$manifest"
  run event_paths "$manifest"
  rm -f "$manifest"
  [ "${#lines[@]}" -eq 2 ]
  [ "${lines[0]}" = "SavedClips/e/event.json" ]
  [ "${lines[1]}" = "SentryClips/f/b-back.mp4" ]
}

@test "image_mib adds slack, headroom and the partition offset" {
  [ "$(image_mib 0 0)" = "257" ]
  [ "$(image_mib 1048576000 8)" = "1258" ]
}

@test "assign_slots numbers snapshots after the base" {
  run assign_slots 219 <<'EOF'
snap-000013
snap-000014
EOF
  tab=$(printf '\t')
  [ "${lines[0]}" = "snap-000013${tab}220" ]
  [ "${lines[1]}" = "snap-000014${tab}221" ]
}

@test "clip_key collapses RecentClips date folders and keeps events" {
  run clip_key <<'EOF'
RecentClips/2026-05-24/2026-05-24_15-26-15-front.mp4
RecentClips/2026-05-24_15-26-15-back.mp4
SavedClips/2025-11-02_11-40-55/2025-11-02_11-29-43-back.mp4
SavedClips/2025-11-02_11-40-55/event.json
RecentClips/-README_en.txt
EOF
  [ "${#lines[@]}" -eq 3 ]
  [ "${lines[0]}" = "RecentClips/2026-05-24_15-26-15-front.mp4" ]
  [ "${lines[1]}" = "RecentClips/2026-05-24_15-26-15-back.mp4" ]
  [ "${lines[2]}" = "SavedClips/2025-11-02_11-40-55/2025-11-02_11-29-43-back.mp4" ]
}
