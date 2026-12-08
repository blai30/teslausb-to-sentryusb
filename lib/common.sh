# shellcheck shell=bash
# Local helpers for migrate. Must stay bash 3.2 compatible.

REMOTE_DIR=/tmp/teslausb-migrate
SSH_ARGS=(-o ServerAliveInterval=15)
HOST=""
EXIT_HOOKS=()
ROOT_INSTALLED=0

log() {
  printf '%s %s\n' "$(date +%H:%M:%S)" "$*" >&2
}

die() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

# Registers a command string to run when migrate exits, newest first.
at_exit() {
  EXIT_HOOKS+=("$1")
}

run_exit_hooks() {
  local i
  for ((i = ${#EXIT_HOOKS[@]} - 1; i >= 0; i--)); do
    # Hooks are command strings written by migrate itself.
    eval "${EXIT_HOOKS[i]}" || true
  done
}

pi() {
  ssh "${SSH_ARGS[@]}" -o BatchMode=yes "$HOST" "$@"
}

pi_tty() {
  ssh "${SSH_ARGS[@]}" -t "$HOST" "$@"
}

# Usage: pi_root SCRIPT [ARGS...]. Runs a pushed remote script as root.
pi_root() {
  local script=$1 quoted=""
  shift
  if [ $# -gt 0 ]; then
    quoted=$(printf '%q ' "$@")
  fi
  pi "sudo -n bash $REMOTE_DIR/$script $quoted"
}

# Usage: report_value KEY REPORT
report_value() {
  printf '%s\n' "$2" | sed -n "s/^$1=//p"
}

# Usage: gb BYTES
gb() {
  awk -v bytes="$1" 'BEGIN { printf "%.1f GB", bytes / 1e9 }'
}

push_remote() {
  tar -cf - -C "$ROOT/remote" . -C "$ROOT/lib" logic.sh \
    | pi "rm -rf $REMOTE_DIR && mkdir -p $REMOTE_DIR && tar -xf - -C $REMOTE_DIR"
}

ensure_root() {
  if pi sudo -n true 2> /dev/null; then
    return
  fi
  log "sudo on $HOST asks for a password. Enter it once to add a temporary passwordless sudo rule."
  # Set before the install so a dropped session still gets cleaned up.
  ROOT_INSTALLED=1
  pi_tty "sudo bash $REMOTE_DIR/sudoers.sh install" || die "could not set up sudo on $HOST"
  pi sudo -n true || die "passwordless sudo still isn't working on $HOST"
}

release_root() {
  if [ "$ROOT_INSTALLED" = 1 ]; then
    pi_root sudoers.sh remove || log "warning: remove /etc/sudoers.d/zz-teslausb-migrate on $HOST by hand"
    ROOT_INSTALLED=0
  fi
}

# Usage: connect teslausb|sentryusb
connect() {
  local want=$1 role
  # Sentry USB writes SENTRYUSB_SETUP_FINISHED when its setup wizard finishes.
  role=$(pi 'if [ -e /sentryusb/SENTRYUSB_SETUP_FINISHED ] || [ -e /boot/firmware/SENTRYUSB_SETUP_FINISHED ] || [ -e /boot/SENTRYUSB_SETUP_FINISHED ]; then
      echo sentryusb
    elif [ -d /opt/sentryusb ]; then
      echo unfinished
    else
      echo other
    fi') \
    || die "can't ssh to $HOST (pass -i KEY or set it up in ~/.ssh/config)"
  if [ "$want" = sentryusb ] && [ "$role" = unfinished ]; then
    die "Sentry USB setup on $HOST hasn't finished. Wait for the setup wizard to finish, then try again."
  fi
  if [ "$want" = sentryusb ] && [ "$role" != sentryusb ]; then
    die "$HOST isn't running Sentry USB. Run this command against the new Sentry USB Pi."
  fi
  if [ "$want" = teslausb ] && [ "$role" = sentryusb ]; then
    die "$HOST is already running Sentry USB. Run this command against the teslausb Pi."
  fi
  # A no-op until ensure_root installs the sudo rule.
  at_exit release_root
  push_remote
  ensure_root
}
