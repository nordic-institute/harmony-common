#!/usr/bin/env bats
# shellcheck extended-analysis=local # the full analysis is slow here
load ../../../test_helper.bash

seed_translate_rows() {
  local name
  var_order=(HARMONY_T_DIRECT HARMONY_T_INVERTED HARMONY_T_PREFIXED HARMONY_T_DURATION HARMONY_T_MAPPED HARMONY_T_MULTI HARMONY_T_REENCODE HARMONY_T_SECRET HARMONY_T_PLAIN HARMONY_T_PAYLOAD)
  for name in "${var_order[@]}"; do
    catalog_names["${name}"]=1
  done
  ini_vars[HARMONY_T_DIRECT:translate]="Direct up.direct"
  ini_vars[HARMONY_T_INVERTED:translate]="Inverted up.inverted"
  ini_vars[HARMONY_T_PREFIXED:translate]="Prefixed file:// up.prefixed"
  ini_vars[HARMONY_T_DURATION:translate]="Duration up.duration"
  ini_vars[HARMONY_T_DURATION:duration.unit]=s
  ini_vars[HARMONY_T_MAPPED:translate]="MappedValue smtps:true smtp:false up.mapped"
  ini_vars[HARMONY_T_MULTI:translate]="MultiTarget up.multi.one up.multi.two"
  ini_vars[HARMONY_T_REENCODE:translate]="Reencode up.reencode"
  ini_vars[HARMONY_T_REENCODE:list.sep]=","
  ini_vars[HARMONY_T_REENCODE:list.upstreamsep]="|"
  ini_vars[HARMONY_T_SECRET:translate]="Direct up.secret"
  ini_vars[HARMONY_T_SECRET:type]=secret
  ini_vars[HARMONY_T_PAYLOAD:type]=string
}

@test "discard_reserved_inputs: unsets every reserved name when the environment carries one" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  var_order=(HARMONY_T_INDEX HARMONY_T_PLAIN)
  ini_vars[HARMONY_T_INDEX:reserved]=true
  HARMONY_T_INDEX=stale
  HARMONY_T_PLAIN=kept

  collect_reserved_names
  discard_reserved_inputs

  assert_equal "${HARMONY_T_INDEX-unset}" unset
  assert_equal "${HARMONY_T_PLAIN}" kept
}

@test "snapshot_input_environment: classes a known name derived when the wrapper declared it and operator otherwise" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  derived_decls=(HARMONY_T_NODE)
  catalog_names[HARMONY_T_KNOWN]=1
  catalog_names[HARMONY_T_SECRET]=1
  legacy_names[HARMONY_T_OLD]=1

  HARMONY_T_NODE=node-a HARMONY_T_KNOWN=known HARMONY_T_SECRET_FILE=/run/secret HARMONY_T_OLD=old \
    snapshot_input_environment

  assert_equal "${env_class[HARMONY_T_NODE]}" derived
  assert_equal "${env_origin[HARMONY_T_NODE]}" wrapper
  assert_equal "${env_class[HARMONY_T_KNOWN]}" operator
  assert_equal "${env_origin[HARMONY_T_KNOWN]}" env
  assert_equal "${env_class[HARMONY_T_SECRET_FILE]}" operator
  assert_equal "${env_origin[HARMONY_T_SECRET_FILE]}" env
  assert_equal "${env_class[HARMONY_T_OLD]}" operator
  assert_equal "${env_origin[HARMONY_T_OLD]}" env
}

@test "snapshot_input_environment: refuses naming every such name when a HARMONY_ name is outside the catalog" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  stub_log
  catalog_names[HARMONY_T_KNOWN]=1

  HARMONY_T_UNKNOWN=x HARMONY_T_KNOWN_EXTRA=y run snapshot_input_environment

  assert_failure
  assert_output --partial "Unknown HARMONY_ variable(s) for this component: HARMONY_T_KNOWN_EXTRA HARMONY_T_UNKNOWN."
}

@test "load_file_companions: publishes the pointer and reads nothing from the file when a secret has a companion" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  stub_log
  catalog_names[HARMONY_T_SECRET]=1
  ini_vars[HARMONY_T_SECRET:type]=secret
  file="${BATS_TEST_TMPDIR}/secret.password"

  printf '%s\n' one-line > "${file}"
  HARMONY_T_SECRET_FILE="${file}" load_file_companions
  assert_equal "${emit_buffer[HARMONY_T_SECRET_FILE]}" "${file}"
  assert_equal "${HARMONY_T_SECRET-unset}" unset

  printf '%s\n' $'first\tline' $'\tsecond line' > "${file}"
  HARMONY_T_SECRET_FILE="${file}" load_file_companions
  assert_equal "${emit_buffer[HARMONY_T_SECRET_FILE]}" "${file}"
  assert_equal "${HARMONY_T_SECRET-unset}" unset
}

@test "load_file_companions: discards the platform's pointer when the operator sets the value" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  stub_log
  catalog_names[HARMONY_T_SECRET]=1
  ini_vars[HARMONY_T_SECRET:type]=secret
  printf '%s\n' from-platform > "${BATS_TEST_TMPDIR}/secret.password"
  HARMONY_T_SECRET=from-operator
  HARMONY_T_SECRET_FILE="${BATS_TEST_TMPDIR}/secret.password"
  env_class[HARMONY_T_SECRET_FILE]=derived
  emit_buffer[HARMONY_T_SECRET_FILE]="${BATS_TEST_TMPDIR}/secret.password"

  load_file_companions 2> "${BATS_TEST_TMPDIR}/log"

  assert_equal "${HARMONY_T_SECRET}" from-operator
  assert_equal "${HARMONY_T_SECRET_FILE-unset}" unset
  assert_equal "${env_class[HARMONY_T_SECRET_FILE]-absent}" absent
  assert_equal "${emit_buffer[HARMONY_T_SECRET_FILE]-absent}" absent
  assert_file_contains "${BATS_TEST_TMPDIR}/log" "HARMONY_T_SECRET is set by the operator"
}

