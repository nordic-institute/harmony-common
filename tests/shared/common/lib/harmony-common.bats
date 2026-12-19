#!/usr/bin/env bats
# shellcheck extended-analysis=local # the full analysis is slow here
load ../../../test_helper.bash

stub_database_recorder() {
  # shellcheck disable=SC2329 # started by the schema stage in place of the tool
  harmony-database() {
    {
      printf 'arguments: %s\n' "$*"
      printf 'url: %s\n' "${HARMONY_DB_URL-}"
      printf 'password: %s\n' "${HARMONY_DB_PASSWORD-}"
    } >> "${BATS_TEST_TMPDIR}/database.runs"
    [[ "$*" != *"--changelog-file ${failing_changelog:-none} "* ]]
  }
}

export_main_database() {
  export HARMONY_DB_HOST=main.unit.local HARMONY_DB_PORT=3306
  export HARMONY_DB_URL=jdbc:mysql://main.unit.local:3306/main_schema
  export HARMONY_DB_DRIVER=com.mysql.cj.jdbc.Driver
  export HARMONY_DB_USER=main_user HARMONY_DB_PASSWORD=main-secret
  export HARMONY_DB_TLS_MODE=verify-full HARMONY_DB_TLS_CA_PATH=/etc/unit/main-ca.pem
}

changelog_run() {
  local changelog="$1" driver="$2" user="$3" tls_mode="$4" tls_ca_path="$5" extra_options="$6" url="$7" password="$8"
  printf 'arguments: --mode liquibase --stage unit --db-driver-class %s --db-user %s' "${driver}" "${user}"
  printf ' --db-tls-mode %s --db-tls-ca-path %s --changelog-file %s' "${tls_mode}" "${tls_ca_path}" "${changelog}"
  printf ' --indent-output%s -- update\nurl: %s\npassword: %s\n' "${extra_options}" "${url}" "${password}"
}

main_changelog_run() {
  changelog_run "$1" com.mysql.cj.jdbc.Driver main_user verify-full /etc/unit/main-ca.pem "${2:-}" \
    jdbc:mysql://main.unit.local:3306/main_schema main-secret
}

scheduler_wait_run() {
  printf 'arguments: --mode wait-for-db --stage unit --db-host %s --db-port %s --db-user %s\n' "$1" "$2" "$3"
  printf 'url: jdbc:mysql://main.unit.local:3306/main_schema\npassword: main-secret\n'
}

@test "common::db_client_command: names the MariaDB commands when a mariadb client is found on PATH" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-common
  touch "${BATS_TEST_TMPDIR}/mariadb"
  chmod +x "${BATS_TEST_TMPDIR}/mariadb"

  PATH="${BATS_TEST_TMPDIR}" run common::db_client_command sql
  assert_success
  assert_output mariadb

  PATH="${BATS_TEST_TMPDIR}" run common::db_client_command admin
  assert_success
  assert_output mariadb-admin
}

@test "common::db_client_command: names the MySQL commands when no mariadb client is found" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-common

  PATH="${BATS_TEST_TMPDIR}" run common::db_client_command sql
  assert_success
  assert_output mysql

  PATH="${BATS_TEST_TMPDIR}" run common::db_client_command admin
  assert_success
  assert_output mysqladmin
}

@test "common::db_client_command: refuses naming the roles when the role is unknown" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-common
  stub_log

  run common::db_client_command other

  assert_failure
  assert_output --partial "sql or admin"
}

@test "common::emit_forced: publishes the value as derived with its compute as origin when the row is unclassed" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  env_emit_class=derived
  env_emit_origin=t_compute

  common::emit_forced HARMONY_T_INTERNAL 90 HARMONY_T_PUBLIC

  assert_equal "${HARMONY_T_INTERNAL}" 90
  assert_equal "${env_class[HARMONY_T_INTERNAL]}" derived
  assert_equal "${env_origin[HARMONY_T_INTERNAL]}" t_compute
}

