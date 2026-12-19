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

stub_debconf() {
  # shellcheck disable=SC2329 # called by the functions that read a template
  db_metaget() {
    RET="${template_defaults[$1]-}"
  }
  # shellcheck disable=SC2329 # called by deb::record_detected_db_type
  db_get() {
    RET=""
  }
  # shellcheck disable=SC2329 # called by deb::record_detected_db_type
  db_fget() {
    RET=false
  }
  # shellcheck disable=SC2329 # called by deb::record_detected_db_type
  db_set() {
    printf 'db_set %s %s\n' "$1" "$2" >> "${BATS_TEST_TMPDIR}/provisioning"
  }
}

stub_local_provisioning() {
  # shellcheck disable=SC2329 # called by deb::provision_local_database
  common::db_client_command() {
    printf '%s_client' "$1"
  }
  # shellcheck disable=SC2329 # started under the name common::db_client_command answers
  sql_client() {
    printf '%s\n' 11.8.3-MariaDB-ubu2404
  }
  # shellcheck disable=SC2329 # called by deb::record_detected_db_type
  deb::dropin_if_differs() {
    printf 'row %s %s %s\n' "$1" "$2" "$3" >> "${BATS_TEST_TMPDIR}/provisioning"
  }
  # shellcheck disable=SC2329 # called by deb::generate_missing_secret
  deb::generate_password() {
    printf '%s\n' generated-secret
  }
  # shellcheck disable=SC2329 # called by deb::generate_missing_secret
  deb::set_secret() {
    printf 'store %s\n' "$1" >> "${BATS_TEST_TMPDIR}/provisioning"
    [[ "${secret_store:-writable}" == writable ]] || return 1
    stored_secret="$2"
  }
  # shellcheck disable=SC2329 # called by deb::generate_missing_secret and deb::provision_local_database
  deb::get_secret() {
    local -n ref_test_get_secret_out="$2"
    # shellcheck disable=SC2034 # writes through the nameref into the caller-owned output
    ref_test_get_secret_out="${stored_secret:-}"
  }
  # shellcheck disable=SC2329 # called by deb::provision_local_database
  deb::setup_local_db() {
    printf 'setup %s\n' "$*" >> "${BATS_TEST_TMPDIR}/provisioning"
  }
}

stub_systemctl() {
  # shellcheck disable=SC2329 # started by the functions that read the unit
  systemctl() {
    printf '%s\n' "$*" >> "${BATS_TEST_TMPDIR}/systemctl.calls"
    case "$*" in
      daemon-reload) return "${systemctl_reload_status:-0}" ;;
      "show -p "*" --value") printf '%s\n' "${systemctl_answers[$3:manager]-}" ;;
      "show -p "*" --value harmony-ap.service") printf '%s\n' "${systemctl_answers[$3:unit]-}" ;;
      *) return 1 ;;
    esac
  }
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

@test "deb::get_config: tells a name the unit lacks from a name it sets empty, and deb::effective_db_value takes the default for the first alone" {
  prepare_deb_package harmony-ap
  # shellcheck source=components/shared/overlays/deb/usr/lib/component/lib/harmony-deb
  source "${BATS_TEST_TMPDIR}/harmony-ap/lib/harmony-deb"
  stub_debconf
  declare -A template_defaults=([harmony-ap/t-setting]=template-default)
  deb_unit_settings=([HARMONY_T_SET]=declared [HARMONY_T_EMPTY]="")
  local effective

  run deb::get_config HARMONY_T_ABSENT
  assert_failure 1
  refute_output
  effective=stale
  deb::effective_db_value effective HARMONY_T_ABSENT harmony-ap/t-setting
  assert_equal "${effective}" template-default

  run deb::get_config HARMONY_T_EMPTY
  assert_success
  refute_output
  effective=stale
  deb::effective_db_value effective HARMONY_T_EMPTY harmony-ap/t-setting
  assert_equal "${effective}" ""

  run deb::get_config HARMONY_T_SET
  assert_success
  assert_output declared
  deb::effective_db_value effective HARMONY_T_SET harmony-ap/t-setting
  assert_equal "${effective}" declared
}