@test "load_file_companions: refuses when the operator set both the secret and its companion" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  stub_log
  catalog_names[HARMONY_T_SECRET]=1
  ini_vars[HARMONY_T_SECRET:type]=secret
  file="${BATS_TEST_TMPDIR}/secret.password"
  printf '%s\n' pw > "${file}"

  HARMONY_T_SECRET=pw HARMONY_T_SECRET_FILE="${file}" run load_file_companions
  assert_failure
  assert_output --partial "Conflicting sources for HARMONY_T_SECRET: bare variable and HARMONY_T_SECRET_FILE are both set"

  HARMONY_T_SECRET="" HARMONY_T_SECRET_FILE="${file}" run load_file_companions
  assert_failure
  assert_output --partial "Conflicting sources for HARMONY_T_SECRET: bare variable and HARMONY_T_SECRET_FILE are both set"
}

@test "load_file_companions: refuses when the companion's row is not secret" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  stub_log
  catalog_names[HARMONY_T_PLAIN]=1
  ini_vars[HARMONY_T_PLAIN:type]=string
  printf '%s\n' value > "${BATS_TEST_TMPDIR}/plain"

  HARMONY_T_PLAIN_FILE="${BATS_TEST_TMPDIR}/plain" run load_file_companions

  assert_failure
  assert_output --partial "HARMONY_T_PLAIN_FILE: the _FILE companion is reserved for secret-typed variables"
}

@test "apply_legacy_compat: fills the target and records the old name as its origin when a renamed name is set" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  stub_log
  legacy_names[HARMONY_T_OLD]=1
  ini_legacy[HARMONY_T_OLD:action]=rename
  ini_legacy[HARMONY_T_OLD:target]=HARMONY_T_NEW

  HARMONY_T_OLD="old value" apply_legacy_compat 2> "${BATS_TEST_TMPDIR}/log"

  assert_equal "${HARMONY_T_NEW}" "old value"
  assert_equal "${env_class[HARMONY_T_NEW]}" legacy
  assert_equal "${env_origin[HARMONY_T_NEW]}" HARMONY_T_OLD
  assert_file_contains "${BATS_TEST_TMPDIR}/log" "HARMONY_T_OLD has been renamed to HARMONY_T_NEW. Auto-translated."
}

@test "apply_legacy_compat: keeps the target when the operator set it beside the old name" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  stub_log
  legacy_names[HARMONY_T_OLD]=1
  ini_legacy[HARMONY_T_OLD:action]=rename
  ini_legacy[HARMONY_T_OLD:target]=HARMONY_T_TARGET

  HARMONY_T_TARGET=mine
  HARMONY_T_OLD=theirs apply_legacy_compat 2> "${BATS_TEST_TMPDIR}/log"
  assert_equal "${HARMONY_T_TARGET}" mine
  assert_file_contains "${BATS_TEST_TMPDIR}/log" "HARMONY_T_OLD and HARMONY_T_TARGET are both set. Using HARMONY_T_TARGET."

  HARMONY_T_TARGET=""
  HARMONY_T_OLD=theirs apply_legacy_compat 2> "${BATS_TEST_TMPDIR}/log"
  assert_equal "${HARMONY_T_TARGET}" ""
  assert_file_contains "${BATS_TEST_TMPDIR}/log" "HARMONY_T_OLD and HARMONY_T_TARGET are both set. Using HARMONY_T_TARGET."
}

@test "apply_legacy_compat: proceeds when two aliases of one target carry the same value" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  stub_log
  legacy_names[HARMONY_T_OLD_A]=1
  ini_legacy[HARMONY_T_OLD_A:action]=rename
  ini_legacy[HARMONY_T_OLD_A:target]=HARMONY_T_NEW
  legacy_names[HARMONY_T_OLD_B]=1
  ini_legacy[HARMONY_T_OLD_B:action]=rename
  ini_legacy[HARMONY_T_OLD_B:target]=HARMONY_T_NEW

  HARMONY_T_OLD_A=same HARMONY_T_OLD_B=same apply_legacy_compat 2> "${BATS_TEST_TMPDIR}/log"

  assert_equal "${HARMONY_T_NEW}" same
  assert_equal "${env_origin[HARMONY_T_NEW]}" HARMONY_T_OLD_A
  assert_file_contains "${BATS_TEST_TMPDIR}/log" "HARMONY_T_OLD_B and HARMONY_T_OLD_A both rename to HARMONY_T_NEW and carry the same value"
}

@test "apply_legacy_compat: refuses when two aliases of one target differ" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  stub_log
  legacy_names[HARMONY_T_OLD_A]=1
  ini_legacy[HARMONY_T_OLD_A:action]=rename
  ini_legacy[HARMONY_T_OLD_A:target]=HARMONY_T_NEW
  legacy_names[HARMONY_T_OLD_B]=1
  ini_legacy[HARMONY_T_OLD_B:action]=rename
  ini_legacy[HARMONY_T_OLD_B:target]=HARMONY_T_NEW

  HARMONY_T_OLD_A=one HARMONY_T_OLD_B=two run apply_legacy_compat

  assert_failure
  assert_output --partial "HARMONY_T_OLD_B and HARMONY_T_OLD_A both rename to HARMONY_T_NEW but carry different values"
}