@test "common::emit_forced: refuses naming the public row when the internal row is classed operator or legacy" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  stub_log

  env_class[HARMONY_T_INTERNAL]=operator
  run common::emit_forced HARMONY_T_INTERNAL 90 HARMONY_T_PUBLIC
  assert_failure
  assert_output --partial "HARMONY_T_INTERNAL is derived from HARMONY_T_PUBLIC and cannot be set"

  env_class[HARMONY_T_INTERNAL]=legacy
  run common::emit_forced HARMONY_T_INTERNAL 90 HARMONY_T_PUBLIC
  assert_failure
  assert_output --partial "HARMONY_T_INTERNAL is derived from HARMONY_T_PUBLIC and cannot be set"
}

@test "common::refuse_path_beside_payload: passes when the payload is empty or the path is no operator's" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env

  env_class[HARMONY_T_PATH]=operator
  run common::refuse_path_beside_payload HARMONY_T_PATH HARMONY_T_PAYLOAD_B64
  assert_success

  HARMONY_T_PAYLOAD_B64="" run common::refuse_path_beside_payload HARMONY_T_PATH HARMONY_T_PAYLOAD_B64
  assert_success

  env_class[HARMONY_T_PATH]=default
  HARMONY_T_PAYLOAD_B64="cGF5bG9hZA==" run common::refuse_path_beside_payload HARMONY_T_PATH HARMONY_T_PAYLOAD_B64
  assert_success

  env_class[HARMONY_T_PATH]=derived
  HARMONY_T_PAYLOAD_B64="cGF5bG9hZA==" run common::refuse_path_beside_payload HARMONY_T_PATH HARMONY_T_PAYLOAD_B64
  assert_success
}

@test "common::refuse_path_beside_payload: refuses naming both rows when an operator or legacy path sits beside a payload" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  stub_log

  env_class[HARMONY_T_PATH]=operator
  HARMONY_T_PAYLOAD_B64="cGF5bG9hZA==" run common::refuse_path_beside_payload HARMONY_T_PATH HARMONY_T_PAYLOAD_B64
  assert_failure
  assert_output --partial "HARMONY_T_PATH and HARMONY_T_PAYLOAD_B64 are both set"

  env_class[HARMONY_T_PATH]=legacy
  HARMONY_T_PAYLOAD_B64="cGF5bG9hZA==" run common::refuse_path_beside_payload HARMONY_T_PATH HARMONY_T_PAYLOAD_B64
  assert_failure
  assert_output --partial "HARMONY_T_PATH and HARMONY_T_PAYLOAD_B64 are both set"
}

@test "common::duration_in: prints the whole count when the conversion is exact" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-common

  run common::duration_in ms 17ms
  assert_success
  assert_output 17

  run common::duration_in s 17s
  assert_success
  assert_output 17

  run common::duration_in m 17m
  assert_success
  assert_output 17

  run common::duration_in h 17h
  assert_success
  assert_output 17

  run common::duration_in d 17d
  assert_success
  assert_output 17

  run common::duration_in ms 2m
  assert_success
  assert_output 120000

  run common::duration_in d 48h
  assert_success
  assert_output 2

  run common::duration_in d 172800s
  assert_success
  assert_output 2

  run common::duration_in s "08 s"
  assert_success
  assert_output 8

  run common::duration_in ms 000d
  assert_success
  assert_output 0

  run common::duration_in s 9223372036854775807s
  assert_success
  assert_output 9223372036854775807
}

@test "common::duration_in: refuses naming the quantity when the conversion would round" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-common
  stub_log

  run common::duration_in d 25h
  assert_failure
  assert_output --partial "25h is not a whole number of d"

  run common::duration_in s 1500ms
  assert_failure
  assert_output --partial "1500ms is not a whole number of s"
}

@test "common::duration_in: refuses before any arithmetic when the magnitude or the product overflows" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-common
  stub_log

  run common::duration_in ms 9223372036854775807d
  assert_failure
  assert_output --partial "overflows ms"

  run common::duration_in ms 9223372036854775808ms
  assert_failure
  assert_output --partial "exceeds the supported magnitude"
}

