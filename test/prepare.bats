#!/usr/bin/env bats

setup() {
  . "$BATS_TEST_DIRNAME/../lib/common.sh"
  . "$BATS_TEST_DIRNAME/../lib/logic.sh"
  . "$BATS_TEST_DIRNAME/../lib/cmd-prepare.sh"
  cd "$BATS_TEST_TMPDIR"
  HOST=pi@example
  REPORT=$'cam_bytes=1073741824\nmusic_bytes=2147483648\nlightshow_bytes=1048576\nboombox_bytes=0'
  connect() { :; }
  release_root() { echo released >> release.log; }
  pi_root() { stub_pi_root "$@"; }
}

stub_pi_root() {
  case $1 in
    report.sh) printf '%s\n' "$REPORT" ;;
    prepare.sh)
      if [ "$2" = conf ]; then
        printf 'export ARCHIVE_PASSWORD=secret\nexport CAM_SIZE=1\n'
      else
        echo shutdown >> release.log
      fi
      ;;
  esac
}

# Runs cmd_prepare in a separate bash with errexit on, like migrate itself. bats runs functions with errexit ignored.
run_prepare_strict() {
  export REPORT
  export -f stub_pi_root
  run bash -c 'set -euo pipefail
    . "$1/lib/common.sh"
    . "$1/lib/logic.sh"
    . "$1/lib/cmd-prepare.sh"
    connect() { :; }
    pi_root() { stub_pi_root "$@"; }
    HOST=pi@example
    trap run_exit_hooks EXIT
    cmd_prepare' _ "$BATS_TEST_DIRNAME/.."
}

@test "prepare writes a pinned sentryusb.conf and leaves the sudo rule to the Pi" {
  ROOT_INSTALLED=1
  cmd_prepare
  grep -q '^export CAM_SIZE=1048576K$' sentryusb.conf
  grep -q '^export MUSIC_SIZE=2097152K$' sentryusb.conf
  grep -q '^export BOOMBOX_SIZE=0$' sentryusb.conf
  [ "$(grep -c '^export CAM_SIZE=' sentryusb.conf)" -eq 1 ]
  [ "$(cat release.log)" = shutdown ]
  [ "$ROOT_INSTALLED" = 0 ]
  [ -z "$(ls sentryusb.conf.* 2> /dev/null)" ]
  ls -l sentryusb.conf >&3
}

@test "prepare replaces an older looser config with mode 600" {
  echo old > sentryusb.conf
  chmod 644 sentryusb.conf
  run cmd_prepare
  [ "$status" -eq 0 ]
  [[ "$output" == *"Replacing existing"* ]]
  [ "$(grep -c '^old$' sentryusb.conf || true)" -eq 0 ]
  ls -l sentryusb.conf >&3
  if [[ "$(uname -s)" != MINGW* ]]; then
    [ "$(stat -c %a sentryusb.conf 2> /dev/null || stat -f %Lp sentryusb.conf)" = 600 ]
  fi
}

@test "prepare refuses a zero cam size" {
  REPORT=$'cam_bytes=0\nmusic_bytes=1\nlightshow_bytes=1\nboombox_bytes=1'
  run_prepare_strict
  [ "$status" -ne 0 ]
  [[ "$output" == *"refusing to write CAM_SIZE=0"* ]]
  [ ! -e sentryusb.conf ]
}

@test "prepare refuses an empty or non-numeric size" {
  REPORT=$'cam_bytes=1\nmusic_bytes=\nlightshow_bytes=1\nboombox_bytes=1'
  run_prepare_strict
  [ "$status" -ne 0 ]
  [[ "$output" == *"bad music_bytes value: ''"* ]]
  REPORT=$'cam_bytes=1x\nmusic_bytes=1\nlightshow_bytes=1\nboombox_bytes=1'
  run_prepare_strict
  [ "$status" -ne 0 ]
  [[ "$output" == *"bad cam_bytes value: '1x'"* ]]
  [ ! -e sentryusb.conf ]
}

@test "prepare warns and keeps the sudo rule when the shutdown command fails" {
  pi_root() {
    case $1 in
      report.sh) printf '%s\n' "$REPORT" ;;
      prepare.sh) [ "$2" = conf ] && return 0; return 255 ;;
    esac
  }
  ROOT_INSTALLED=1
  cmd_prepare 2> warning.log
  [ "$ROOT_INSTALLED" = 1 ]
  grep -q "couldn't confirm the shutdown started" warning.log
  [ "$(grep -c "Wait for the green LED" warning.log || true)" -eq 0 ]
}
