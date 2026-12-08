# shellcheck shell=bash
# migrate finish: get every snapshot linked on the Sentry USB Pi and verify the links.
cmd_finish() {
  connect sentryusb
  if pi_root finish.sh; then
    log "Migration finished. Every clip in every snapshot has a working link."
  else
    die "finish failed or found unlinked clips, see the output above"
  fi
}