@test "common::resolve_component_env: exports every record value for value and declares the node id and the injected names derived when the hand-off is complete" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-common
  # shellcheck disable=SC2329 # started by common::resolve_component_env
  harmony-env() {
    printf '%s\n' "$@" > "${BATS_TEST_TMPDIR}/resolve.arguments"
    printf '%s\0' "HARMONY_T_PLAIN=a value" $'HARMONY_T_MULTILINE=line1\n\tline2' "HARMONY_RESOLVE_DONE=1"
  }

  HOSTNAME=Node_A.example common::resolve_component_env ap "HARMONY_T_INJECTED HARMONY_T_OTHER"

  assert_equal "${HARMONY_T_PLAIN}" "a value"
  assert_equal "${HARMONY_T_MULTILINE}" $'line1\n\tline2'
  assert_equal "${HARMONY_NODE_ID}" node-a-example
  seen_by_child="$(printenv HARMONY_T_PLAIN)"
  assert_equal "${seen_by_child}" "a value"
  readarray -t arguments < "${BATS_TEST_TMPDIR}/resolve.arguments"
  assert_equal "${#arguments[@]}" 9
  assert_equal "${arguments[*]}" "resolve --component ap --derived HARMONY_NODE_ID --derived HARMONY_T_INJECTED --derived HARMONY_T_OTHER"
}

@test "common::resolve_component_env: declares the runtime directory derived when a private one was made" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-common
  # shellcheck disable=SC2329 # started by common::resolve_component_env
  harmony-env() {
    printf '%s\n' "$@" > "${BATS_TEST_TMPDIR}/resolve.arguments"
    printf '%s\0' "HARMONY_RESOLVE_DONE=1"
  }

  TMPDIR="${BATS_TEST_TMPDIR}" common::private_runtime_directory "test operation"
  private_directory="${HARMONY_RUNTIME_DIR}"
  HOSTNAME=node-a common::resolve_component_env ap
  common::remove_private_runtime_directory

  readarray -t arguments < "${BATS_TEST_TMPDIR}/resolve.arguments"
  assert_equal "${arguments[*]}" "resolve --component ap --derived HARMONY_NODE_ID --derived HARMONY_RUNTIME_DIR"
  assert_dir_not_exists "${private_directory}"
}

@test "common::resolve_component_env: completes the hand-off when TMPDIR names a directory that does not exist" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-common
  # shellcheck disable=SC2329 # started by common::resolve_component_env
  harmony-env() {
    printf '%s\0' "HARMONY_T_PLAIN=a value" "HARMONY_RESOLVE_DONE=1"
  }

  TMPDIR="${BATS_TEST_TMPDIR}/absent" common::resolve_component_env ap

  assert_equal "${HARMONY_T_PLAIN}" "a value"
}

@test "common::resolve_component_env: refuses when the hand-off lacks the sentinel" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-common
  stub_log
  # shellcheck disable=SC2329 # started by common::resolve_component_env
  harmony-env() {
    printf '%s\0' "HARMONY_T_PLAIN=a value"
  }

  run common::resolve_component_env ap

  assert_failure
  assert_output --partial "resolve did not complete (HARMONY_RESOLVE_DONE missing), refusing to start"
}

@test "common::resolve_component_env: refuses when resolve fails" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-common
  stub_log
  # shellcheck disable=SC2329 # started by common::resolve_component_env
  harmony-env() {
    return 1
  }

  run common::resolve_component_env ap

  assert_failure
  assert_output --partial "harmony-env resolve failed, refusing to start"
}

@test "common::property_environment_slot: folds dots and dashes to underscores and the result to upper case" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-common
  local carrier=stale

  common::property_environment_slot hibernate.jdbc.fetch_size carrier
  assert_equal "${carrier}" HIBERNATE_JDBC_FETCH_SIZE

  common::property_environment_slot activeMQ.JMX.authentication carrier
  assert_equal "${carrier}" ACTIVEMQ_JMX_AUTHENTICATION

  common::property_environment_slot domibus.ui.pages.messageLogs.countLimit carrier
  assert_equal "${carrier}" DOMIBUS_UI_PAGES_MESSAGELOGS_COUNTLIMIT

  common::property_environment_slot activeMQ.broker-name carrier
  assert_equal "${carrier}" ACTIVEMQ_BROKER_NAME

  common::property_environment_slot ALREADY_UPPER carrier
  assert_equal "${carrier}" ALREADY_UPPER
}

