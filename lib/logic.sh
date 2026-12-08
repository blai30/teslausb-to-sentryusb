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
