#!/usr/bin/env bats

migrate="$BATS_TEST_DIRNAME/../migrate"

@test "--help prints usage and exits 0" {
  run bash "$migrate" --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"Usage: migrate"* ]]
}

@test "no arguments prints usage and exits 2" {
  run bash "$migrate"
  [ "$status" -eq 2 ]
  [[ "$output" == *"Usage: migrate"* ]]
}

@test "unknown command exits 2" {
  run bash "$migrate" frobnicate pi@example
  [ "$status" -eq 2 ]
}

@test "backup without DIR fails before connecting" {
  run bash "$migrate" backup pi@example
  [ "$status" -eq 1 ]
  [[ "$output" == *"backup needs a DIR"* ]]
}

@test "-i without a value fails" {
  run bash "$migrate" check pi@example -i
  [ "$status" -ne 0 ]
  [[ "$output" == *"-i needs a key file"* ]]
}

@test "unknown option exits 2" {
  run bash "$migrate" check pi@example -x
  [ "$status" -eq 2 ]
}