@test "common::password_file_content: strips every trailing line terminator and keeps every other byte when the file holds a password" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-common
  local password
  file="${BATS_TEST_TMPDIR}/password"
  hostile=$' \tA1a \'single "double $dollar `tick \\back ñ€ end '

  printf '%s' pw > "${file}"
  common::password_file_content "${file}" password
  assert_equal "${password}" pw

  printf '%s' $'pw\n' > "${file}"
  common::password_file_content "${file}" password
  assert_equal "${password}" pw

  printf '%s' $'pw\r\n' > "${file}"
  common::password_file_content "${file}" password
  assert_equal "${password}" pw

  printf '%s' $'pw\n\n' > "${file}"
  common::password_file_content "${file}" password
  assert_equal "${password}" pw

  printf '%s' $'pw\n\r' > "${file}"
  common::password_file_content "${file}" password
  assert_equal "${password}" pw

  printf '%s' $'pw\r' > "${file}"
  common::password_file_content "${file}" password
  assert_equal "${password}" pw

  printf '%s' $'line1\nline2\n\n' > "${file}"
  common::password_file_content "${file}" password
  assert_equal "${password}" $'line1\nline2'

  printf '%s\n' "${hostile}" > "${file}"
  common::password_file_content "${file}" password
  assert_equal "${password}" "${hostile}"
}

@test "common::password_file_content: clears the out variable and answers 1 when the file holds only line terminators" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-common
  local password answered
  file="${BATS_TEST_TMPDIR}/password"

  password=stale answered=0
  printf '%s' $'\n' > "${file}"
  common::password_file_content "${file}" password || answered=$?
  assert_equal "${answered}" 1
  assert_equal "${password}" ""

  password=stale answered=0
  printf '%s' $'\r\n\n' > "${file}"
  common::password_file_content "${file}" password || answered=$?
  assert_equal "${answered}" 1
  assert_equal "${password}" ""

  password=stale answered=0
  : > "${file}"
  common::password_file_content "${file}" password || answered=$?
  assert_equal "${answered}" 1
  assert_equal "${password}" ""
}

@test "common::secret_env_value: answers the variable when the variable carries the value" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-common
  local secret
  hostile=$' \tA1a \'single "double $dollar `tick \\back ñ€ end '

  HARMONY_T_SECRET="${hostile}" HARMONY_T_SECRET_FILE="${BATS_TEST_TMPDIR}/never-read.password" \
    common::secret_env_value HARMONY_T_SECRET secret

  assert_equal "${secret}" "${hostile}"
}

@test "common::secret_env_value: answers the content of the companion's file when the variable is unset" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-common
  local secret
  hostile=$' \tA1a \'single "double $dollar `tick \\back ñ€ end '
  file="${BATS_TEST_TMPDIR}/secret.password"

  printf '%s\n' "${hostile}" > "${file}"
  HARMONY_T_SECRET_FILE="${file}" common::secret_env_value HARMONY_T_SECRET secret
  assert_equal "${secret}" "${hostile}"

  printf '%s' no-line-break > "${file}"
  HARMONY_T_SECRET_FILE="${file}" common::secret_env_value HARMONY_T_SECRET secret
  assert_equal "${secret}" no-line-break
}

@test "common::secret_env_value: answers empty with status 0 when neither form is set" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-common

  run common::secret_env_value HARMONY_T_SECRET secret

  assert_success
  refute_output
}

@test "common::secret_env_value: clears the out variable when it finds nothing" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-common
  local secret=stale

  common::secret_env_value HARMONY_T_SECRET secret

  assert_equal "${secret}" ""
}

@test "common::secret_env_value: refuses naming the companion and the path when the file cannot be read" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-common
  stub_log

  HARMONY_T_SECRET_FILE="${BATS_TEST_TMPDIR}/absent.password" run common::secret_env_value HARMONY_T_SECRET secret

  assert_failure
  assert_output --partial "HARMONY_T_SECRET_FILE target not readable: '${BATS_TEST_TMPDIR}/absent.password'"
}

@test "common::decode_base64_to_file: writes the payload at the destination with mode 600 and leaves no temporary file when the payload is valid" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-common
  destination="${BATS_TEST_TMPDIR}/logback.xml"

  run common::decode_base64_to_file "PGNvbmZpZ3VyYXRpb24gZGVidWc9ImZhbHNlIi8+" "${destination}"

  assert_success
  content="$(< "${destination}")"
  assert_equal "${content}" '<configuration debug="false"/>'
  assert_file_permission 600 "${destination}"
  leftover="$(find "${BATS_TEST_TMPDIR}" -name "logback.xml.??????")"
  assert_equal "${leftover}" ""
}

