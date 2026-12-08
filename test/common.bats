#!/usr/bin/env bats

setup() {
  . "$BATS_TEST_DIRNAME/../lib/common.sh"
  mkdir "$BATS_TEST_TMPDIR/bin"
  # Fake ssh records each argument on its own line and prints FAKE_ROLE for the role check.
  cat > "$BATS_TEST_TMPDIR/bin/ssh" <<FAKE
#!/bin/bash
printf '%s\n' "\$@" > "$BATS_TEST_TMPDIR/ssh.args"
if [ -n "\${FAKE_ROLE:-}" ]; then echo "\$FAKE_ROLE"; fi
FAKE
  chmod +x "$BATS_TEST_TMPDIR/bin/ssh"
  PATH="$BATS_TEST_TMPDIR/bin:$PATH"
  HOST=pi@example
}

last_ssh_arg() {
  tail -n 1 "$BATS_TEST_TMPDIR/ssh.args"
}

@test "pi_root without args adds no stray quotes" {
  pi_root report.sh
  [ "$(last_ssh_arg)" = "sudo -n bash /tmp/teslausb-migrate/report.sh " ]
}

@test "pi_root quotes args so they survive a remote shell" {
  pi_root pack.sh "RecentClips 2026-06-05" ""
  [ "$(last_ssh_arg)" = "sudo -n bash /tmp/teslausb-migrate/pack.sh RecentClips\ 2026-06-05 '' " ]
}

@test "exit hooks run newest first" {
  at_exit "echo one"
  at_exit "echo two"
  run run_exit_hooks
  [ "${lines[0]}" = two ]
  [ "${lines[1]}" = one ]
}

@test "a failing hook does not stop later hooks" {
  at_exit "echo first"
  at_exit "false"
  run run_exit_hooks
  [ "$status" -eq 0 ]
  [ "$output" = first ]
}

@test "report_value extracts a value" {
  [ "$(report_value cam_bytes "$(printf 'model=x\ncam_bytes=42\n')")" = 42 ]
}

@test "gb formats bytes" {
  [ "$(gb 12345678901)" = "12.3 GB" ]
}

@test "release_root is a no-op when nothing was installed" {
  ROOT_INSTALLED=0
  release_root
  [ ! -e "$BATS_TEST_TMPDIR/ssh.args" ]
}

@test "connect refuses restore and finish until Sentry USB setup has finished" {
  export FAKE_ROLE=unfinished
  run connect sentryusb
  [ "$status" -eq 1 ]
  [[ $output == *"setup on pi@example hasn't finished"* ]]
}

@test "connect refuses a teslausb command on a finished Sentry USB Pi" {
  export FAKE_ROLE=sentryusb
  run connect teslausb
  [ "$status" -eq 1 ]
  [[ $output == *"already running Sentry USB"* ]]
}

@test "connect refuses a Sentry USB command on a teslausb Pi" {
  export FAKE_ROLE=other
  run connect sentryusb
  [ "$status" -eq 1 ]
  [[ $output == *"isn't running Sentry USB"* ]]
}
