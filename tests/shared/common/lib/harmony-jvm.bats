#!/usr/bin/env bats
load ../../../test_helper.bash

stub_jvm_vendor_dir() {
  # shellcheck disable=SC2329 # called by the launch and the integration options
  jvm::vendor_dir() {
    printf '%s' "${BATS_TEST_TMPDIR}/vendor-$1"
  }
}

stub_java() {
  cat > "${BATS_TEST_TMPDIR}/java" <<'RECORDER'
#!/usr/bin/env bash
printf '%s\0' "$0" "$@" > "$(dirname "$0")/java.arguments"
RECORDER
  chmod +x "${BATS_TEST_TMPDIR}/java"
}

@test "jvm::default_options: gives one trimmed element per option line when the file holds options, comments and blank lines" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-jvm
  local -a options
  printf '%s\n' "  -Xmx1g  " "# a comment" "" "   " "-Dpath=a b" > "${BATS_TEST_TMPDIR}/jvm.options"

  jvm::default_options "${BATS_TEST_TMPDIR}/jvm.options" options

  assert_equal "${#options[@]}" 2
  assert_equal "${options[0]}" -Xmx1g
  assert_equal "${options[1]}" "-Dpath=a b"
}

@test "jvm::hook_options: splits on blanks and keeps every other character literal when the hook carries quotes, dollars, globs and backslashes" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-jvm
  local -a tokens

  HARMONY_JVM_OPTS_EXTRA="-Da=\"x y\"	-Db=\$HOME -Dc=* -Dd=a\\b" jvm::hook_options tokens

  assert_equal "${#tokens[@]}" 5
  assert_equal "${tokens[0]}" "-Da=\"x"
  assert_equal "${tokens[1]}" "y\""
  assert_equal "${tokens[2]}" "-Db=\$HOME"
  assert_equal "${tokens[3]}" "-Dc=*"
  assert_equal "${tokens[4]}" "-Dd=a\\b"
}

@test "jvm::hook_options: gives no token when the hook is empty or unset" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-jvm
  local -a tokens

  tokens=(standing)
  HARMONY_JVM_OPTS_EXTRA="" jvm::hook_options tokens
  assert_equal "${#tokens[@]}" 0

  tokens=(standing)
  unset HARMONY_JVM_OPTS_EXTRA
  jvm::hook_options tokens
  assert_equal "${#tokens[@]}" 0
}

@test "jvm::integration_options: keeps a configured path as one element when the path holds a space, a non ASCII character and a quote" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-jvm
  stub_jvm_vendor_dir
  local -a options
  path="/etc/harmony ap/registro ñ'1.xml"

  HARMONY_LOGBACK_CONFIG_PATH="${path}" HARMONY_CONFIG_DIR=/etc/harmony-ap HARMONY_EXTENSION_DIR=/opt/extensions \
    jvm::integration_options ap options

  matches=0
  for element in "${options[@]}"; do
    [[ "${element}" != *"=${path}" ]] || matches=$(( matches + 1 ))
  done
  assert_equal "${matches}" 1
}

@test "jvm::integration_options: names the extension directory and then the vendor home in the extensions location" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-jvm
  stub_jvm_vendor_dir
  local -a options
  vendor_dir="$(jvm::vendor_dir ap)"

  HARMONY_LOGBACK_CONFIG_PATH=/etc/harmony-ap/logback.xml HARMONY_CONFIG_DIR=/etc/harmony-ap \
    HARMONY_EXTENSION_DIR=/opt/extensions jvm::integration_options ap options

  matches=0
  for element in "${options[@]}"; do
    [[ "${element}" != *"=/opt/extensions,${vendor_dir}" ]] || matches=$(( matches + 1 ))
  done
  assert_equal "${matches}" 1
}

@test "jvm::integration_options: refuses when the component is one it does not know" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-jvm
  stub_log

  HARMONY_LOGBACK_CONFIG_PATH=/etc/harmony-ap/logback.xml run jvm::integration_options nope options

  assert_failure
  assert_output --partial "unknown component 'nope'"
}

@test "jvm::default_options: refuses naming the file when the vendor file cannot be read" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-jvm
  stub_log
  stub_jvm_vendor_dir
  stub_java
  declare -a platform=()

  run jvm::default_options "${BATS_TEST_TMPDIR}/missing.options" options
  assert_failure
  assert_output --partial "vendor file not readable: ${BATS_TEST_TMPDIR}/missing.options"

  HARMONY_LOGBACK_CONFIG_PATH=/etc/harmony-smp/logback.xml HARMONY_LOG_DIR=/var/log/harmony-smp \
    run jvm::launch smp "${BATS_TEST_TMPDIR}/java" platform
  assert_failure
  assert_output --partial "vendor file not readable: ${BATS_TEST_TMPDIR}/vendor-smp/jvm.options"
  assert_file_not_exists "${BATS_TEST_TMPDIR}/java.arguments"
}