@test "common::decode_base64_to_file: reproduces a binary payload byte for byte when the payload is wrapped base64" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-common
  destination="${BATS_TEST_TMPDIR}/keystore.p12"
  printf 'PK\003\004 store bytes \000\001\002 end\n' > "${BATS_TEST_TMPDIR}/store.bytes"

  run common::decode_base64_to_file $'UEsDBCBzdG9yZSBi\neXRlcyAAAQIgZW5k\nCg==' "${destination}"

  assert_success
  assert_files_equal "${BATS_TEST_TMPDIR}/store.bytes" "${destination}"
}

@test "common::decode_base64_to_file: replaces the destination when a file already stands there" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-common
  destination="${BATS_TEST_TMPDIR}/logback.xml"
  printf 'stale content' > "${destination}"

  run common::decode_base64_to_file "ZnJlc2ggY29udGVudA==" "${destination}"

  assert_success
  content="$(< "${destination}")"
  assert_equal "${content}" "fresh content"
  leftover="$(find "${BATS_TEST_TMPDIR}" -name "logback.xml.??????")"
  assert_equal "${leftover}" ""
}

@test "common::decode_base64_to_file: refuses naming the destination and creates nothing when the payload is not base64" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-common
  stub_log
  destination="${BATS_TEST_TMPDIR}/logback.xml"

  run common::decode_base64_to_file '<configuration debug="false"/>' "${destination}"

  assert_failure
  assert_output --partial "Cannot decode the base64 payload for '${destination}'"
  created="$(find "${BATS_TEST_TMPDIR}" -mindepth 1)"
  assert_equal "${created}" ""
}

@test "common::decode_base64_to_file: leaves the previous file intact when the payload is not base64" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-common
  stub_log
  destination="${BATS_TEST_TMPDIR}/logback.xml"
  printf 'stale content' > "${destination}"

  run common::decode_base64_to_file '<configuration debug="false"/>' "${destination}"

  assert_failure
  content="$(< "${destination}")"
  assert_equal "${content}" "stale content"
  leftover="$(find "${BATS_TEST_TMPDIR}" -name "logback.xml.??????")"
  assert_equal "${leftover}" ""
}

@test "common::decode_base64_to_file: refuses naming the directory when the destination directory does not exist" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-common
  stub_log

  run common::decode_base64_to_file "cGF5bG9hZA==" "${BATS_TEST_TMPDIR}/absent/logback.xml"

  assert_failure
  assert_output --partial "The destination directory '${BATS_TEST_TMPDIR}/absent' does not exist"
}

@test "common::decode_base64_to_file: refuses naming the directory when the destination directory is not writable" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-common
  stub_log
  mkdir "${BATS_TEST_TMPDIR}/runtime"
  chmod 500 "${BATS_TEST_TMPDIR}/runtime"

  run common::decode_base64_to_file "cGF5bG9hZA==" "${BATS_TEST_TMPDIR}/runtime/logback.xml"

  assert_failure
  assert_output --partial "The destination directory '${BATS_TEST_TMPDIR}/runtime' is not writable"
}

@test "common::materialize_store_payload: does nothing when the payload is empty" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-common

  run common::materialize_store_payload "" "${BATS_TEST_TMPDIR}/store.p12" "test store"

  assert_success
  created="$(find "${BATS_TEST_TMPDIR}" -mindepth 1)"
  assert_equal "${created}" ""
}

@test "common::materialize_store_payload: publishes the store with mode 600 when the destination is free" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-common
  stub_log
  destination="${BATS_TEST_TMPDIR}/store.p12"
  printf 'PK\003\004 store bytes \000\001\002 end\n' > "${BATS_TEST_TMPDIR}/store.bytes"

  run common::materialize_store_payload "UEsDBCBzdG9yZSBieXRlcyAAAQIgZW5kCg==" "${destination}" "test store"

  assert_success
  assert_files_equal "${BATS_TEST_TMPDIR}/store.bytes" "${destination}"
  assert_file_permission 600 "${destination}"
  leftover="$(find "${BATS_TEST_TMPDIR}" -name "store.p12.??????")"
  assert_equal "${leftover}" ""
}

