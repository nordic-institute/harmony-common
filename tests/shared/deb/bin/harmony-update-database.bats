#!/usr/bin/env bats
load ../../../test_helper.bash

setup() {
  root="${BATS_TEST_TMPDIR}/root"
  package="${root}/usr/lib/harmony-ap"
  stubs="${BATS_TEST_TMPDIR}/stubs"
  run_credentials="${root}/run/credentials/harmony-ap.service"
  stored_credentials="${root}/var/lib/harmony-ap/security/credentials"
  mkdir -p "${package}/bin" "${package}/lib" "${stubs}/systemd-answers" "${run_credentials}" "${stored_credentials}"

  cp components/shared/overlays/common/usr/lib/component/lib/harmony-common "${package}/lib/"
  sed "s|/var/lib/|${root}/var/lib/|g" components/shared/overlays/deb/usr/lib/component/lib/harmony-deb \
    > "${package}/lib/harmony-deb"
  sed "s|/run/credentials/|${root}/run/credentials/|g" \
    components/shared/overlays/deb/usr/lib/component/bin/harmony-update-database \
    > "${package}/bin/harmony-update-database"
  assert_file_contains "${package}/lib/harmony-deb" "${root}/var/lib/"
  assert_file_contains "${package}/bin/harmony-update-database" "${root}/run/credentials/"
  unmoved="$(grep -F -e /var/lib/ -e /run/credentials/ "${package}/lib/harmony-deb" "${package}/bin/harmony-update-database" \
    | grep -v -F -e "${root}/var/lib/" -e "${root}/run/credentials/" || true)"
  assert_equal "${unmoved}" ""

  write_stub "${stubs}/id" <<'STUB'
case "$*" in
  -u) cat "${here}/current-user-id" ;;
  "-u harmony-ap" | "-g harmony-ap") echo 990 ;;
  *) exit 1 ;;
esac
STUB
  write_stub "${stubs}/systemctl" <<'STUB'
printf '%s\n' "$*" >> "${here}/systemctl.calls"
case "$*" in
  daemon-reload) exit 0 ;;
  "show -p "*" --value") asked=manager ;;
  "show -p "*" --value harmony-ap.service") asked=unit ;;
  *) exit 1 ;;
esac
if [[ -f "${here}/systemd-answers/$3.${asked}" ]]; then
  cat "${here}/systemd-answers/$3.${asked}"
fi
STUB
  write_stub "${stubs}/setpriv" <<'STUB'
printf '%s\n' "$@" > "${here}/setpriv.arguments"
STUB
  write_stub "${package}/bin/harmony-env" <<'STUB'
printf '%s\n' "$@" > "${here}/harmony-env.arguments"
env > "${here}/harmony-env.environment"
cat "${here}/resolved.records"
STUB
  write_stub "${package}/bin/harmony-database" <<'STUB'
{
  printf 'arguments: %s\n' "$*"
  printf 'password: %s\n' "${HARMONY_DB_PASSWORD-}"
} >> "${here}/harmony-database.runs"
STUB

  printf '%s\n' loaded > "${stubs}/systemd-answers/LoadState.unit"
  systemd_environment_list "PATH=${stubs}:${PATH}" > "${stubs}/systemd-answers/Environment.manager"
  unit_environment
  resolved_records "HARMONY_DB_PASSWORD=unit-secret"
}

write_stub() {
  {
    # shellcheck disable=SC2016 # the expansion belongs to the stub's shell
    printf '%s\n' '#!/usr/bin/env bash' 'here="$(dirname "$0")"'
    cat
  } > "$1"
  chmod +x "$1"
}

# The form systemctl show prints: each entry between double quotes, with the
# four characters a double quote escapes.
systemd_environment_list() {
  local entry list=""
  for entry in "$@"; do
    entry="${entry//\\/\\\\}"
    entry="${entry//\"/\\\"}"
    entry="${entry//\$/\\\$}"
    entry="${entry//\`/\\\`}"
    list+="${list:+ }\"${entry}\""
  done
  printf '%s\n' "${list}"
}

unit_environment() {
  systemd_environment_list "JAVA_HOME=${BATS_TEST_TMPDIR}/java" "$@" > "${stubs}/systemd-answers/Environment.unit"
}

resolved_records() {
  printf '%s\0' HARMONY_DB_HOST=db.unit.local HARMONY_DB_PORT=3306 HARMONY_DB_USER=unit \
    HARMONY_DB_URL=jdbc:mysql://db.unit.local:3306/unit_schema HARMONY_DB_DRIVER=com.mysql.cj.jdbc.Driver \
    HARMONY_DB_TLS_MODE=verify-full "$@" HARMONY_RESOLVE_DONE=1 > "${package}/bin/resolved.records"
}

update_database_as() {
  local bash_path
  bash_path="$(command -v bash)"
  printf '%s\n' "$1" > "${stubs}/current-user-id"
  shift
  run env -i PATH="${stubs}:${PATH}" "${bash_path}" "${package}/bin/harmony-update-database" "$@"
}

@test "harmony-update-database: stops as root when systemd does not report the unit as loaded" {
  printf '%s\n' masked > "${stubs}/systemd-answers/LoadState.unit"

  update_database_as 0

  assert_failure
  assert_output --partial "systemd does not report the harmony-ap unit as loaded (LoadState=masked)"
  assert_file_not_exists "${stubs}/setpriv.arguments"
}