@test "deb::declared_setting: prints the first name the service takes as given, an empty password among them and an empty URL not" {
  prepare_deb_package harmony-ap
  # shellcheck source=components/shared/overlays/deb/usr/lib/component/lib/harmony-deb
  source "${BATS_TEST_TMPDIR}/harmony-ap/lib/harmony-deb"

  deb_unit_settings=([HARMONY_DB_URL]="" [HARMONY_DB_PASSWORD]="")
  run deb::declared_setting HARMONY_DB_URL HARMONY_DB_PASSWORD HARMONY_DB_PASSWORD_FILE
  assert_success
  assert_output HARMONY_DB_PASSWORD

  deb_unit_settings=([HARMONY_DB_URL]=jdbc:mysql://db.example.org:3306/harmony_ap [HARMONY_DB_PASSWORD_FILE]=/etc/unit/db.password)
  run deb::declared_setting HARMONY_DB_URL HARMONY_DB_PASSWORD HARMONY_DB_PASSWORD_FILE
  assert_success
  assert_output HARMONY_DB_URL

  deb_unit_settings=([HARMONY_DB_URL]="" [HARMONY_DB_HOST]=db.example.org)
  run deb::declared_setting HARMONY_DB_URL HARMONY_DB_PASSWORD HARMONY_DB_PASSWORD_FILE
  assert_failure 1
  refute_output
}

@test "deb::provision_local_database: creates nothing and names the setting when the service's settings declare the URL, the password or its file" {
  prepare_deb_package harmony-ap
  # shellcheck source=components/shared/overlays/deb/usr/lib/component/lib/harmony-deb
  source "${BATS_TEST_TMPDIR}/harmony-ap/lib/harmony-deb"
  stub_log
  stub_debconf
  stub_local_provisioning
  declare -A template_defaults=([harmony-ap/database-host]=localhost)

  deb_unit_settings=([HARMONY_DB_URL]=jdbc:mysql://localhost:3306/site_schema)
  run deb::provision_local_database
  assert_success
  assert_output "INFO: The service's settings declare HARMONY_DB_URL, so the installer creates no database on this host. The schema and the user the service takes must exist."

  deb_unit_settings=([HARMONY_DB_PASSWORD]="")
  run deb::provision_local_database
  assert_success
  assert_output --partial "The service's settings declare HARMONY_DB_PASSWORD, so the installer creates no database on this host."

  deb_unit_settings=([HARMONY_DB_PASSWORD_FILE]=/etc/unit/db.password)
  run deb::provision_local_database
  assert_success
  assert_output --partial "The service's settings declare HARMONY_DB_PASSWORD_FILE, so the installer creates no database on this host."

  assert_file_not_exists "${BATS_TEST_TMPDIR}/provisioning"
}

@test "deb::provision_local_database: provisions under the schema the service's settings declare, with a generated password and the engine it reads" {
  prepare_deb_package harmony-ap
  # shellcheck source=components/shared/overlays/deb/usr/lib/component/lib/harmony-deb
  source "${BATS_TEST_TMPDIR}/harmony-ap/lib/harmony-deb"
  stub_log
  stub_debconf
  stub_local_provisioning
  declare -A template_defaults=(
    [harmony-ap/database-host]=localhost
    [harmony-ap/database-schema]=harmony_ap
    [harmony-ap/database-user]=harmony_ap
    [harmony-ap/database-type]=mysql
  )
  deb_unit_settings=([HARMONY_DB_SCHEMA]=site_schema)

  run deb::provision_local_database

  assert_success
  assert_output "INFO: Generated database password."
  provisioning="$(< "${BATS_TEST_TMPDIR}/provisioning")"
  assert_equal "${provisioning}" "db_set harmony-ap/database-type mariadb
row HARMONY_DB_TYPE mariadb mysql
store HARMONY_DB_PASSWORD
setup site_schema harmony_ap generated-secret mariadb sql_client admin_client"
}

@test "deb::provision_local_database: fails before it reaches the server when the generated password cannot be stored, under a caller that tests it" {
  prepare_deb_package harmony-ap
  # shellcheck source=components/shared/overlays/deb/usr/lib/component/lib/harmony-deb
  source "${BATS_TEST_TMPDIR}/harmony-ap/lib/harmony-deb"
  stub_log
  stub_debconf
  stub_local_provisioning
  declare -A template_defaults=(
    [harmony-ap/database-host]=localhost
    [harmony-ap/database-schema]=harmony_ap
    [harmony-ap/database-user]=harmony_ap
    [harmony-ap/database-type]=mysql
  )
  secret_store=refused

  provision_status=0
  deb::provision_local_database || provision_status=$?

  assert_equal "${provision_status}" 1
  assert_file_contains "${BATS_TEST_TMPDIR}/provisioning" "^store HARMONY_DB_PASSWORD$"
  assert_file_not_contains "${BATS_TEST_TMPDIR}/provisioning" "^setup "
}

@test "deb::require_readable_unit: refuses a failed reload, a unit that is not loaded, an empty answer and a channel systemd does not show" {
  prepare_deb_package harmony-ap
  # shellcheck source=components/shared/overlays/deb/usr/lib/component/lib/harmony-deb
  source "${BATS_TEST_TMPDIR}/harmony-ap/lib/harmony-deb"
  stub_log
  stub_systemctl

  declare -A systemctl_answers=([LoadState:unit]=loaded)
  run deb::require_readable_unit "test operation"
  assert_success
  refute_output
  calls="$(< "${BATS_TEST_TMPDIR}/systemctl.calls")"
  assert_equal "${calls%%$'\n'*}" daemon-reload

  systemctl_reload_status=1 run deb::require_readable_unit "test operation"
  assert_failure
  assert_output "ERROR: systemd could not reload its units, so the settings of the harmony-ap service cannot be read."

  systemctl_answers=([LoadState:unit]=masked)
  run deb::require_readable_unit "test operation"
  assert_failure
  assert_output "ERROR: systemd does not report the harmony-ap unit as loaded (LoadState=masked), so the settings of the service cannot be read."

  systemctl_answers=()
  run deb::require_readable_unit "test operation"
  assert_failure
  assert_output "ERROR: systemd does not report the harmony-ap unit as loaded (LoadState=unknown), so the settings of the service cannot be read."

  systemctl_answers=([LoadState:unit]=loaded [EnvironmentFiles:unit]="/etc/default/harmony-ap (ignore_errors=no)")
  run deb::require_readable_unit "test operation"
  assert_failure
  assert_output --partial "The harmony-ap service unit sets EnvironmentFile=, which this tool does not read."
  assert_output --partial "then re-run the test operation."
}

@test "deb::unit_environment: puts the unit over the manager and removes what UnsetEnvironment= names, by its name or by its name and value" {
  prepare_deb_package harmony-ap
  # shellcheck source=components/shared/overlays/deb/usr/lib/component/lib/harmony-deb
  source "${BATS_TEST_TMPDIR}/harmony-ap/lib/harmony-deb"
  stub_log
  stub_systemctl
  declare -A systemctl_answers=(
    [Environment:manager]="LANG=C.UTF-8 HARMONY_T_SHARED=manager HARMONY_T_MANAGER=kept"
    [Environment:unit]="HARMONY_T_SHARED=unit \"HARMONY_T_SPACED=two words\" HARMONY_T_NAMED=x HARMONY_T_MATCHED=same HARMONY_T_OTHER=kept"
    [UnsetEnvironment:unit]="HARMONY_T_NAMED HARMONY_T_MATCHED=same HARMONY_T_OTHER=different"
  )
  declare -A settings=([HARMONY_T_STALE]=1)

  deb::unit_environment settings "test operation"

  assert_equal "${settings[HARMONY_T_SHARED]}" unit
  assert_equal "${settings[HARMONY_T_MANAGER]}" kept
  assert_equal "${settings[HARMONY_T_SPACED]}" "two words"
  assert_equal "${settings[HARMONY_T_OTHER]}" kept
  assert_equal "${settings[LANG]}" C.UTF-8
  assert_equal "${#settings[@]}" 5
  assert_equal "${HARMONY_T_SHARED-absent}" absent
}