@test "apply_legacy_compat: refuses naming the successor when a name whose meaning changed is set" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  stub_log
  legacy_names[HARMONY_T_OLD]=1
  ini_legacy[HARMONY_T_OLD:action]=refuse
  ini_legacy[HARMONY_T_OLD:target]=HARMONY_T_NEW

  HARMONY_T_OLD=value run apply_legacy_compat

  assert_failure
  assert_output --partial "HARMONY_T_OLD cannot be auto-translated (semantics changed). Investigate HARMONY_T_NEW."
}

@test "normalize_typed: rewrites a duration to its canonical form when the grammar accepts it" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  ini_vars[HARMONY_T_DURATION:duration.unit]=s

  HARMONY_T_DURATION=30s normalize_typed HARMONY_T_DURATION duration
  assert_equal "${emit_buffer[HARMONY_T_DURATION]-absent}" absent

  HARMONY_T_DURATION=08s normalize_typed HARMONY_T_DURATION duration
  assert_equal "${emit_buffer[HARMONY_T_DURATION]}" 8s

  HARMONY_T_DURATION="30 s" normalize_typed HARMONY_T_DURATION duration
  assert_equal "${emit_buffer[HARMONY_T_DURATION]}" 30s

  HARMONY_T_DURATION=" 45s " normalize_typed HARMONY_T_DURATION duration
  assert_equal "${emit_buffer[HARMONY_T_DURATION]}" 45s

  HARMONY_T_DURATION=000s normalize_typed HARMONY_T_DURATION duration
  assert_equal "${emit_buffer[HARMONY_T_DURATION]}" 0s
}

@test "normalize_typed: leaves the value untouched when it is the row's special value" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  ini_vars[HARMONY_T_DURATION:duration.unit]=ms
  ini_vars[HARMONY_T_DURATION:duration.special]=-1

  HARMONY_T_DURATION=-1 normalize_typed HARMONY_T_DURATION duration

  assert_equal "${emit_buffer[HARMONY_T_DURATION]-absent}" absent
}

@test "normalize_typed: emits the normalised value only when it differs from the given one" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  env_emit_class=default
  env_class[HARMONY_T_BOOL]=operator
  env_class[HARMONY_T_SIZE]=operator
  env_class[HARMONY_T_PATH]=operator
  env_class[HARMONY_T_ENUM]=operator
  env_class[HARMONY_T_LIST]=operator
  ini_vars[HARMONY_T_ENUM:enum.case]=upper
  ini_vars[HARMONY_T_LIST:list.case]=lower

  HARMONY_T_BOOL=true normalize_typed HARMONY_T_BOOL bool
  assert_equal "${emit_buffer[HARMONY_T_BOOL]-absent}" absent
  HARMONY_T_BOOL=Yes normalize_typed HARMONY_T_BOOL bool
  assert_equal "${emit_buffer[HARMONY_T_BOOL]}" true
  assert_equal "${env_class[HARMONY_T_BOOL]}" operator

  HARMONY_T_SIZE=1024 normalize_typed HARMONY_T_SIZE bytesize
  assert_equal "${emit_buffer[HARMONY_T_SIZE]-absent}" absent
  HARMONY_T_SIZE=1KiB normalize_typed HARMONY_T_SIZE bytesize
  assert_equal "${emit_buffer[HARMONY_T_SIZE]}" 1024
  assert_equal "${env_class[HARMONY_T_SIZE]}" operator

  HARMONY_T_PATH=/data normalize_typed HARMONY_T_PATH path
  assert_equal "${emit_buffer[HARMONY_T_PATH]-absent}" absent
  HARMONY_T_PATH=/data// normalize_typed HARMONY_T_PATH path
  assert_equal "${emit_buffer[HARMONY_T_PATH]}" /data
  assert_equal "${env_class[HARMONY_T_PATH]}" operator

  HARMONY_T_ENUM=PKCS12 normalize_typed HARMONY_T_ENUM enum
  assert_equal "${emit_buffer[HARMONY_T_ENUM]-absent}" absent
  HARMONY_T_ENUM=pkcs12 normalize_typed HARMONY_T_ENUM enum
  assert_equal "${emit_buffer[HARMONY_T_ENUM]}" PKCS12
  assert_equal "${env_class[HARMONY_T_ENUM]}" operator

  HARMONY_T_LIST=tlsv1.2,tlsv1.3 normalize_typed HARMONY_T_LIST list
  assert_equal "${emit_buffer[HARMONY_T_LIST]-absent}" absent
  HARMONY_T_LIST=TLSv1.2,TLSv1.3 normalize_typed HARMONY_T_LIST list
  assert_equal "${emit_buffer[HARMONY_T_LIST]}" tlsv1.2,tlsv1.3
  assert_equal "${env_class[HARMONY_T_LIST]}" operator
}

