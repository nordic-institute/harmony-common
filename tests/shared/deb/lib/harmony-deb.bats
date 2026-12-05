#!/usr/bin/env bats
load ../../../test_helper.bash

prepare_deb_package() {
  local package_dir="${BATS_TEST_TMPDIR}/$1"
  mkdir -p "${package_dir}/lib"
  cp components/shared/overlays/deb/usr/lib/component/lib/harmony-deb "${package_dir}/lib/"
  cp components/shared/overlays/common/usr/lib/component/lib/harmony-common "${package_dir}/lib/"
}

stub_dropins() {
  # shellcheck disable=SC2329 # called by deb::config_or_empty
  deb::get_config() {
    printf '%s\n' "$1" >> "${BATS_TEST_TMPDIR}/reads"
    [[ "$1" != "${unreadable_dropin_name:-}" ]] || return 2
    [[ -n "${dropin_values[$1]+set}" ]] || return 1
    printf '%s' "${dropin_values[$1]}"
  }
  # shellcheck disable=SC2329 # called by deb::settle_db_tls_rows
  deb::upsert_keyvalue() {
    printf 'set %s %s\n' "$2" "$3" >> "${BATS_TEST_TMPDIR}/rows"
  }
  # shellcheck disable=SC2329 # called by deb::settle_db_tls_rows
  deb::clear_dropin() {
    printf 'clear %s\n' "$1" >> "${BATS_TEST_TMPDIR}/rows"
  }
}

settle_ap_rows() {
  deb::settle_db_tls_rows "$1" HARMONY_SCHEDULER_DB_HOST HARMONY_SCHEDULER_DB_URL HARMONY_SCHEDULER_DB_TLS_MODE
}

@test "deb::prepare_file: creates the file with the given content and mode when it is absent" {
  prepare_deb_package harmony-ap
  # shellcheck source=components/shared/overlays/deb/usr/lib/component/lib/harmony-deb
  source "${BATS_TEST_TMPDIR}/harmony-ap/lib/harmony-deb"
  stub_log
  user="$(id -un)"
  group="$(id -gn)"
  content=$'first line\nsecond line\n\n'
  file="${BATS_TEST_TMPDIR}/absent/file"
  printf '%s' "${content}" > "${BATS_TEST_TMPDIR}/expected"

  run deb::prepare_file "${file}" "${user}:${group}" 0640 022 "${content}"

  assert_success
  run cmp "${BATS_TEST_TMPDIR}/expected" "${file}"
  assert_success
  assert_file_permission 640 "${file}"
}

@test "deb::prepare_file: keeps the content and applies the mode when the file exists" {
  prepare_deb_package harmony-ap
  # shellcheck source=components/shared/overlays/deb/usr/lib/component/lib/harmony-deb
  source "${BATS_TEST_TMPDIR}/harmony-ap/lib/harmony-deb"
  stub_log
  user="$(id -un)"
  group="$(id -gn)"
  file="${BATS_TEST_TMPDIR}/existing"
  printf '%s' $'kept line\n\n' > "${file}"
  chmod 0600 "${file}"
  cp "${file}" "${BATS_TEST_TMPDIR}/expected"

  run deb::prepare_file "${file}" "${user}:${group}" 0644 022 $'other content\n'

  assert_success
  run cmp "${BATS_TEST_TMPDIR}/expected" "${file}"
  assert_success
  assert_file_permission 644 "${file}"
}

@test "deb::settle_db_tls_rows: declares preferred for the main database when its host is localhost and no drop-in sets its URL" {
  prepare_deb_package harmony-ap
  # shellcheck source=components/shared/overlays/deb/usr/lib/component/lib/harmony-deb
  source "${BATS_TEST_TMPDIR}/harmony-ap/lib/harmony-deb"
  stub_log
  stub_dropins
  declare -A dropin_values=()

  run settle_ap_rows localhost

  assert_success
  rows="$(< "${BATS_TEST_TMPDIR}/rows")"
  assert_equal "${rows}" $'set HARMONY_DB_TLS_MODE preferred\nclear HARMONY_SCHEDULER_DB_TLS_MODE'
}

