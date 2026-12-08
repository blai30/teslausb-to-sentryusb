#!/bin/bash
# stdin: "snap-N/mnt/TeslaCam/<path>" lines. stdout: a tar of those files with paths relative to TeslaCam.
# shellcheck source=remote/lib.sh
. "$(dirname "$0")/lib.sh"
require_teslausb

tar -cf - -C /backingfiles/snapshots --transform 's,^snap-[0-9]*/mnt/TeslaCam/,,' -T -
