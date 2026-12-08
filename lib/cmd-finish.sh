# shellcheck shell=bash
# migrate finish: get every snapshot linked on the Sentry USB Pi and verify the links.
cmd_finish() {
  local linked=yes
  connect sentryusb
  pi_root finish.sh || linked=no
  # Always remove the sudo rule, even one an earlier command failed to clean up.
  # shellcheck disable=SC2034 # read by release_root in common.sh
  ROOT_INSTALLED=1
  release_root
  if [ "$linked" = yes ]; then
    log "Migration finished. Every clip in every snapshot has a working link."
  else
    die "finish failed or found unlinked clips, see the output above"
  fi
}
