#!/usr/bin/env bats
load ../../../test_helper.bash

@test "harmony_log: delivers plain and structured stderr formats with no record in the caller's stdout" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-log
  local format

  for format in plain structured; do
    HARMONY_LOG_SHELL_FORMAT="${format}" HARMONY_LOG_SHELL_OUTPUT=stderr \
      run --separate-stderr harmony_log INFO test-node config-test 'record probe'
    assert_success
    assert_output ''
    assert_regex "${stderr}" 'record probe'
    case "${format}" in
      plain) assert_equal "${stderr}" 'config-test: record probe' ;;
      structured) assert_regex "${stderr}" 'INFO +\[test-node\] \[config-test\] - record probe$' ;;
      *) fail "Unexpected fixture format: ${format}" ;;
    esac
  done
}

@test "harmony_log: delivers JSON on stderr with no record in the caller's stdout" {
  command -v jq >/dev/null 2>&1 || skip 'JSON logger case requires jq'
  source components/shared/overlays/common/usr/lib/component/bin/harmony-log

  HARMONY_LOG_SHELL_FORMAT=json HARMONY_LOG_SHELL_OUTPUT=stderr \
    run --separate-stderr harmony_log INFO test-node config-test 'record probe'
  assert_success
  assert_output ''
  assert_regex "${stderr}" 'record probe'
  run jq -r '[.level, .node, .stage, .message] | join("|")' <<< "${stderr}"
  assert_success
  assert_output 'INFO|test-node|config-test|record probe'
}

@test "harmony_log: writes an independent file without using the caller's stdout" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-log

  HARMONY_LOG_SHELL_OUTPUT=file HARMONY_LOG_SHELL_PATH="${BATS_TEST_TMPDIR}/record" \
    run --separate-stderr harmony_log INFO test-node config-test 'file probe'
  assert_success
  assert_output ''
  assert_equal "${stderr}" ''
  run cat "${BATS_TEST_TMPDIR}/record"
  assert_success
  assert_output 'config-test: file probe'
}

@test "harmony_log: refuses its own stdout alias with an empty caller capture" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-log

  HARMONY_LOG_SHELL_OUTPUT=file HARMONY_LOG_SHELL_PATH=/dev/stdout \
    run --separate-stderr harmony_log INFO test-node config-test 'alias probe'
  assert_failure
  assert_output ''
  assert_regex "${stderr}" 'harmony-log: line [0-9]+:'
}

@test "harmony_log: dispatches syslog with the stage, priority and message" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-log
  logger() {
    printf '%s\n' "$@" > "${BATS_TEST_TMPDIR}/dispatch"
  }

  HARMONY_LOG_SHELL_OUTPUT=syslog \
    run --separate-stderr harmony_log WARN test-node config-test 'syslog probe'
  assert_success
  assert_output ''
  assert_equal "${stderr}" ''
  run cat "${BATS_TEST_TMPDIR}/dispatch"
  assert_success
  assert_output '-t
config-test
-p
user.warn
syslog probe'
}

@test "harmony_log: names the rejected destination and admitted values in both invocation forms" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-log
  local destination

  for destination in stdout unknown; do
    HARMONY_LOG_SHELL_OUTPUT="${destination}" \
      run --separate-stderr harmony_log INFO test-node config-test 'refusal probe'
    assert_failure 1
    assert_output ''
    assert_equal "${stderr}" "[ERROR] Unknown HARMONY_LOG_SHELL_OUTPUT: '${destination}' (expected stderr, syslog or file)"

    HARMONY_LOG_SHELL_OUTPUT="${destination}" run --separate-stderr "${BASH}" \
      components/shared/overlays/common/usr/lib/component/bin/harmony-log INFO test-node config-test 'refusal probe'
    assert_failure 1
    assert_output ''
    assert_equal "${stderr}" "[ERROR] Unknown HARMONY_LOG_SHELL_OUTPUT: '${destination}' (expected stderr, syslog or file)"
  done
}

@test "harmony_log: restores the caller's stdout after a sourced call" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-log
  local captured

  captured="$(harmony_log INFO test-node config-test 'scope probe' 2> "${BATS_TEST_TMPDIR}/record"
    printf '%s' caller-output)"

  assert_equal "${captured}" caller-output
  run cat "${BATS_TEST_TMPDIR}/record"
  assert_success
  assert_output 'config-test: scope probe'
}
