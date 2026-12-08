# shellcheck shell=bash
# migrate finish: relink every snapshot on the Sentry USB Pi and verify the links.
cmd_finish() {
  connect sentryusb
  if pi_root finish.sh; then
    log "Migration finished. Every clip in every snapshot has a working link."
  else
    die "some clips aren't linked, see the counts above"
  fi
}