@test "normalize_typed: refuses naming the variable and the value when a duration is outside the grammar" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  stub_log
  ini_vars[HARMONY_T_DURATION:duration.unit]=s

  HARMONY_T_DURATION=1.5s run normalize_typed HARMONY_T_DURATION duration
  assert_failure
  assert_output --partial "Invalid HARMONY_T_DURATION: '1.5s'"

  HARMONY_T_DURATION=-1s run normalize_typed HARMONY_T_DURATION duration
  assert_failure
  assert_output --partial "Invalid HARMONY_T_DURATION: '-1s'"

  HARMONY_T_DURATION=+1s run normalize_typed HARMONY_T_DURATION duration
  assert_failure
  assert_output --partial "Invalid HARMONY_T_DURATION: '+1s'"

  HARMONY_T_DURATION=30 run normalize_typed HARMONY_T_DURATION duration
  assert_failure
  assert_output --partial "Invalid HARMONY_T_DURATION: '30'"

  HARMONY_T_DURATION=3S run normalize_typed HARMONY_T_DURATION duration
  assert_failure
  assert_output --partial "Invalid HARMONY_T_DURATION: '3S'"

  HARMONY_T_DURATION=1h30m run normalize_typed HARMONY_T_DURATION duration
  assert_failure
  assert_output --partial "Invalid HARMONY_T_DURATION: '1h30m'"

  HARMONY_T_DURATION="30  s" run normalize_typed HARMONY_T_DURATION duration
  assert_failure
  assert_output --partial "Invalid HARMONY_T_DURATION: '30  s'"

  HARMONY_T_DURATION="1 0s" run normalize_typed HARMONY_T_DURATION duration
  assert_failure
  assert_output --partial "Invalid HARMONY_T_DURATION: '1 0s'"

  HARMONY_T_DURATION="thirty seconds" run normalize_typed HARMONY_T_DURATION duration
  assert_failure
  assert_output --partial "Invalid HARMONY_T_DURATION: 'thirty seconds'"
}

@test "normalize_typed: refuses when the consumer's unit cannot hold the duration" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  stub_log

  ini_vars[HARMONY_T_DURATION:duration.unit]=d
  HARMONY_T_DURATION=25h run normalize_typed HARMONY_T_DURATION duration
  assert_failure
  assert_output --partial "Invalid HARMONY_T_DURATION: '25h' is not a whole number of d, the unit its consumer takes."

  ini_vars[HARMONY_T_DURATION:duration.unit]=s
  HARMONY_T_DURATION=9223372036854775807m run normalize_typed HARMONY_T_DURATION duration
  assert_failure
  assert_output --partial "Invalid HARMONY_T_DURATION: '9223372036854775807m' is not a whole number of s, the unit its consumer takes."

  HARMONY_T_DURATION=9223372036854775808s run normalize_typed HARMONY_T_DURATION duration
  assert_failure
  assert_output --partial "Invalid HARMONY_T_DURATION: '9223372036854775808s' exceeds the supported duration magnitude."
}

@test "normalize_typed: refuses when the value is not one its type admits" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  stub_log

  HARMONY_T_VALUE=maybe run normalize_typed HARMONY_T_VALUE bool
  assert_failure
  assert_output --partial "Invalid boolean value for HARMONY_T_VALUE: 'maybe'"

  HARMONY_T_VALUE=-1 run normalize_typed HARMONY_T_VALUE integer
  assert_failure
  assert_output --partial "Invalid HARMONY_T_VALUE: '-1' (expected a non-negative integer)."

  HARMONY_T_VALUE=blue run normalize_typed HARMONY_T_VALUE colour
  assert_failure
  assert_output --partial "HARMONY_T_VALUE: unknown type 'colour'"
}

@test "validate_enum_membership: refuses listing the set when the value is outside the row's set" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  stub_log
  ini_vars[HARMONY_T_ENGINE:enum.values]="mysql mariadb"

  HARMONY_T_ENGINE=oracle run normalize_typed HARMONY_T_ENGINE enum

  assert_failure
  assert_output --partial "Invalid HARMONY_T_ENGINE: 'oracle' (expected one of: mysql, mariadb)"
}

@test "resolve_variable_blocks: expands a default to another variable's value when the default references it" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  var_order=(HARMONY_T_BASE HARMONY_T_DEPENDANT)
  catalog_names[HARMONY_T_BASE]=1
  catalog_names[HARMONY_T_DEPENDANT]=1
  var_position[HARMONY_T_BASE]=0
  var_position[HARMONY_T_DEPENDANT]=1
  ini_vars[HARMONY_T_DEPENDANT:default]="\${HARMONY_T_BASE}/security"

  resolve_variable_blocks
  assert_equal "${HARMONY_T_DEPENDANT-unset}" unset

  ini_vars[HARMONY_T_BASE:default]=/var/lib/t
  HARMONY_T_BASE=/data resolve_variable_blocks
  assert_equal "${HARMONY_T_DEPENDANT}" /data/security
}

@test "resolve_variable_blocks: publishes an empty value when the row's default is empty" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  var_order=(HARMONY_T_ZONE)
  catalog_names[HARMONY_T_ZONE]=1
  ini_vars[HARMONY_T_ZONE:default]=""

  resolve_variable_blocks

  assert_equal "${HARMONY_T_ZONE-unset}" ""
  assert_equal "${env_class[HARMONY_T_ZONE]}" default
}

@test "run_computes: fails at the first compute that fails and runs none after it" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  compute_order=(t_first t_second)
  ini_computes[t_first:fn]=t_first_compute
  ini_computes[t_second:fn]=t_second_compute
  ran=()
  # shellcheck disable=SC2329 # started by run_computes
  t_first_compute() {
    ran+=(first)
    return 1
  }
  # shellcheck disable=SC2329 # started by run_computes
  t_second_compute() {
    ran+=(second)
  }

  computes_status=0
  run_computes || computes_status=$?

  assert_equal "${computes_status}" 1
  assert_equal "${ran[*]}" first
}

@test "compare_quantities: orders two quantities without overflowing when their units differ" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env

  run compare_quantities 9223372036854775807s 9223372036854775807s duration
  assert_success
  assert_output 0

  run compare_quantities 9223372036854775807m 9223372036854775807s duration
  assert_success
  assert_output 1

  run compare_quantities 9223372036854775807s 9223372036854775807m duration
  assert_success
  assert_output -1

  run compare_quantities 1h 3600s duration
  assert_success
  assert_output 0
}

