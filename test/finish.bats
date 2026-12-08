#!/usr/bin/env bats

setup() {
  . "$BATS_TEST_DIRNAME/../lib/common.sh"
  . "$BATS_TEST_DIRNAME/../lib/cmd-finish.sh"
  connect() { :; }
}

@test "finish reports success when every clip is linked" {
  pi_root() { return 0; }
  run cmd_finish
  [ "$status" -eq 0 ]
  [[ $output == *"Migration finished"* ]]
}

@test "finish fails when the Pi reports missing links" {
  pi_root() { return 1; }
  run cmd_finish
  [ "$status" -ne 0 ]
  [[ $output == *"finish failed or found unlinked clips"* ]]
}
