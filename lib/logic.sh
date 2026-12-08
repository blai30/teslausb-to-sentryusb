# shellcheck shell=bash
# Pure text-processing functions used by migrate and by the scripts on the Pi.
# Must stay bash 3.2 compatible and avoid GNU-only tools.

# Clip folders the tool migrates. EncryptedClips is skipped (Sentry USB can't read it).
CLIP_FOLDERS='^(RecentClips|SavedClips|SentryClips|TeslaTrackMode)/'

# stdin: "snap<TAB>size<TAB>path" with the path relative to the image root.
# stdout: "path<TAB>size<TAB>snap" with the path relative to TeslaCam, one line per path.
# The largest copy wins. Ties go to the newest snapshot.
build_manifest() {
  awk -F'\t' '$3 ~ /^TeslaCam\// { path = $3; sub(/^TeslaCam\//, "", path); print path "\t" $2 "\t" $1 }' \
    | LC_ALL=C sort -t "$(printf '\t')" -k1,1 -k2,2n -k3,3 \
    | awk -F'\t' '$1 != prev && NR > 1 { print last } { prev = $1; last = $0 } END { if (NR) print last }'
}

# stdin: manifest. stdout: only the clip folders the tool migrates.
filter_clips() {
  awk -F'\t' -v folders="$CLIP_FOLDERS" '$1 ~ folders'
}

# stdin: manifest. stdout: "chunk<TAB>path", where chunk is the folder plus the first date in the path.
chunk_paths() {
  awk -F'\t' '{
    dir = $1
    sub(/\/[^\/]*$/, "", dir)
    date = ""
    if (match($1, /20[0-9][0-9]-[0-9][0-9]-[0-9][0-9]/)) date = substr($1, RSTART, RLENGTH)
    print dir " " date "\t" $1
  }'
}

# Usage: local_sizes DIR. stdout: "path<TAB>size" for every file under DIR.
local_sizes() {
  (cd "$1" && find . -type f -exec wc -c {} +) \
    | awk '{
        size = $1
        path = $0
        sub(/^[[:space:]]*[0-9]+[[:space:]]+/, "", path)
        if (path == "total") next
        sub(/^\.\//, "", path)
        print path "\t" size
      }' \
    | LC_ALL=C sort
}

# Usage: size_value KB. Prints a size Sentry USB parses exactly.
size_value() {
  if [ "$1" -eq 0 ]; then
    echo 0
  else
    echo "${1}K"
  fi
}

# Usage: map_conf CONF CAM_KB MUSIC_KB LIGHTSHOW_KB BOOMBOX_KB
# Prints a sentryusb.conf: teslausb keys carried over, the hostname key renamed,
# and the image sizes pinned to the real images (Sentry USB recreates any image whose size doesn't match).
map_conf() {
  awk '
    /^[[:space:]]*export[[:space:]]+(CAM_SIZE|MUSIC_SIZE|LIGHTSHOW_SIZE|BOOMBOX_SIZE|camsize|musicsize|lightshowsize|boomboxsize)=/ { next }
    /^[[:space:]]*export[[:space:]]+TESLAUSB_HOSTNAME=/ { sub(/TESLAUSB_HOSTNAME=/, "SENTRYUSB_HOSTNAME=") }
    { print }
  ' "$1"
  printf '\n# Image sizes pinned to the real teslausb images by teslausb-to-sentryusb.\n'
  printf 'export CAM_SIZE=%s\n' "$(size_value "$2")"
  printf 'export MUSIC_SIZE=%s\n' "$(size_value "$3")"
  printf 'export LIGHTSHOW_SIZE=%s\n' "$(size_value "$4")"
  printf 'export BOOMBOX_SIZE=%s\n' "$(size_value "$5")"
}

# Usage: board_support MODEL, where MODEL is /proc/device-tree/model.
# Boards without USB gadget support or without a Sentry USB build are unsupported.
board_support() {
  case $1 in
    *"Pi 4 Model"*|*"Pi 5 Model"*) echo supported ;;
    *"Zero 2 W"*|*"Pi 3 Model A Plus"*) echo slow ;;
    *"Pi 3 Model B"*|*"Pi 2 Model"*|*"Pi Model "*|*"Pi Zero"*) echo unsupported ;;
    *) echo unknown ;;
  esac
}

# Usage: recent_last_minutes MANIFEST MINUTES
# Prints the RecentClips paths (every camera) of the newest MINUTES one-minute clips.
recent_last_minutes() {
  local keyed stamps
  keyed=$(awk -F'\t' '$1 ~ /^RecentClips\/.*\.mp4$/ {
    stamp = $1
    sub(/^RecentClips\//, "", stamp)
    sub(/-[a-z_]+\.mp4$/, "", stamp)
    print stamp "\t" $1
  }' "$1")
  [ -n "$keyed" ] || return 0
  stamps=$(printf '%s\n' "$keyed" | cut -f1 | LC_ALL=C sort -u | tail -n "$2")
  awk -F'\t' 'NR == FNR { want[$0] = 1; next } $1 in want { print $2 }' \
    <(printf '%s\n' "$stamps") <(printf '%s\n' "$keyed")
}

# Usage: event_paths MANIFEST. Prints every SavedClips and SentryClips path.
event_paths() {
  awk -F'\t' '$1 ~ /^(SavedClips|SentryClips)\// { print $1 }' "$1"
}

# Usage: image_mib BYTES FILES. Size in MiB for a sparse snapshot image holding the files.
image_mib() {
  echo $(( ($1 + $2 * 131072) / 1048576 + 256 + 1 ))
}

# Usage: assign_slots BASE < snapshot names. Prints "snap<TAB>slot" with slots after BASE.
assign_slots() {
  awk -v base="$1" '{ printf "%s\t%d\n", $0, base + NR }'
}

# stdin: clip paths relative to TeslaCam. stdout: keys that match /mutable/TeslaCam links,
# where Sentry USB groups RecentClips into date folders.
clip_key() {
  awk '/^(RecentClips|SavedClips|SentryClips)\/.*\.mp4$/ {
    if ($0 ~ /^RecentClips\//) {
      count = split($0, part, "/")
      print "RecentClips/" part[count]
    } else {
      print
    }
  }'
}