@test "common::materialize_store_payload: leaves the same file in place when the payload equals it" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-common
  stub_log
  destination="${BATS_TEST_TMPDIR}/store.p12"
  printf 'fresh content' > "${destination}"
  ln "${destination}" "${BATS_TEST_TMPDIR}/file-before"

  run common::materialize_store_payload "ZnJlc2ggY29udGVudA==" "${destination}" "test store"

  assert_success
  assert [ "${destination}" -ef "${BATS_TEST_TMPDIR}/file-before" ]
  content="$(< "${destination}")"
  assert_equal "${content}" "fresh content"
  leftover="$(find "${BATS_TEST_TMPDIR}" -name "store.p12.??????")"
  assert_equal "${leftover}" ""
}

@test "common::materialize_store_payload: replaces the destination whole with mode 600 when the payload differs" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-common
  stub_log
  destination="${BATS_TEST_TMPDIR}/store.p12"
  printf 'stale content' > "${destination}"
  ln "${destination}" "${BATS_TEST_TMPDIR}/file-before"

  run common::materialize_store_payload "ZnJlc2ggY29udGVudA==" "${destination}" "test store"

  assert_success
  content="$(< "${destination}")"
  assert_equal "${content}" "fresh content"
  assert [ ! "${destination}" -ef "${BATS_TEST_TMPDIR}/file-before" ]
  assert_file_permission 600 "${destination}"
  leftover="$(find "${BATS_TEST_TMPDIR}" -name "store.p12.??????")"
  assert_equal "${leftover}" ""
}

@test "common::materialize_store_payload: refuses naming the destination and leaves it intact when the payload is not base64" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-common
  stub_log
  destination="${BATS_TEST_TMPDIR}/store.p12"
  printf 'stale content' > "${destination}"

  run common::materialize_store_payload '<configuration debug="false"/>' "${destination}" "test store"

  assert_failure
  assert_output --partial "Cannot decode the base64 payload for '${destination}'"
  content="$(< "${destination}")"
  assert_equal "${content}" "stale content"
  leftover="$(find "${BATS_TEST_TMPDIR}" -name "store.p12.??????")"
  assert_equal "${leftover}" ""
}

@test "common::materialize_store_payload: refuses naming the comparison and leaves the destination intact when the file cannot be read" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-common
  stub_log
  destination="${BATS_TEST_TMPDIR}/store.p12"
  printf 'stale content' > "${destination}"
  chmod 000 "${destination}"

  run common::materialize_store_payload "ZnJlc2ggY29udGVudA==" "${destination}" "test store"
  chmod 600 "${destination}"

  assert_failure
  assert_output --partial "Cannot compare the test store payload with the file at '${destination}'"
  content="$(< "${destination}")"
  assert_equal "${content}" "stale content"
  leftover="$(find "${BATS_TEST_TMPDIR}" -name "store.p12.??????")"
  assert_equal "${leftover}" ""
}

@test "common::materialize_store_payload: refuses when the destination is a directory" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-common
  stub_log
  destination="${BATS_TEST_TMPDIR}/store.p12"
  mkdir "${destination}"

  run common::materialize_store_payload "ZnJlc2ggY29udGVudA==" "${destination}" "test store"

  assert_failure
  assert_output --partial "the name is taken by something that is not a regular file"
  assert_dir_exists "${destination}"
  leftover="$(find "${BATS_TEST_TMPDIR}" -name "store.p12.??????")"
  assert_equal "${leftover}" ""
}

@test "common::materialize_store_payload: refuses when the destination is a link to nothing" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-common
  stub_log
  destination="${BATS_TEST_TMPDIR}/store.p12"
  ln -s "${BATS_TEST_TMPDIR}/gone.p12" "${destination}"

  run common::materialize_store_payload "ZnJlc2ggY29udGVudA==" "${destination}" "test store"

  assert_failure
  assert_output --partial "cannot be published at '${destination}'"
  assert_link_exists "${destination}"
}

@test "common::materialize_store_payload: refuses naming the directory when the destination directory does not exist" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-common
  stub_log

  run common::materialize_store_payload "ZnJlc2ggY29udGVudA==" "${BATS_TEST_TMPDIR}/absent/store.p12" "test store"

  assert_failure
  assert_output --partial "The destination directory '${BATS_TEST_TMPDIR}/absent' does not exist"
}