@test "run_validate: accepts the companion when its file opens with a line terminator and then holds content" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  var_order=(HARMONY_T_SECRET)
  ini_vars[HARMONY_T_SECRET:type]=secret
  ini_vars[HARMONY_T_SECRET:validate]=nonempty-if-set
  printf '%s' $'\nsecret\n' > "${BATS_TEST_TMPDIR}/secret.password"

  HARMONY_T_SECRET_FILE="${BATS_TEST_TMPDIR}/secret.password" run run_validate

  assert_success
}

@test "run_validate: passes when the condition does not hold or the value is set" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  var_order=(HARMONY_T_FLAG HARMONY_T_ZONE)
  ini_vars[HARMONY_T_ZONE:validate]="required-when HARMONY_T_FLAG true"

  HARMONY_T_FLAG=false run run_validate
  assert_success

  HARMONY_T_FLAG=true HARMONY_T_ZONE=zone run run_validate
  assert_success
}

@test "run_validate: accepts an unset value when the row is nonempty-if-set" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  var_order=(HARMONY_T_HOST)
  ini_vars[HARMONY_T_HOST:validate]=nonempty-if-set

  run run_validate

  assert_success
  refute_output
}

@test "run_validate: accepts when the value is the bound itself or the row's special value" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  var_order=(HARMONY_T_TIMEOUT)
  ini_vars[HARMONY_T_TIMEOUT:type]=duration
  ini_vars[HARMONY_T_TIMEOUT:validate]="min 1s max 1h"
  ini_vars[HARMONY_T_TIMEOUT:duration.special]=-1

  HARMONY_T_TIMEOUT=1h run run_validate
  assert_success

  HARMONY_T_TIMEOUT=3600s run run_validate
  assert_success

  HARMONY_T_TIMEOUT=1000ms run run_validate
  assert_success

  HARMONY_T_TIMEOUT=-1 run run_validate
  assert_success

  ini_vars[HARMONY_T_TIMEOUT:validate]="max 9223372036854775807s"
  HARMONY_T_TIMEOUT=9223372036854775807s run run_validate
  assert_success
}

@test "run_validate: refuses when the companion's file holds no secret" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  stub_log
  var_order=(HARMONY_T_SECRET)
  ini_vars[HARMONY_T_SECRET:type]=secret
  ini_vars[HARMONY_T_SECRET:validate]=nonempty-if-set
  file="${BATS_TEST_TMPDIR}/secret.password"

  : > "${file}"
  HARMONY_T_SECRET_FILE="${file}" run run_validate
  assert_failure
  assert_output --partial "HARMONY_T_SECRET_FILE names a file holding no secret (${file})"

  printf '%s' $'\n\n' > "${file}"
  HARMONY_T_SECRET_FILE="${file}" run run_validate
  assert_failure
  assert_output --partial "HARMONY_T_SECRET_FILE names a file holding no secret (${file})"

  printf '%s' $'\r\n' > "${file}"
  HARMONY_T_SECRET_FILE="${file}" run run_validate
  assert_failure
  assert_output --partial "HARMONY_T_SECRET_FILE names a file holding no secret (${file})"
}

@test "run_validate: refuses an unset or empty value when the row is required" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  stub_log
  var_order=(HARMONY_T_NODE)
  ini_vars[HARMONY_T_NODE:validate]=required

  run run_validate
  assert_failure
  assert_output --partial "HARMONY_T_NODE is required."

  HARMONY_T_NODE="" run run_validate
  assert_failure
  assert_output --partial "HARMONY_T_NODE is required."
}

@test "run_validate: refuses an empty value when the row's condition holds" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  stub_log
  var_order=(HARMONY_T_FLAG HARMONY_T_ZONE)
  ini_vars[HARMONY_T_ZONE:validate]="required-when HARMONY_T_FLAG true"

  HARMONY_T_FLAG=true run run_validate
  assert_failure
  assert_output --partial "HARMONY_T_FLAG=true requires HARMONY_T_ZONE to be set."

  HARMONY_T_FLAG=true HARMONY_T_ZONE="" run run_validate
  assert_failure
  assert_output --partial "HARMONY_T_FLAG=true requires HARMONY_T_ZONE to be set."
}

@test "run_validate: refuses a set but empty value when the row is nonempty-if-set" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  stub_log
  var_order=(HARMONY_T_HOST)
  ini_vars[HARMONY_T_HOST:validate]=nonempty-if-set

  HARMONY_T_HOST="" run run_validate

  assert_failure
  assert_output --partial "HARMONY_T_HOST is set but empty."
}

@test "run_validate: refuses when the value does not match the row's pattern" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  stub_log
  var_order=(HARMONY_T_NODE)
  ini_vars[HARMONY_T_NODE:validate]='pattern ^[a-z0-9-]+$'

  HARMONY_T_NODE=Node_A run run_validate
  assert_failure
  assert_output --partial "Invalid HARMONY_T_NODE: 'Node_A' (must match ^[a-z0-9-]+\$)"

  HARMONY_T_NODE="" run run_validate
  assert_success
}