@test "harmony-update-database: hands over as root to itself under the service account after a reload" {
  update_database_as 0

  assert_success
  calls="$(< "${stubs}/systemctl.calls")"
  assert_equal "${calls%%$'\n'*}" daemon-reload
  arguments="$(< "${stubs}/setpriv.arguments")"
  assert_equal "${arguments}" "--reuid
990
--regid
990
--init-groups
--reset-env
--no-new-privs
--
${package}/bin/harmony-update-database
--second-stage"
  assert_file_not_exists "${package}/bin/harmony-env.arguments"
}

@test "harmony-update-database: refuses an account that is neither root nor the service's" {
  update_database_as 1000

  assert_failure
  assert_output --partial "harmony-update-database runs as the service user on this platform. Start it with sudo (sudo harmony-update-database)"
  assert_file_not_exists "${stubs}/setpriv.arguments"
  assert_file_not_exists "${package}/bin/harmony-env.arguments"
}

@test "harmony-update-database: hands the resolver every name systemd gives the unit and migrates" {
  unit_environment HARMONY_DB_HOST=db.declared.local HARMONY_SERVER_PORT=8443 SITE_FLAG=1

  update_database_as 990 --second-stage

  assert_success
  assert_file_contains "${package}/bin/harmony-env.environment" "^HARMONY_DB_HOST=db.declared.local$"
  assert_file_contains "${package}/bin/harmony-env.environment" "^HARMONY_SERVER_PORT=8443$"
  assert_file_contains "${package}/bin/harmony-env.environment" "^SITE_FLAG=1$"
  runs="$(grep -e '^arguments: ' "${package}/bin/harmony-database.runs")"
  assert_equal "${runs}" "arguments: --mode wait-for-db --stage update-database --db-host db.unit.local --db-port 3306 --db-user unit
arguments: --mode liquibase --stage update-database --db-driver-class com.mysql.cj.jdbc.Driver --db-user unit --db-tls-mode verify-full --db-tls-ca-path  --changelog-file db.changelog.xml --indent-output -- update
arguments: --mode liquibase --stage update-database --db-driver-class com.mysql.cj.jdbc.Driver --db-user unit --db-tls-mode verify-full --db-tls-ca-path  --changelog-file db.changelog-scheduler.xml --indent-output -- update"
}

@test "harmony-update-database: lets a credential absent while the unit is stopped give way, the database's to the stored one declared as derived" {
  unit_environment "HARMONY_DB_PASSWORD_FILE=${run_credentials}/db.password" \
    "HARMONY_T_OTHER_PASSWORD_FILE=${run_credentials}/other.password"
  printf '%s\n' stored-secret > "${stored_credentials}/db.password"
  resolved_records

  update_database_as 990 --second-stage

  assert_success
  assert_file_contains "${package}/bin/harmony-env.environment" "^HARMONY_DB_PASSWORD_FILE=${stored_credentials}/db.password$"
  assert_file_not_contains "${package}/bin/harmony-env.environment" "^HARMONY_T_OTHER_PASSWORD_FILE="
  arguments="$(< "${package}/bin/harmony-env.arguments")"
  assert_equal "${arguments}" "resolve
--component
ap
--derived
HARMONY_NODE_ID
--derived
HARMONY_DB_PASSWORD_FILE"
  assert_file_contains "${package}/bin/harmony-database.runs" "^password: stored-secret$"
}

@test "harmony-update-database: keeps a credential that exists" {
  unit_environment "HARMONY_DB_PASSWORD_FILE=${run_credentials}/db.password"
  printf '%s\n' delivered-secret > "${run_credentials}/db.password"
  printf '%s\n' stored-secret > "${stored_credentials}/db.password"
  resolved_records

  update_database_as 990 --second-stage

  assert_success
  assert_file_contains "${package}/bin/harmony-env.environment" "^HARMONY_DB_PASSWORD_FILE=${run_credentials}/db.password$"
  arguments="$(< "${package}/bin/harmony-env.arguments")"
  assert_equal "${arguments}" "resolve
--component
ap
--derived
HARMONY_NODE_ID"
  assert_file_contains "${package}/bin/harmony-database.runs" "^password: delivered-secret$"
}

@test "harmony-update-database: refuses a CA payload before any connection" {
  unit_environment HARMONY_SCHEDULER_DB_TLS_CA_B64=Q0E=

  update_database_as 990 --second-stage

  assert_failure
  assert_output --partial "HARMONY_SCHEDULER_DB_TLS_CA_B64 is set: place the CA file on this host and point HARMONY_SCHEDULER_DB_TLS_CA_PATH at it instead."
  assert_file_not_exists "${package}/bin/harmony-database.runs"
}

@test "harmony-update-database: ends naming where a password is given when the main one is empty, before any connection" {
  resolved_records

  update_database_as 990 --second-stage

  assert_failure
  assert_output --partial "HARMONY_DB_PASSWORD is empty. Give it to the installer, declare it in a drop-in, or write it into ${stored_credentials}/db.password."
  assert_file_not_exists "${package}/bin/harmony-database.runs"
}