@test "common::materialize_store_payload: refuses naming the directory when the destination directory is not writable and the payload equals the file" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-common
  stub_log
  mkdir "${BATS_TEST_TMPDIR}/security"
  printf 'fresh content' > "${BATS_TEST_TMPDIR}/security/store.p12"
  chmod 500 "${BATS_TEST_TMPDIR}/security"

  run common::materialize_store_payload "ZnJlc2ggY29udGVudA==" "${BATS_TEST_TMPDIR}/security/store.p12" "test store"
  # Bats cannot remove a read-only directory that holds a file.
  chmod 700 "${BATS_TEST_TMPDIR}/security"

  assert_failure
  assert_output --partial "The destination directory '${BATS_TEST_TMPDIR}/security' is not writable"
}

@test "common::require_db_coordinates: refuses naming every missing coordinate when the environment is incomplete" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-common
  stub_log
  printf '%s\n' pw > "${BATS_TEST_TMPDIR}/db.password"

  HARMONY_DB_HOST=db HARMONY_DB_PORT=3306 HARMONY_DB_USER=harmony HARMONY_DB_PASSWORD=pw \
    run common::require_db_coordinates "test operation"
  assert_failure
  assert_output --partial "Database coordinates are incomplete for the test operation: HARMONY_DB_URL must be set"

  HARMONY_DB_URL=jdbc:mysql://db:3306/harmony HARMONY_DB_PORT=3306 HARMONY_DB_USER=harmony HARMONY_DB_PASSWORD=pw \
    run common::require_db_coordinates "test operation"
  assert_failure
  assert_output --partial "Database coordinates are incomplete for the test operation: HARMONY_DB_HOST must be set"

  HARMONY_DB_URL=jdbc:mysql://db:3306/harmony HARMONY_DB_HOST=db HARMONY_DB_USER=harmony HARMONY_DB_PASSWORD=pw \
    run common::require_db_coordinates "test operation"
  assert_failure
  assert_output --partial "Database coordinates are incomplete for the test operation: HARMONY_DB_PORT must be set"

  HARMONY_DB_URL=jdbc:mysql://db:3306/harmony HARMONY_DB_HOST=db HARMONY_DB_PORT=3306 HARMONY_DB_PASSWORD=pw \
    run common::require_db_coordinates "test operation"
  assert_failure
  assert_output --partial "Database coordinates are incomplete for the test operation: HARMONY_DB_USER must be set"

  HARMONY_DB_URL=jdbc:mysql://db:3306/harmony HARMONY_DB_HOST=db HARMONY_DB_PORT=3306 HARMONY_DB_USER=harmony \
    run common::require_db_coordinates "test operation"
  assert_failure
  assert_output --partial "Database coordinates are incomplete for the test operation: HARMONY_DB_PASSWORD must be set"

  run common::require_db_coordinates "test operation"
  assert_failure
  assert_output --partial "HARMONY_DB_URL HARMONY_DB_HOST HARMONY_DB_PORT HARMONY_DB_USER HARMONY_DB_PASSWORD must be set"

  HARMONY_DB_URL=jdbc:mysql://db:3306/harmony HARMONY_DB_HOST=db HARMONY_DB_PORT=3306 HARMONY_DB_USER=harmony \
    HARMONY_DB_PASSWORD_FILE="${BATS_TEST_TMPDIR}/db.password" \
    run common::require_db_coordinates "test operation"
  assert_success
}

@test "common::apply_schema_migrations: applies both changelogs of the Access Point, the scheduler's under each setting it declares and under the main one's for the rest" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-common
  stub_log
  stub_database_recorder
  export_main_database
  COMMON_STAGE=unit
  runs="${BATS_TEST_TMPDIR}/database.runs"
  expected="${BATS_TEST_TMPDIR}/expected.runs"

  run common::apply_schema_migrations ap
  assert_success
  assert_output "INFO: Applying application database migrations.