@test "run_validate: refuses naming the bound when the value is beyond it" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  stub_log
  var_order=(HARMONY_T_TIMEOUT HARMONY_T_SIZE HARMONY_T_COUNT)
  ini_vars[HARMONY_T_TIMEOUT:type]=duration
  ini_vars[HARMONY_T_TIMEOUT:validate]="min 1s max 1h"
  ini_vars[HARMONY_T_SIZE:type]=bytesize
  ini_vars[HARMONY_T_SIZE:validate]="max 1GiB"
  ini_vars[HARMONY_T_COUNT:type]=integer
  ini_vars[HARMONY_T_COUNT:validate]="min 1 max 999999999"

  HARMONY_T_TIMEOUT=61m run run_validate
  assert_failure
  assert_output --partial "HARMONY_T_TIMEOUT=61m is above the maximum 1h."

  HARMONY_T_TIMEOUT=3601s run run_validate
  assert_failure
  assert_output --partial "HARMONY_T_TIMEOUT=3601s is above the maximum 1h."

  HARMONY_T_TIMEOUT=25d run run_validate
  assert_failure
  assert_output --partial "HARMONY_T_TIMEOUT=25d is above the maximum 1h."

  HARMONY_T_TIMEOUT=999ms run run_validate
  assert_failure
  assert_output --partial "HARMONY_T_TIMEOUT=999ms is below the minimum 1s."

  HARMONY_T_SIZE=1073741825 run run_validate
  assert_failure
  assert_output --partial "HARMONY_T_SIZE=1073741825 is above the maximum 1GiB."

  HARMONY_T_COUNT=1000000000 run run_validate
  assert_failure
  assert_output --partial "HARMONY_T_COUNT=1000000000 is above the maximum 999999999."

  HARMONY_T_COUNT=0 run run_validate
  assert_failure
  assert_output --partial "HARMONY_T_COUNT=0 is below the minimum 1."
}

@test "refuse_carrier_collisions: refuses naming both keys when two keys share one carrier" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  stub_log
  seed_translate_rows

  run refuse_carrier_collisions
  assert_success

  ini_vars[HARMONY_T_PLAIN:translate]="Direct UP.direct"
  run refuse_carrier_collisions
  assert_failure
  assert_output --partial "the catalog keys up.direct and UP.direct share the environment carrier UP_DIRECT."
}

@test "refuse_native_conflicts: passes when the only native spelling is the old name a rename consumed" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  stub_log
  var_order=(HARMONY_T_USER)
  catalog_names[HARMONY_T_USER]=1
  ini_vars[HARMONY_T_USER:translate]="Direct t.old.user"
  legacy_names[T_OLD_USER]=1
  ini_legacy[T_OLD_USER:action]=rename
  ini_legacy[T_OLD_USER:target]=HARMONY_T_USER
  env_class[HARMONY_T_USER]=legacy

  T_OLD_USER=user refuse_native_conflicts

  assert_equal "${#native_feed[@]}" 0
}

@test "refuse_native_conflicts: neither refuses nor feeds when the spelling is one the JVM does not read" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  stub_log
  seed_translate_rows

  up_Direct=theirs refuse_native_conflicts
  assert_equal "${#native_feed[@]}" 0

  env_class[HARMONY_T_DIRECT]=operator
  up_Direct=theirs refuse_native_conflicts
  assert_equal "${#native_feed[@]}" 0
}

@test "refuse_native_conflicts: feeds the key natively when an ordinary row is undeclared, the dotted spelling first" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  stub_log
  seed_translate_rows

  UP_DIRECT=theirs refuse_native_conflicts
  assert_equal "${native_feed[up.direct]}" UP_DIRECT

  # A name with a dot cannot enter this shell's environment, so the dotted
  # spelling reaches the function in a shell started with it.
  export -f stub_log seed_translate_rows
  run env UP_DIRECT=carrier up.direct=dotted "${BASH}" -c '
    set -euo pipefail
    source components/shared/overlays/common/usr/lib/component/bin/harmony-env
    stub_log
    seed_translate_rows
    refuse_native_conflicts
    declare -p native_feed'
  assert_success
  assert_output --partial '[up.direct]="up.direct"'
}

@test "refuse_native_conflicts: refuses when a declared name sits beside a native spelling of its key, in each spelling the JVM reads" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  stub_log
  seed_translate_rows
  env_class[HARMONY_T_DIRECT]=operator

  UP_DIRECT=theirs run refuse_native_conflicts
  assert_failure
  assert_output --partial "HARMONY_T_DIRECT and UP_DIRECT both declare up.direct: set one of them."

  up_direct=theirs run refuse_native_conflicts
  assert_failure
  assert_output --partial "HARMONY_T_DIRECT and up_direct both declare up.direct: set one of them."

  # A name with a dot cannot enter this shell's environment, so the dotted
  # spelling reaches the function in a shell started with it.
  export -f stub_log seed_translate_rows
  run env up.direct=theirs "${BASH}" -c '
    set -euo pipefail
    source components/shared/overlays/common/usr/lib/component/bin/harmony-env
    stub_log
    seed_translate_rows
    env_class[HARMONY_T_DIRECT]=operator
    refuse_native_conflicts'
  assert_failure
  assert_output --partial "HARMONY_T_DIRECT and up.direct both declare up.direct: set one of them."
}

@test "refuse_native_conflicts: refuses naming the variable to set when a native spelling declares a row the deployment prepares" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  stub_log
  seed_translate_rows
  ini_vars[HARMONY_T_DIRECT:env-input]=catalog-name

  UP_DIRECT=theirs run refuse_native_conflicts

  assert_failure
  assert_output --partial "UP_DIRECT declares up.direct, which the deployment prepares from HARMONY_T_DIRECT: set HARMONY_T_DIRECT instead."
}

