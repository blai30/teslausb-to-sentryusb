#!/usr/bin/env bats

setup() {
  . "$BATS_TEST_DIRNAME/../lib/common.sh"
  . "$BATS_TEST_DIRNAME/../lib/cmd-finish.sh"
  connect() { :; }
  calls=$BATS_TEST_TMPDIR/calls
  finish_status=0
  pi_root() {
    echo "$*" >> "$calls"
    if [ "$1" = finish.sh ]; then
      return "$finish_status"
    fi
  }
}

@test "finish reports success when every clip is linked" {
  run cmd_finish
  [ "$status" -eq 0 ]
  [[ $output == *"Migration finished"* ]]
}

@test "finish fails when the Pi reports missing links" {
  finish_status=1
  run cmd_finish
  [ "$status" -ne 0 ]
  [[ $output == *"finish failed or found unlinked clips"* ]]
  [ "$(tail -1 "$calls")" = "sudoers.sh remove" ]
}

@test "finish removes a sudo rule left behind by an earlier command" {
  # sudo worked without a password, so this run installed nothing.
  ROOT_INSTALLED=0
  cmd_finish
  [ "$(cat "$calls")" = "$(printf 'finish.sh\nsudoers.sh remove')" ]
  [ "$ROOT_INSTALLED" = 0 ]
}