@test "deb::settle_db_tls_rows: removes the main row when the host is another or a drop-in sets the URL" {
  prepare_deb_package harmony-ap
  # shellcheck source=components/shared/overlays/deb/usr/lib/component/lib/harmony-deb
  source "${BATS_TEST_TMPDIR}/harmony-ap/lib/harmony-deb"
  stub_log
  stub_dropins
  declare -A dropin_values=()

  run settle_ap_rows db.example.org
  assert_success
  rows="$(< "${BATS_TEST_TMPDIR}/rows")"
  assert_equal "${rows}" $'clear HARMONY_DB_TLS_MODE\nclear HARMONY_SCHEDULER_DB_TLS_MODE'

  : > "${BATS_TEST_TMPDIR}/rows"
  run settle_ap_rows 127.0.0.1
  assert_success
  rows="$(< "${BATS_TEST_TMPDIR}/rows")"
  assert_equal "${rows}" $'clear HARMONY_DB_TLS_MODE\nclear HARMONY_SCHEDULER_DB_TLS_MODE'

  : > "${BATS_TEST_TMPDIR}/rows"
  run settle_ap_rows ::1
  assert_success
  rows="$(< "${BATS_TEST_TMPDIR}/rows")"
  assert_equal "${rows}" $'clear HARMONY_DB_TLS_MODE\nclear HARMONY_SCHEDULER_DB_TLS_MODE'

  : > "${BATS_TEST_TMPDIR}/rows"
  dropin_values=([HARMONY_DB_URL]=jdbc:mysql://db.example.org:3306/harmony_ap)
  run settle_ap_rows localhost
  assert_success
  rows="$(< "${BATS_TEST_TMPDIR}/rows")"
  assert_equal "${rows}" $'clear HARMONY_DB_TLS_MODE\nclear HARMONY_SCHEDULER_DB_TLS_MODE'
}

@test "deb::settle_db_tls_rows: leaves the scheduler to the main row when it declares neither a host nor a URL or shares the main's locality" {
  prepare_deb_package harmony-ap
  # shellcheck source=components/shared/overlays/deb/usr/lib/component/lib/harmony-deb
  source "${BATS_TEST_TMPDIR}/harmony-ap/lib/harmony-deb"
  stub_log
  stub_dropins

  declare -A dropin_values=()
  run settle_ap_rows localhost
  assert_success
  rows="$(< "${BATS_TEST_TMPDIR}/rows")"
  assert_equal "${rows}" $'set HARMONY_DB_TLS_MODE preferred\nclear HARMONY_SCHEDULER_DB_TLS_MODE'

  : > "${BATS_TEST_TMPDIR}/rows"
  dropin_values=([HARMONY_SCHEDULER_DB_HOST]=localhost)
  run settle_ap_rows localhost
  assert_success
  rows="$(< "${BATS_TEST_TMPDIR}/rows")"
  assert_equal "${rows}" $'set HARMONY_DB_TLS_MODE preferred\nclear HARMONY_SCHEDULER_DB_TLS_MODE'

  : > "${BATS_TEST_TMPDIR}/rows"
  dropin_values=()
  run settle_ap_rows db.example.org
  assert_success
  rows="$(< "${BATS_TEST_TMPDIR}/rows")"
  assert_equal "${rows}" $'clear HARMONY_DB_TLS_MODE\nclear HARMONY_SCHEDULER_DB_TLS_MODE'

  : > "${BATS_TEST_TMPDIR}/rows"
  dropin_values=([HARMONY_SCHEDULER_DB_HOST]=scheduler.example.org)
  run settle_ap_rows db.example.org
  assert_success
  rows="$(< "${BATS_TEST_TMPDIR}/rows")"
  assert_equal "${rows}" $'clear HARMONY_DB_TLS_MODE\nclear HARMONY_SCHEDULER_DB_TLS_MODE'
}

@test "deb::settle_db_tls_rows: declares verify-full for a scheduler that is not local beside a local main" {
  prepare_deb_package harmony-ap
  # shellcheck source=components/shared/overlays/deb/usr/lib/component/lib/harmony-deb
  source "${BATS_TEST_TMPDIR}/harmony-ap/lib/harmony-deb"
  stub_log
  stub_dropins

  declare -A dropin_values=([HARMONY_SCHEDULER_DB_HOST]=scheduler.example.org)
  run settle_ap_rows localhost
  assert_success
  rows="$(< "${BATS_TEST_TMPDIR}/rows")"
  assert_equal "${rows}" $'set HARMONY_DB_TLS_MODE preferred\nset HARMONY_SCHEDULER_DB_TLS_MODE verify-full'

  : > "${BATS_TEST_TMPDIR}/rows"
  dropin_values=(
    [HARMONY_SCHEDULER_DB_HOST]=localhost
    [HARMONY_SCHEDULER_DB_URL]=jdbc:mysql://scheduler.example.org:3306/harmony_ap
  )
  run settle_ap_rows localhost
  assert_success
  rows="$(< "${BATS_TEST_TMPDIR}/rows")"
  assert_equal "${rows}" $'set HARMONY_DB_TLS_MODE preferred\nset HARMONY_SCHEDULER_DB_TLS_MODE verify-full'

  : > "${BATS_TEST_TMPDIR}/rows"
  dropin_values=([HARMONY_SCHEDULER_DB_URL]=jdbc:mysql://scheduler.example.org:3306/harmony_ap)
  run settle_ap_rows localhost
  assert_success
  rows="$(< "${BATS_TEST_TMPDIR}/rows")"
  assert_equal "${rows}" $'set HARMONY_DB_TLS_MODE preferred\nset HARMONY_SCHEDULER_DB_TLS_MODE verify-full'
}

@test "deb::settle_db_tls_rows: declares preferred for a local scheduler beside a main that is not local" {
  prepare_deb_package harmony-ap
  # shellcheck source=components/shared/overlays/deb/usr/lib/component/lib/harmony-deb
  source "${BATS_TEST_TMPDIR}/harmony-ap/lib/harmony-deb"
  stub_log
  stub_dropins

  declare -A dropin_values=([HARMONY_SCHEDULER_DB_HOST]=localhost)
  run settle_ap_rows db.example.org
  assert_success
  rows="$(< "${BATS_TEST_TMPDIR}/rows")"
  assert_equal "${rows}" $'clear HARMONY_DB_TLS_MODE\nset HARMONY_SCHEDULER_DB_TLS_MODE preferred'

  : > "${BATS_TEST_TMPDIR}/rows"
  dropin_values=(
    [HARMONY_DB_URL]=jdbc:mysql://db.example.org:3306/harmony_ap
    [HARMONY_SCHEDULER_DB_HOST]=localhost
  )
  run settle_ap_rows localhost
  assert_success
  rows="$(< "${BATS_TEST_TMPDIR}/rows")"
  assert_equal "${rows}" $'clear HARMONY_DB_TLS_MODE\nset HARMONY_SCHEDULER_DB_TLS_MODE preferred'
}

@test "deb::settle_db_tls_rows: reads and writes no scheduler name when no second datasource is given" {
  prepare_deb_package harmony-smp
  # shellcheck source=components/shared/overlays/deb/usr/lib/component/lib/harmony-deb
  source "${BATS_TEST_TMPDIR}/harmony-smp/lib/harmony-deb"
  stub_log
  stub_dropins
  declare -A dropin_values=([HARMONY_SCHEDULER_DB_URL]=jdbc:mysql://scheduler.example.org:3306/harmony_ap)

  run deb::settle_db_tls_rows localhost

  assert_success
  reads="$(< "${BATS_TEST_TMPDIR}/reads")"
  assert_equal "${reads}" HARMONY_DB_URL
  rows="$(< "${BATS_TEST_TMPDIR}/rows")"
  assert_equal "${rows}" 'set HARMONY_DB_TLS_MODE preferred'
}

@test "deb::settle_db_tls_rows: refuses and writes nothing when a drop-in line cannot be read" {
  prepare_deb_package harmony-ap
  # shellcheck source=components/shared/overlays/deb/usr/lib/component/lib/harmony-deb
  source "${BATS_TEST_TMPDIR}/harmony-ap/lib/harmony-deb"
  stub_log
  stub_dropins
  declare -A dropin_values=()
  unreadable_dropin_name=HARMONY_SCHEDULER_DB_URL

  run settle_ap_rows localhost

  assert_failure
  assert_output --partial "Refusing to continue: an Environment= line of the drop-ins could not be read"
  assert_file_not_exists "${BATS_TEST_TMPDIR}/rows"
}