@test "refuse_native_conflicts: restricts a row only when the row its policy names carries a value" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  stub_log
  seed_translate_rows
  ini_vars[HARMONY_T_DIRECT:env-input]="catalog-name-if-nonempty HARMONY_T_PAYLOAD"

  HARMONY_T_PAYLOAD=payload UP_DIRECT=theirs run refuse_native_conflicts
  assert_failure
  assert_output --partial "UP_DIRECT declares up.direct, which the deployment prepares from HARMONY_T_DIRECT: set HARMONY_T_DIRECT instead."

  UP_DIRECT=theirs refuse_native_conflicts
  assert_equal "${native_feed[up.direct]}" UP_DIRECT
}

@test "refuse_native_conflicts: refuses when a policy is outside the grammar or names no row" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  stub_log
  seed_translate_rows

  ini_vars[HARMONY_T_DIRECT:env-input]=sometimes
  UP_DIRECT=theirs run refuse_native_conflicts
  assert_failure
  assert_output --partial "HARMONY_T_DIRECT: unknown env-input policy 'sometimes'"

  ini_vars[HARMONY_T_DIRECT:env-input]="catalog-name-if-nonempty HARMONY_T_NOPE"
  UP_DIRECT=theirs run refuse_native_conflicts
  assert_failure
  assert_output --partial "HARMONY_T_DIRECT: env-input policy references unknown variable HARMONY_T_NOPE"
}

@test "apply_translations: publishes every kind under its carrier when the value is set" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  seed_translate_rows

  HARMONY_T_DIRECT=plain HARMONY_T_INVERTED=true HARMONY_T_PREFIXED=/etc/x.xml HARMONY_T_DURATION=5m \
    HARMONY_T_MAPPED=smtps HARMONY_T_MULTI=shared HARMONY_T_REENCODE=a,b,c HARMONY_T_SECRET='p{DEC}{q}' \
    apply_translations

  assert_equal "${emit_buffer[UP_DIRECT]}" plain
  assert_equal "${emit_buffer[UP_INVERTED]}" false
  assert_equal "${emit_buffer[UP_PREFIXED]}" file:///etc/x.xml
  assert_equal "${emit_buffer[UP_DURATION]}" 300
  assert_equal "${emit_buffer[UP_MAPPED]}" true
  assert_equal "${emit_buffer[UP_MULTI_ONE]}" shared
  assert_equal "${emit_buffer[UP_MULTI_TWO]}" shared
  assert_equal "${emit_buffer[UP_REENCODE]}" "a|b|c"
  assert_equal "${emit_buffer[UP_SECRET]}" 'p{DEC}{q}'
  assert_equal "${emit_buffer[up.direct]-absent}" absent
  assert_equal "${fed[up.direct]}" HARMONY_T_DIRECT
  assert_equal "${fed[up.inverted]}" HARMONY_T_INVERTED
  assert_equal "${fed[up.prefixed]}" HARMONY_T_PREFIXED
  assert_equal "${fed[up.duration]}" HARMONY_T_DURATION
  assert_equal "${fed[up.mapped]}" HARMONY_T_MAPPED
  assert_equal "${fed[up.multi.one]}" HARMONY_T_MULTI
  assert_equal "${fed[up.multi.two]}" HARMONY_T_MULTI
  assert_equal "${fed[up.reencode]}" HARMONY_T_REENCODE
  assert_equal "${fed[up.secret]}" HARMONY_T_SECRET
}

@test "apply_translations: publishes an empty carrier under the kinds that copy and skips the kinds that convert when the value is set empty" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  seed_translate_rows

  HARMONY_T_DIRECT="" HARMONY_T_INVERTED="" HARMONY_T_PREFIXED="" HARMONY_T_DURATION="" \
    HARMONY_T_MAPPED="" HARMONY_T_MULTI="" HARMONY_T_REENCODE="" HARMONY_T_SECRET="" \
    apply_translations

  assert_equal "${emit_buffer[UP_DIRECT]-absent}" ""
  assert_equal "${emit_buffer[UP_MULTI_ONE]-absent}" ""
  assert_equal "${emit_buffer[UP_MULTI_TWO]-absent}" ""
  assert_equal "${emit_buffer[UP_REENCODE]-absent}" ""
  assert_equal "${emit_buffer[UP_SECRET]-absent}" ""
  assert_equal "${emit_buffer[UP_INVERTED]-absent}" absent
  assert_equal "${emit_buffer[UP_PREFIXED]-absent}" absent
  assert_equal "${emit_buffer[UP_DURATION]-absent}" absent
  assert_equal "${emit_buffer[UP_MAPPED]-absent}" absent
  assert_equal "${fed[up.duration]-absent}" absent
}

@test "apply_translations: publishes nothing and records the companion as the feed when a secret row is unset" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  seed_translate_rows

  HARMONY_T_SECRET_FILE=/run/secret apply_translations

  assert_equal "${emit_buffer[UP_SECRET]-absent}" absent
  assert_equal "${fed[up.secret]}" HARMONY_T_SECRET_FILE
}

@test "apply_translations: publishes the other key of the row alone when one key is fed natively" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  seed_translate_rows
  native_feed[up.multi.one]=up.multi.one

  HARMONY_T_MULTI=shared apply_translations

  assert_equal "${emit_buffer[UP_MULTI_ONE]-absent}" absent
  assert_equal "${emit_buffer[UP_MULTI_TWO]}" shared
  assert_equal "${fed[up.multi.one]-absent}" absent
  assert_equal "${fed[up.multi.two]}" HARMONY_T_MULTI
}

@test "apply_translations: swaps the list separator for the one the row names when the kind is Reencode" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  seed_translate_rows
  ini_vars[HARMONY_T_REENCODE:list.upstreamsep]="#"

  HARMONY_T_REENCODE=TLSv1.2,TLSv1.3 apply_translations

  assert_equal "${emit_buffer[UP_REENCODE]}" "TLSv1.2#TLSv1.3"
}