@test "jvm::launch: orders the vendor defaults, the hook, the integration flags, the platform arguments and the bootstrap when all are present" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-jvm
  stub_jvm_vendor_dir
  stub_java
  mkdir "${BATS_TEST_TMPDIR}/vendor-ap"
  printf '%s\n' -Xms1g "-Dvendor=a b" > "${BATS_TEST_TMPDIR}/vendor-ap/jvm.options"
  declare -a platform=("-Djava.io.tmpdir=/var/tmp/with space" -classpath /opt/bootstrap.jar)
  local -a integration
  HARMONY_LOGBACK_CONFIG_PATH=/etc/harmony-ap/logback.xml HARMONY_CONFIG_DIR=/etc/harmony-ap \
    HARMONY_EXTENSION_DIR=/opt/extensions jvm::integration_options ap integration
  expected=("${BATS_TEST_TMPDIR}/java" -Xms1g "-Dvendor=a b" -Dhook=1 -Dhook=2 "${integration[@]}" "${platform[@]}")

  HARMONY_JVM_OPTS_EXTRA="-Dhook=1 -Dhook=2" HARMONY_LOGBACK_CONFIG_PATH=/etc/harmony-ap/logback.xml \
    HARMONY_CONFIG_DIR=/etc/harmony-ap HARMONY_EXTENSION_DIR=/opt/extensions \
    run jvm::launch ap "${BATS_TEST_TMPDIR}/java" platform

  assert_success
  readarray -d '' -t vector < "${BATS_TEST_TMPDIR}/java.arguments"
  assert_equal "${#vector[@]}" "$(( ${#expected[@]} + 2 ))"
  for (( i = 0; i < ${#expected[@]}; i++ )); do
    assert_equal "${vector[i]}" "${expected[i]}"
  done
}

@test "jvm::launch: leaves no empty element when there is no hook" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-jvm
  stub_jvm_vendor_dir
  stub_java
  mkdir "${BATS_TEST_TMPDIR}/vendor-ap"
  printf '%s\n' -Xms1g > "${BATS_TEST_TMPDIR}/vendor-ap/jvm.options"
  declare -a platform=(-Djava.rmi.server.hostname=node-a)
  local -a integration
  HARMONY_LOGBACK_CONFIG_PATH=/etc/harmony-ap/logback.xml HARMONY_CONFIG_DIR=/etc/harmony-ap \
    HARMONY_EXTENSION_DIR=/opt/extensions jvm::integration_options ap integration
  expected=("${BATS_TEST_TMPDIR}/java" -Xms1g "${integration[@]}" "${platform[@]}")

  HARMONY_LOGBACK_CONFIG_PATH=/etc/harmony-ap/logback.xml HARMONY_CONFIG_DIR=/etc/harmony-ap \
    HARMONY_EXTENSION_DIR=/opt/extensions run jvm::launch ap "${BATS_TEST_TMPDIR}/java" platform

  assert_success
  readarray -d '' -t vector < "${BATS_TEST_TMPDIR}/java.arguments"
  assert_equal "${#vector[@]}" "$(( ${#expected[@]} + 2 ))"
  for (( i = 0; i < ${#expected[@]}; i++ )); do
    assert_equal "${vector[i]}" "${expected[i]}"
  done
}

@test "jvm::launch: takes the caller's array when its name equals one of the launch's own" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-jvm
  stub_jvm_vendor_dir
  stub_java
  mkdir "${BATS_TEST_TMPDIR}/vendor-ap"
  printf '%s\n' -Xms1g > "${BATS_TEST_TMPDIR}/vendor-ap/jvm.options"
  declare -a defaults=(-Dplatform.marker=1 -classpath /opt/bootstrap.jar)
  local -a integration
  HARMONY_LOGBACK_CONFIG_PATH=/etc/harmony-ap/logback.xml HARMONY_CONFIG_DIR=/etc/harmony-ap \
    HARMONY_EXTENSION_DIR=/opt/extensions jvm::integration_options ap integration
  expected=("${BATS_TEST_TMPDIR}/java" -Xms1g "${integration[@]}" "${defaults[@]}")

  HARMONY_LOGBACK_CONFIG_PATH=/etc/harmony-ap/logback.xml HARMONY_CONFIG_DIR=/etc/harmony-ap \
    HARMONY_EXTENSION_DIR=/opt/extensions run jvm::launch ap "${BATS_TEST_TMPDIR}/java" defaults

  assert_success
  readarray -d '' -t vector < "${BATS_TEST_TMPDIR}/java.arguments"
  assert_equal "${#vector[@]}" "$(( ${#expected[@]} + 2 ))"
  for (( i = 0; i < ${#expected[@]}; i++ )); do
    assert_equal "${vector[i]}" "${expected[i]}"
  done
}

@test "jvm::launch: refuses when the component, the executable or the platform array is missing" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-jvm
  stub_log
  stub_java

  run jvm::launch ap "${BATS_TEST_TMPDIR}/java"

  assert_failure
  assert_output --partial "missing component, java executable or platform array"
  assert_file_not_exists "${BATS_TEST_TMPDIR}/java.arguments"
}