INFO: Application database migrations applied
INFO: Applying scheduler database migrations.
INFO: Scheduler database migrations applied"
  {
    main_changelog_run db.changelog.xml
    main_changelog_run db.changelog-scheduler.xml
  } > "${expected}"
  assert_files_equal "${runs}" "${expected}"

  rm "${runs}"
  HARMONY_DB_SCHEMA=main_schema HARMONY_SCHEDULER_DB_SCHEMA=scheduler_schema run common::apply_schema_migrations ap
  assert_success
  assert_files_equal "${runs}" "${expected}"

  rm "${runs}"
  HARMONY_SCHEDULER_DB_PORT=3307 run common::apply_schema_migrations ap
  assert_success
  {
    main_changelog_run db.changelog.xml
    scheduler_wait_run main.unit.local 3307 main_user
    main_changelog_run db.changelog-scheduler.xml
  } > "${expected}"
  assert_files_equal "${runs}" "${expected}"

  rm "${runs}"
  HARMONY_SCHEDULER_DB_HOST=scheduler.unit.local \
    HARMONY_SCHEDULER_DB_URL=jdbc:mariadb://scheduler.unit.local:3306/scheduler_schema \
    HARMONY_SCHEDULER_DB_DRIVER=org.mariadb.jdbc.Driver \
    HARMONY_SCHEDULER_DB_USER=scheduler_user HARMONY_SCHEDULER_DB_PASSWORD=scheduler-secret \
    HARMONY_SCHEDULER_DB_TLS_MODE=preferred HARMONY_SCHEDULER_DB_TLS_CA_PATH=/etc/unit/scheduler-ca.pem \
    run common::apply_schema_migrations ap
  assert_success
  {
    main_changelog_run db.changelog.xml
    scheduler_wait_run scheduler.unit.local 3306 scheduler_user
    changelog_run db.changelog-scheduler.xml org.mariadb.jdbc.Driver scheduler_user preferred \
      /etc/unit/scheduler-ca.pem "" jdbc:mariadb://scheduler.unit.local:3306/scheduler_schema scheduler-secret
  } > "${expected}"
  assert_files_equal "${runs}" "${expected}"

  rm "${runs}"
  failing_changelog=db.changelog.xml
  stage_status=0
  common::apply_schema_migrations ap 2> "${BATS_TEST_TMPDIR}/stage.log" || stage_status=$?
  assert_equal "${stage_status}" 1
  main_changelog_run db.changelog.xml > "${expected}"
  assert_files_equal "${runs}" "${expected}"
  assert_file_not_contains "${BATS_TEST_TMPDIR}/stage.log" applied
}

@test "common::apply_schema_migrations: applies one changelog when the component is the SMP" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-common
  stub_log
  stub_database_recorder
  export_main_database
  COMMON_STAGE=unit

  HARMONY_SCHEDULER_DB_HOST=scheduler.unit.local run common::apply_schema_migrations smp

  assert_success
  assert_output "INFO: Applying application database migrations.
INFO: Application database migrations applied"
  main_changelog_run db.changelog.xml > "${BATS_TEST_TMPDIR}/expected.runs"
  assert_files_equal "${BATS_TEST_TMPDIR}/database.runs" "${BATS_TEST_TMPDIR}/expected.runs"
}

@test "common::apply_schema_migrations: hands the lock wait to both changelogs when the caller gives one and asks for SQL warnings under DEBUG alone" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-common
  stub_log
  stub_database_recorder
  export_main_database
  COMMON_STAGE=unit
  runs="${BATS_TEST_TMPDIR}/database.runs"
  expected="${BATS_TEST_TMPDIR}/expected.runs"

  HARMONY_LOG_LEVEL=INFO run common::apply_schema_migrations ap 1440
  assert_success
  {
    main_changelog_run db.changelog.xml " --changelog-lock-wait-minutes 1440"
    main_changelog_run db.changelog-scheduler.xml " --changelog-lock-wait-minutes 1440"
  } > "${expected}"
  assert_files_equal "${runs}" "${expected}"

  rm "${runs}"
  HARMONY_LOG_LEVEL=DEBUG run common::apply_schema_migrations ap
  assert_success
  {
    main_changelog_run db.changelog.xml " --sql-show-sql-warnings"
    main_changelog_run db.changelog-scheduler.xml " --sql-show-sql-warnings"
  } > "${expected}"
  assert_files_equal "${runs}" "${expected}"

  rm "${runs}"
  HARMONY_LOG_LEVEL=INFO run common::apply_schema_migrations ap
  assert_success
  {
    main_changelog_run db.changelog.xml
    main_changelog_run db.changelog-scheduler.xml
  } > "${expected}"
  assert_files_equal "${runs}" "${expected}"
}