@test "apply_translations: refuses listing the admitted values when MappedValue has no mapping for the value" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  stub_log
  seed_translate_rows

  HARMONY_T_MAPPED=imap run apply_translations

  assert_failure
  assert_output --partial "HARMONY_T_MAPPED: MappedValue has no mapping for 'imap' (expected one of: smtps, smtp)."
}

@test "apply_translations: refuses when Inverted cannot read the value as a boolean" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  stub_log
  seed_translate_rows

  HARMONY_T_INVERTED=maybe run apply_translations

  assert_failure
  assert_output --partial "HARMONY_T_INVERTED: Inverted requires a true/false value, got 'maybe'."
}

@test "apply_translations: refuses naming the variable and the kind when the kind is outside the grammar" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  stub_log
  seed_translate_rows
  ini_vars[HARMONY_T_SECRET:translate]="SecretWrap up.secret"

  HARMONY_T_SECRET=plain run apply_translations

  assert_failure
  assert_output --partial "HARMONY_T_SECRET: unknown translate kind 'SecretWrap'"
}

@test "emit_class_indexes: lists each name with the keys it fed when the stage recorded feeds" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  env_class=(
    [HARMONY_T_DIRECT]=operator [HARMONY_T_SECRET_FILE]=operator [HARMONY_T_PLAIN]=operator
    [HARMONY_T_DURATION]=operator [HARMONY_T_MULTI]=derived [HARMONY_T_INVERTED]=legacy
    [HARMONY_T_MAPPED]=default [HARMONY_T_PREFIXED]=default
  )
  env_origin=([HARMONY_T_INVERTED]=OLD_INVERTED)
  fed=(
    [up.direct]=HARMONY_T_DIRECT [up.secret]=HARMONY_T_SECRET_FILE [up.multi.two]=HARMONY_T_MULTI
    [up.inverted]=HARMONY_T_INVERTED [up.prefixed]=HARMONY_T_PREFIXED
  )
  native_feed=([up.multi.one]=up.multi.one [up.mapped]=UP_MAPPED)

  emit_class_indexes

  assert_equal "${emit_buffer[HARMONY_CLASS_OPERATOR]}" "HARMONY_T_DIRECT:up.direct HARMONY_T_DURATION HARMONY_T_PLAIN HARMONY_T_SECRET_FILE:up.secret"
  assert_equal "${emit_buffer[HARMONY_CLASS_DERIVED]}" "HARMONY_T_MULTI:up.multi.two"
  assert_equal "${emit_buffer[HARMONY_CLASS_LEGACY]}" "OLD_INVERTED:HARMONY_T_INVERTED:up.inverted"
  assert_equal "${emit_buffer[HARMONY_CLASS_DEFAULT]}" "HARMONY_T_PREFIXED:up.prefixed"
  assert_equal "${emit_buffer[HARMONY_CLASS_NATIVE]}" "up.mapped up.multi.one"
  assert_equal "${emit_buffer[HARMONY_RESOLVE_DONE]}" 1
}

@test "emit_class_indexes: emits every index and the sentinel when nothing was fed" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  env_class[HARMONY_T_DURATION]=operator

  emit_class_indexes

  assert_equal "${emit_buffer[HARMONY_CLASS_OPERATOR]-absent}" HARMONY_T_DURATION
  assert_equal "${emit_buffer[HARMONY_CLASS_DERIVED]-absent}" ""
  assert_equal "${emit_buffer[HARMONY_CLASS_LEGACY]-absent}" ""
  assert_equal "${emit_buffer[HARMONY_CLASS_DEFAULT]-absent}" ""
  assert_equal "${emit_buffer[HARMONY_CLASS_NATIVE]-absent}" ""
  assert_equal "${emit_buffer[HARMONY_RESOLVE_DONE]-absent}" 1
}

# The subcommand runs from a staged tree, where it finds its catalogs, under an
# environment that sets no conditional reference.
@test "run_env_input_keys: lists one key=NAME pair per line in C order when run over the AP catalog" {
  local stage="${BATS_TEST_TMPDIR}/stage" line sorted
  mkdir -p "${stage}/usr/lib/harmony-ap" "${stage}/usr/share/harmony-ap"
  cp -a components/shared/overlays/common/usr/lib/component/. "${stage}/usr/lib/harmony-ap/"
  cp -a components/shared/overlays/common/usr/share/component/. "${stage}/usr/share/harmony-ap/"
  cp -a components/ap/overlays/common/usr/share/harmony-ap/. "${stage}/usr/share/harmony-ap/"

  # shellcheck disable=SC2031 # bats runs each test in a process of its own
  run env -i PATH="${PATH}" "${BASH}" "${stage}/usr/lib/harmony-ap/bin/harmony-env" env-input-keys --component ap

  assert_success
  (( ${#lines[@]} > 0 )) || fail "no pair is listed"
  for line in "${lines[@]}"; do
    [[ "${line}" =~ ^[A-Za-z0-9._-]+=HARMONY_[A-Z0-9_]+$ ]] || fail "not a key=NAME pair: ${line}"
  done
  sorted="$(printf '%s\n' "${lines[@]}" | LC_ALL=C sort -u)"
  assert_equal "${sorted}" "${output}"
  assert_line domibus.quartz.datasource.password=HARMONY_SCHEDULER_DB_PASSWORD
  assert_line domibus.quartz.datasource.url=HARMONY_SCHEDULER_DB_URL
}
