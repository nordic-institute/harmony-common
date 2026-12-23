#!/usr/bin/env bats
# shellcheck extended-analysis=local # the full analysis is slow here
load ../../../test_helper.bash

prepare_database_package() {
  local package_dir="${BATS_TEST_TMPDIR}/$1"
  mkdir -p "${package_dir}/bin" "${package_dir}/lib"
  cp components/shared/overlays/common/usr/lib/component/bin/harmony-database "${package_dir}/bin/"
  cp components/shared/overlays/common/usr/lib/component/lib/harmony-common "${package_dir}/lib/"
}

stub_db_client_command() {
  # shellcheck disable=SC2329 # called by database::main to select the client
  common::db_client_command() {
    printf '%s\n' sql_client
  }
  # shellcheck disable=SC2329 # started under the name common::db_client_command answers
  sql_client() {
    local statement="${*: -1}" step
    case "${statement}" in
      *information_schema.tables*) step=history-table ;;
      *'FILENAME IN'*) step=history-names ;;
      *'CREATE TABLE IF NOT EXISTS'*) step=settle ;;
      *innodb_snapshot_isolation*) step=isolation-probe ;;
      *'WHERE LOCKED=1'*) step=lock-holder ;;
      *) step=unknown ;;
    esac
    printf '%s\n' "${step}" >> "${BATS_TEST_TMPDIR}/calls"
    printf '%s\n' "$@" > "${BATS_TEST_TMPDIR}/${step}.arguments"
    if [[ -z "${client_answers[${step}]+set}" ]]; then
      printf 'client: no answer to the %s statement\n' "${step}" >&2
      return 1
    fi
    printf '%s\n' "${client_answers[${step}]}"
  }
}

stub_liquibase() {
  local status="$1" report="${2:-}"
  printf '%s\n' "${status}" > "${BATS_TEST_TMPDIR}/liquibase.status"
  if [[ -n "${report}" ]]; then
    printf '%s\n' "${report}" > "${BATS_TEST_TMPDIR}/liquibase.report"
  fi
  cat > "${BATS_TEST_TMPDIR}/liquibase" <<'RECORDER'
#!/usr/bin/env bash
here="$(dirname "$0")"
printf '%s\n' liquibase >> "${here}/calls"
printf '%s\n' "$@" > "${here}/liquibase.arguments"
env > "${here}/liquibase.environment"
if [[ -f "${here}/liquibase.report" ]]; then
  cat "${here}/liquibase.report"
fi
exit "$(< "${here}/liquibase.status")"
RECORDER
  chmod +x "${BATS_TEST_TMPDIR}/liquibase"
}

main_liquibase_without_environment_mode() {
  HARMONY_DB_PASSWORD=unit-secret database::main --mode liquibase --db-user unit \
    --liquibase-home "${BATS_TEST_TMPDIR}" --driver-dir "${BATS_TEST_TMPDIR}" \
    --search-path "${BATS_TEST_TMPDIR}" --changelog-file db.changelog.xml "$@"
}

main_liquibase() {
  HARMONY_DB_TLS_MODE="${HARMONY_DB_TLS_MODE-verify-full}" main_liquibase_without_environment_mode "$@"
}

fill_liquibase_globals() {
  database_driver_class=com.mysql.cj.jdbc.Driver
  database_url=jdbc:mysql://db.unit.local:3306/unit_schema
  database_host=db.unit.local
  database_port=3306
  database_schema=unit_schema
  database_user=unit
  database_password="unit-secret"
  database_liquibase_home="${BATS_TEST_TMPDIR}"
  database_driver_dir="${BATS_TEST_TMPDIR}"
  database_search_path="${BATS_TEST_TMPDIR}"
  database_changelog_file=db.changelog.xml
  database_sql_show_sql_warnings=false
  database_liquibase_passthrough_args=(update)
  database_client_sql=sql_client
  database_client_tls_options=()
}

@test "database::parse_url: splits host, port and schema when the URL has a schema" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-database

  run database::parse_url "jdbc:mysql://host.example.com:3306/myschema?p=1"
  assert_success
  assert_output $'host.example.com\n3306\nmyschema'

  run database::parse_url jdbc:mariadb://db.example.com:3307/sch
  assert_success
  assert_output $'db.example.com\n3307\nsch'

  run database::parse_url jdbc:mysql://host.example.com/myschema
  assert_success
  assert_output $'host.example.com\n\nmyschema'

  run database::parse_url "jdbc:mariadb://[2001:db8::1]:3307/sch"
  assert_success
  assert_output $'2001:db8::1\n3307\nsch'

  run database::parse_url "jdbc:mysql://[::1]/sch"
  assert_success
  assert_output $'::1\n\nsch'

  run database::parse_url jdbc:mysql://h:3306/sch/extra
  assert_success
  assert_output $'h\n3306\nsch/extra'
}

@test "database::parse_url: refuses when the URL has no schema or names a user before the host" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-database
  stub_log

  run database::parse_url jdbc:mysql://host.example.com:3306
  assert_failure
  assert_output --partial "schema is required in URL"

  run database::parse_url "jdbc:mysql://unit:first/second@host.example.com:3306/myschema?p=1"
  assert_failure
  assert_output --partial "the URL names a user before the host"
  refute_output --partial first
  refute_output --partial second
}

@test "database::build_url: composes the URL from the tuple and takes the default type and port when either is empty" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-database

  run database::build_url mysql localhost 3306 harmony_ap verify-full
  assert_success
  assert_output "jdbc:mysql://localhost:3306/harmony_ap?sslMode=verify_identity&allowPublicKeyRetrieval=true&connectionTimeZone=UTC"

  run database::build_url mariadb db.example.com 3307 sch verify-full
  assert_success
  assert_output "jdbc:mariadb://db.example.com:3307/sch?sslMode=verify-full&serverSslCert=${DATABASE_SYSTEM_CA_BUNDLE}&connectionTimeZone=UTC"

  run database::build_url "" h 3306 s verify-full
  assert_success
  assert_output "jdbc:mysql://h:3306/s?sslMode=verify_identity&allowPublicKeyRetrieval=true&connectionTimeZone=UTC"

  run database::build_url mysql h "" s verify-full
  assert_success
  assert_output "jdbc:mysql://h:${DATABASE_DEFAULT_PORT}/s?sslMode=verify_identity&allowPublicKeyRetrieval=true&connectionTimeZone=UTC"

  run database::build_url mysql 2001:db8::1 3306 sch verify-full
  assert_success
  assert_output "jdbc:mysql://[2001:db8::1]:3306/sch?sslMode=verify_identity&allowPublicKeyRetrieval=true&connectionTimeZone=UTC"
}

@test "database::build_url: refuses when the tuple lacks a host or a schema, names a type it does not know or comes with no mode" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-database
  stub_log

  run database::build_url mysql "" 3306 sch
  assert_failure
  assert_output --partial "Missing required database host"

  run database::build_url mysql h 3306 ""
  assert_failure
  assert_output --partial "Missing required database schema"

  run database::build_url postgresql h 3306 s
  assert_failure
  assert_output --partial "Unsupported database type: 'postgresql'"

  run database::build_url mysql h 3306 s
  assert_failure
  assert_output --partial "Unsupported database TLS mode: ''"
}

@test "database::type_from_url: refuses when the URL's scheme names no supported engine" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-database
  stub_log

  run database::type_from_url jdbc:postgresql://h:5432/s

  assert_failure
  assert_output --partial "Cannot determine database type for URL: jdbc:postgresql:"
  refute_output --partial "h:5432"
}

@test "database::client_tls_options: words the posture in the client's own options" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-database
  stub_log

  run database::client_tls_options mysql disabled
  assert_success
  assert_output $'--ssl-mode=DISABLED\n--get-server-public-key'

  run database::client_tls_options mysql preferred
  assert_success
  assert_output $'--ssl-mode=PREFERRED\n--get-server-public-key'

  run database::client_tls_options mysql verify-ca /etc/ca.pem
  assert_success
  assert_output $'--ssl-mode=VERIFY_CA\n--ssl-ca=/etc/ca.pem'

  run database::client_tls_options mysql verify-full /etc/ca.pem
  assert_success
  assert_output $'--ssl-mode=VERIFY_IDENTITY\n--ssl-ca=/etc/ca.pem'

  run database::client_tls_options mariadb disabled
  assert_success
  assert_output --skip-ssl

  run database::client_tls_options mariadb preferred
  assert_success
  assert_output $'--ssl\n--skip-ssl-verify-server-cert'

  run --separate-stderr database::client_tls_options mariadb verify-ca /etc/ca.pem
  assert_success
  assert_output $'--ssl-ca=/etc/ca.pem\n--ssl-verify-server-cert'

  run database::client_tls_options mariadb verify-full /etc/ca.pem
  assert_success
  assert_output $'--ssl-ca=/etc/ca.pem\n--ssl-verify-server-cert'
}

@test "database::client_tls_options: reads the family when the command is an administrative one" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-database

  run database::client_tls_options mariadb-admin preferred
  assert_success
  assert_output $'--ssl\n--skip-ssl-verify-server-cert'

  run database::client_tls_options mysqladmin preferred
  assert_success
  assert_output $'--ssl-mode=PREFERRED\n--get-server-public-key'
}

@test "database::client_tls_options: verifies against the system bundle when a verify mode has no CA" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-database

  run database::client_tls_options mysql verify-full
  assert_success
  assert_output $'--ssl-mode=VERIFY_IDENTITY\n'"--ssl-ca=${DATABASE_SYSTEM_CA_BUNDLE}"

  run database::client_tls_options mariadb verify-full
  assert_success
  assert_output "--ssl-ca=${DATABASE_SYSTEM_CA_BUNDLE}"$'\n--ssl-verify-server-cert'
}

@test "database::client_tls_options: says once that verify-ca is applied as full verification when the client is MariaDB's" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-database
  stub_log

  run --separate-stderr database::client_tls_options mariadb verify-ca /etc/ca.pem
  assert_success
  assert_output $'--ssl-ca=/etc/ca.pem\n--ssl-verify-server-cert'
  assert_stderr --partial "applied by the MariaDB client family as full verification"

  run --separate-stderr database::client_tls_options mysql verify-ca /etc/ca.pem
  assert_success
  assert_output $'--ssl-mode=VERIFY_CA\n--ssl-ca=/etc/ca.pem'
  refute_stderr
}

@test "database::client_tls_options: refuses when the mode is outside the four" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-database
  stub_log

  run database::client_tls_options mysql required

  assert_failure
  assert_output --partial "unsupported database TLS mode 'required'"
}

@test "database::tls_file_name: refuses when the datasource is neither main nor scheduler" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-database
  stub_log

  run database::tls_file_name quartz db-ca.pem
  assert_failure
  assert_output --partial "unknown datasource 'quartz'"

  run database::tls_ca_payload_path quartz /run/harmony-ap
  assert_failure
  assert_output --partial "unknown datasource 'quartz'"
}

@test "database::tls_ca_payload_path: names a file under the runtime directory, the scheduler's apart from the main one" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-database

  main_file="$(database::tls_ca_payload_path main /run/harmony-ap)"
  scheduler_file="$(database::tls_ca_payload_path scheduler /run/harmony-ap)"

  assert_equal "${main_file%/*}" /run/harmony-ap
  assert_equal "${scheduler_file%/*}" /run/harmony-ap
  assert_not_equal "${scheduler_file}" "${main_file}"
}

@test "database::tls_effective_ca_path: answers the payload's file when a payload is set, else the configured path, else nothing" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-database
  payload_file="$(database::tls_ca_payload_path main /run/x)"

  run database::tls_effective_ca_path main /etc/ca.pem payload /run/x
  assert_success
  assert_output "${payload_file}"

  run database::tls_effective_ca_path main /etc/ca.pem "" /run/x
  assert_success
  assert_output /etc/ca.pem

  run database::tls_effective_ca_path main "" "" /run/x
  assert_success
  refute_output
}

@test "database::tls_composes_provider: answers yes only when the engine is MySQL, the mode verifies and a CA is given" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-database

  run database::tls_composes_provider mysql verify-full /etc/x/ca.pem
  assert_success

  run database::tls_composes_provider mysql verify-ca /etc/x/ca.pem
  assert_success

  run database::tls_composes_provider mysql preferred /etc/x/ca.pem
  assert_failure

  run database::tls_composes_provider mysql verify-full ""
  assert_failure

  run database::tls_composes_provider mariadb verify-full /etc/x/ca.pem
  assert_failure
}

@test "database::tls_refuse_unembeddable: passes when the path is plain and absolute" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-database

  run database::tls_refuse_unembeddable HARMONY_DB_TLS_CA_PATH /etc/harmony-ap/db-ca.pem

  assert_success
}

@test "database::tls_refuse_unembeddable: refuses when the path carries a character the URL reserves or is relative" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-database
  stub_log

  run database::tls_refuse_unembeddable HARMONY_DB_TLS_CA_PATH "/etc/ca?x.pem"
  assert_failure
  assert_output --partial "HARMONY_DB_TLS_CA_PATH cannot be embedded in the JDBC URL"

  run database::tls_refuse_unembeddable HARMONY_DB_TLS_CA_PATH "/etc/ca&x.pem"
  assert_failure
  assert_output --partial "HARMONY_DB_TLS_CA_PATH cannot be embedded in the JDBC URL"

  run database::tls_refuse_unembeddable HARMONY_DB_TLS_CA_PATH "/etc/ca#x.pem"
  assert_failure
  assert_output --partial "HARMONY_DB_TLS_CA_PATH cannot be embedded in the JDBC URL"

  run database::tls_refuse_unembeddable HARMONY_DB_TLS_CA_PATH "/etc/ca%x.pem"
  assert_failure
  assert_output --partial "HARMONY_DB_TLS_CA_PATH cannot be embedded in the JDBC URL"

  run database::tls_refuse_unembeddable HARMONY_DB_TLS_CA_PATH "/etc/ca+x.pem"
  assert_failure
  assert_output --partial "HARMONY_DB_TLS_CA_PATH cannot be embedded in the JDBC URL"

  run database::tls_refuse_unembeddable HARMONY_DB_TLS_CA_PATH "/etc/ca x.pem"
  assert_failure
  assert_output --partial "HARMONY_DB_TLS_CA_PATH cannot be embedded in the JDBC URL"

  run database::tls_refuse_unembeddable HARMONY_RUNTIME_DIR relative/dir
  assert_failure
  assert_output --partial "HARMONY_RUNTIME_DIR cannot be embedded in the JDBC URL"
}

@test "database::tls_url_params: words the posture in each driver's parameters when the mode and the CA vary" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-database

  run database::tls_url_params mysql disabled ""
  assert_success
  assert_output sslMode=disabled

  run database::tls_url_params mysql verify-ca /etc/x/db-ca.pem
  assert_success
  assert_output "sslMode=verify_ca&propertiesTransform=${DATABASE_TLS_TRANSFORM_CLASS}&trustCertificateKeyStoreUrl=file:///etc/x/db-ca.pem&trustCertificateKeyStoreType=${DATABASE_TLS_KEYSTORE_TYPE}&fallbackToSystemTrustStore=false"

  run database::tls_url_params mysql verify-full ""
  assert_success
  assert_output sslMode=verify_identity

  run database::tls_url_params mysql preferred /etc/x/db-ca.pem
  assert_success
  assert_output sslMode=preferred

  run database::tls_url_params mariadb disabled ""
  assert_success
  assert_output sslMode=disable

  run database::tls_url_params mariadb preferred /etc/x/db-ca.pem
  assert_success
  assert_output sslMode=disable

  run database::tls_url_params mariadb verify-ca /etc/x/db-ca.pem
  assert_success
  assert_output "sslMode=verify-ca&serverSslCert=/etc/x/db-ca.pem"

  run database::tls_url_params mariadb verify-full /etc/x/db-ca.pem
  assert_success
  assert_output "sslMode=verify-full&serverSslCert=/etc/x/db-ca.pem"

  run database::tls_url_params mariadb verify-full ""
  assert_success
  assert_output "sslMode=verify-full&serverSslCert=${DATABASE_SYSTEM_CA_BUNDLE}"

  run database::tls_url_params mariadb verify-ca ""
  assert_success
  assert_output "sslMode=verify-ca&serverSslCert=${DATABASE_SYSTEM_CA_BUNDLE}"
}

@test "database::tls_url_params: refuses when the mode is outside the four" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-database
  stub_log

  run database::tls_url_params mysql required ""

  assert_failure
  assert_output --partial "Unsupported database TLS mode: 'required'"
}

@test "database::url_with_tls_params: starts a query or appends to one when the URL is explicit" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-database

  run database::url_with_tls_params jdbc:mysql://h:3306/s mysql preferred ""
  assert_success
  assert_output "jdbc:mysql://h:3306/s?sslMode=preferred"

  run database::url_with_tls_params "jdbc:mariadb://h:3306/s?connectionTimeZone=UTC" mariadb verify-full /etc/x/ca.pem
  assert_success
  assert_output "jdbc:mariadb://h:3306/s?connectionTimeZone=UTC&sslMode=verify-full&serverSslCert=/etc/x/ca.pem"

  run database::url_with_tls_params jdbc:mariadb://h:3306/s mariadb verify-full ""
  assert_success
  assert_output "jdbc:mariadb://h:3306/s?sslMode=verify-full&serverSslCert=${DATABASE_SYSTEM_CA_BUNDLE}"
}

@test "database::url_refuse_tls_parameters: passes when no parameter of the posture is in the URL" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-database

  run database::url_refuse_tls_parameters HARMONY_DB_URL HARMONY_DB_TLS_MODE HARMONY_DB_TLS_CA_PATH \
    "jdbc:mysql://h:3306/s?connectionTimeZone=UTC&allowPublicKeyRetrieval=true"
  assert_success

  run database::url_refuse_tls_parameters HARMONY_DB_URL HARMONY_DB_TLS_MODE HARMONY_DB_TLS_CA_PATH \
    jdbc:mysql://h:3306/s
  assert_success

  run database::url_refuse_tls_parameters HARMONY_DB_URL HARMONY_DB_TLS_MODE HARMONY_DB_TLS_CA_PATH \
    "jdbc:mysql://h:3306/s?connectionTimeZone=UTC&%20sslMode%20=x"
  assert_success
}

@test "database::url_refuse_tls_parameters: refuses naming the driver parameter when the URL carries one" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-database
  stub_log

  run database::url_refuse_tls_parameters HARMONY_DB_URL HARMONY_DB_TLS_MODE HARMONY_DB_TLS_CA_PATH \
    "jdbc:mysql://h:3306/s?connectionTimeZone=UTC&sslMode=x"
  assert_failure
  assert_output --partial "HARMONY_DB_URL carries the driver parameter 'sslMode'"

  run database::url_refuse_tls_parameters HARMONY_DB_URL HARMONY_DB_TLS_MODE HARMONY_DB_TLS_CA_PATH \
    "jdbc:mysql://h:3306/s?connectionTimeZone=UTC&useSSL=x"
  assert_failure
  assert_output --partial "HARMONY_DB_URL carries the driver parameter 'useSSL'"

  run database::url_refuse_tls_parameters HARMONY_DB_URL HARMONY_DB_TLS_MODE HARMONY_DB_TLS_CA_PATH \
    "jdbc:mysql://h:3306/s?connectionTimeZone=UTC&requireSSL=x"
  assert_failure
  assert_output --partial "HARMONY_DB_URL carries the driver parameter 'requireSSL'"

  run database::url_refuse_tls_parameters HARMONY_DB_URL HARMONY_DB_TLS_MODE HARMONY_DB_TLS_CA_PATH \
    "jdbc:mysql://h:3306/s?connectionTimeZone=UTC&SSLMODE=x"
  assert_failure
  assert_output --partial "HARMONY_DB_URL carries the driver parameter 'SSLMODE'"

  run database::url_refuse_tls_parameters HARMONY_DB_URL HARMONY_DB_TLS_MODE HARMONY_DB_TLS_CA_PATH \
    "jdbc:mysql://h:3306/s?connectionTimeZone=UTC&trustCertificateKeyStoreUrl=x"
  assert_failure
  assert_output --partial "HARMONY_DB_URL carries the driver parameter 'trustCertificateKeyStoreUrl'"

  run database::url_refuse_tls_parameters HARMONY_DB_URL HARMONY_DB_TLS_MODE HARMONY_DB_TLS_CA_PATH \
    "jdbc:mysql://h:3306/s?connectionTimeZone=UTC&serverSslCert=x"
  assert_failure
  assert_output --partial "HARMONY_DB_URL carries the driver parameter 'serverSslCert'"

  run database::url_refuse_tls_parameters HARMONY_DB_URL HARMONY_DB_TLS_MODE HARMONY_DB_TLS_CA_PATH \
    "jdbc:mysql://h:3306/s?connectionTimeZone=UTC&trustStore=x"
  assert_failure
  assert_output --partial "HARMONY_DB_URL carries the driver parameter 'trustStore'"

  run database::url_refuse_tls_parameters HARMONY_DB_URL HARMONY_DB_TLS_MODE HARMONY_DB_TLS_CA_PATH \
    "jdbc:mysql://h:3306/s?connectionTimeZone=UTC&trustStoreType=x"
  assert_failure
  assert_output --partial "HARMONY_DB_URL carries the driver parameter 'trustStoreType'"

  run database::url_refuse_tls_parameters HARMONY_DB_URL HARMONY_DB_TLS_MODE HARMONY_DB_TLS_CA_PATH \
    "jdbc:mysql://h:3306/s?connectionTimeZone=UTC&fallbackToSystemTrustStore=x"
  assert_failure
  assert_output --partial "HARMONY_DB_URL carries the driver parameter 'fallbackToSystemTrustStore'"

  run database::url_refuse_tls_parameters HARMONY_DB_URL HARMONY_DB_TLS_MODE HARMONY_DB_TLS_CA_PATH \
    "jdbc:mysql://h:3306/s?connectionTimeZone=UTC&disableSslHostnameVerification=x"
  assert_failure
  assert_output --partial "HARMONY_DB_URL carries the driver parameter 'disableSslHostnameVerification'"

  run database::url_refuse_tls_parameters HARMONY_DB_URL HARMONY_DB_TLS_MODE HARMONY_DB_TLS_CA_PATH \
    "jdbc:mysql://h:3306/s?connectionTimeZone=UTC&trustCertificateKeyStore%55rl=x"
  assert_failure
  assert_output --partial "HARMONY_DB_URL carries the driver parameter 'trustCertificateKeyStore%55rl'"

  run database::url_refuse_tls_parameters HARMONY_DB_URL HARMONY_DB_TLS_MODE HARMONY_DB_TLS_CA_PATH \
    "jdbc:mysql://h:3306/s?connectionTimeZone=UTC& sslMode =x"
  assert_failure
  assert_output --partial "HARMONY_DB_URL carries the driver parameter ' sslMode '"

  run database::url_refuse_tls_parameters HARMONY_DB_URL HARMONY_DB_TLS_MODE HARMONY_DB_TLS_CA_PATH \
    "jdbc:mysql://h:3306/s?connectionTimeZone=UTC#sslMode=disabled"
  assert_failure
  assert_output --partial "HARMONY_DB_URL carries a '#'"
}

@test "database::url_refuse_provider_parameters: passes when the URL names neither" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-database

  run database::url_refuse_provider_parameters HARMONY_DB_URL "jdbc:mysql://h:3306/s?connectionTimeZone=UTC"

  assert_success
}

@test "database::url_refuse_provider_parameters: refuses a provider parameter when the datasource composes its own" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-database
  stub_log

  run database::url_refuse_provider_parameters HARMONY_DB_URL "jdbc:mysql://h:3306/s?propertiesTransform=x.Y"
  assert_failure
  assert_output --partial "HARMONY_DB_URL carries the driver parameter 'propertiesTransform'"

  run database::url_refuse_provider_parameters HARMONY_DB_URL "jdbc:mysql://h:3306/s?propertiesTransform=${DATABASE_TLS_TRANSFORM_CLASS}"
  assert_failure
  assert_output --partial "HARMONY_DB_URL carries the driver parameter 'propertiesTransform'"

  run database::url_refuse_provider_parameters HARMONY_DB_URL "jdbc:mysql://h:3306/s?keyStoreProvider=SunJSSE"
  assert_failure
  assert_output --partial "HARMONY_DB_URL carries the driver parameter 'keyStoreProvider'"

  run database::url_refuse_provider_parameters HARMONY_DB_URL "jdbc:mysql://h:3306/s?properties%54ransform=x.Y"
  assert_failure
  assert_output --partial "HARMONY_DB_URL carries the driver parameter 'properties%54ransform'"
}

@test "database::wait_for_server: pings under the preferred options and names no user" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-database
  stub_log
  recorder="${BATS_TEST_TMPDIR}/mysqladmin"
  # shellcheck disable=SC2329 # called by the wait to select the client
  common::db_client_command() {
    printf '%s\n' "${recorder}"
  }
  cat > "${recorder}" <<'RECORDER'
#!/usr/bin/env bash
printf '%s\0' "$@" > "$(dirname "$0")/client.arguments"
RECORDER
  chmod +x "${recorder}"
  # shellcheck disable=SC2329 # the wait calls it in place of the host's command
  timeout() {
    shift
    "$@"
  }
  local options_text
  local -a options expected vector
  database_host=db.unit.local
  database_port=3307
  database_user=unit

  run database::wait_for_server

  assert_success
  options_text="$(database::client_tls_options "${recorder}" preferred)"
  readarray -t options <<< "${options_text}"
  expected=("${options[@]}" ping -h db.unit.local -P 3307)
  readarray -d '' -t vector < "${BATS_TEST_TMPDIR}/client.arguments"
  assert_equal "${#vector[@]}" "${#expected[@]}"
  for (( i = 0; i < ${#expected[@]}; i++ )); do
    assert_equal "${vector[i]}" "${expected[i]}"
  done
}

@test "database::adjust_migration_url_for_snapshot_isolation: appends the session variable when the driver is MariaDB's and the server knows the variable" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-database
  stub_db_client_command
  fill_liquibase_globals
  declare -A client_answers=([isolation-probe]=1)

  database_url=jdbc:mariadb://db.unit.local:3306/unit_schema
  database_driver_class="$(database::driver_from_url "${database_url}")"
  database::adjust_migration_url_for_snapshot_isolation
  assert_equal "${database_url}" "jdbc:mariadb://db.unit.local:3306/unit_schema?sessionVariables=innodb_snapshot_isolation=0"

  database_url="jdbc:mariadb://db.unit.local:3306/unit_schema?connectionTimeZone=UTC"
  database::adjust_migration_url_for_snapshot_isolation
  assert_equal "${database_url}" "jdbc:mariadb://db.unit.local:3306/unit_schema?connectionTimeZone=UTC&sessionVariables=innodb_snapshot_isolation=0"
}

@test "database::adjust_migration_url_for_snapshot_isolation: leaves the URL as it is when the driver is another, the operator set the variable or the server does not know it" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-database
  stub_db_client_command
  fill_liquibase_globals
  declare -A client_answers=([isolation-probe]=1)

  database_url=jdbc:mysql://db.unit.local:3306/unit_schema
  database_driver_class="$(database::driver_from_url "${database_url}")"
  database::adjust_migration_url_for_snapshot_isolation
  assert_equal "${database_url}" jdbc:mysql://db.unit.local:3306/unit_schema

  database_url="jdbc:mariadb://db.unit.local:3306/unit_schema?sessionVariables=wait_timeout=60"
  database_driver_class="$(database::driver_from_url "${database_url}")"
  database::adjust_migration_url_for_snapshot_isolation
  assert_equal "${database_url}" "jdbc:mariadb://db.unit.local:3306/unit_schema?sessionVariables=wait_timeout=60"

  client_answers=()
  database_url=jdbc:mariadb://db.unit.local:3306/unit_schema
  database::adjust_migration_url_for_snapshot_isolation
  assert_equal "${database_url}" jdbc:mariadb://db.unit.local:3306/unit_schema
}

@test "database::exec_liquibase: adds nothing when Liquibase succeeds" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-database
  stub_log
  stub_liquibase 0
  fill_liquibase_globals
  readonly DATABASE_POSTURE_KNOWN=true
  database_tls_mode=verify-full

  run database::exec_liquibase

  assert_success
  refute_output
}

@test "database::exec_liquibase: adds no diagnostic when the failure comes after the connection" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-database
  stub_log
  stub_liquibase 7 "Migration failed for changeset unit"
  fill_liquibase_globals
  readonly DATABASE_POSTURE_KNOWN=true
  database_tls_mode=verify-full

  run database::exec_liquibase

  assert_failure 7
  assert_output "Migration failed for changeset unit"
}

@test "database::exec_liquibase: names the mode, shows the client's output and gives the remedy when the first connection fails under a verifying mode from the tuple" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-database
  stub_log
  stub_liquibase 7 "Connection could not be created to jdbc:unit: client detail"
  fill_liquibase_globals
  readonly DATABASE_POSTURE_KNOWN=true
  database_tls_mode=verify-full

  run database::exec_liquibase

  assert_failure 7
  assert_output --partial "The connection check to db.unit.local:3306 under the database TLS posture 'verify-full' failed."
  assert_output --partial "Connection could not be created to jdbc:unit: client detail"
  assert_output --partial "set HARMONY_DB_TLS_CA_PATH to that CA file"
}

@test "database::exec_liquibase: names the posture and gives no verification advice when the mode does not verify" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-database
  stub_log
  stub_liquibase 7 "Connection could not be created to jdbc:unit: client detail"
  fill_liquibase_globals
  readonly DATABASE_POSTURE_KNOWN=true
  database_tls_mode=preferred

  run database::exec_liquibase

  assert_failure 7
  assert_output --partial "under the database TLS posture 'preferred' failed."
  refute_output --partial "A verifiable server certificate"
}

@test "database::exec_liquibase: gives the neutral diagnostic when the operator's URL fails its first connection" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-database
  stub_log
  stub_liquibase 7 "Connection could not be created to jdbc:unit: client detail"
  fill_liquibase_globals
  readonly DATABASE_POSTURE_KNOWN=false
  database_tls_mode=verify-full

  run database::exec_liquibase

  assert_failure 7
  assert_output --partial "The connection to the database URL failed before any migration ran."
  assert_output --partial "The URL carries its own TLS settings."
  refute_output --partial "HARMONY_DB_TLS_MODE="
}

@test "database::exec_liquibase: hands Liquibase the password and the URL in its environment and in no argument of env" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-database
  stub_log
  stub_liquibase 0
  fill_liquibase_globals
  # shellcheck disable=SC2329 # started by database::exec_liquibase
  env() {
    printf '%s\n' "$@" >> "${BATS_TEST_TMPDIR}/env.arguments"
    command env "$@"
  }

  LIQUIBASE_COMMAND_PASSWORD=inherited-secret LIQUIBASE_COMMAND_URL=jdbc:mysql://inherited.unit.local:3306/other \
    HARMONY_T_INHERITED=1 run database::exec_liquibase

  assert_success
  assert_file_contains "${BATS_TEST_TMPDIR}/env.arguments" "^[-]u$"
  assert_file_contains "${BATS_TEST_TMPDIR}/env.arguments" "^HARMONY_T_INHERITED$"
  assert_file_not_contains "${BATS_TEST_TMPDIR}/env.arguments" secret
  assert_file_not_contains "${BATS_TEST_TMPDIR}/env.arguments" jdbc:
  assert_file_not_contains "${BATS_TEST_TMPDIR}/env.arguments" "^LIQUIBASE_COMMAND_"
  assert_file_not_contains "${BATS_TEST_TMPDIR}/liquibase.arguments" jdbc:
  assert_file_not_contains "${BATS_TEST_TMPDIR}/liquibase.environment" "^HARMONY_T_INHERITED="
  assert_file_contains "${BATS_TEST_TMPDIR}/liquibase.environment" "^LIQUIBASE_COMMAND_PASSWORD=unit-secret$"
  assert_file_contains "${BATS_TEST_TMPDIR}/liquibase.environment" \
    "^LIQUIBASE_COMMAND_URL=jdbc:mysql://db.unit.local:3306/unit_schema$"
}

@test "database::exec_liquibase: prints no password of the URL when the client's failure quotes a URL with two" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-database
  stub_log
  stub_liquibase 7 "Connection could not be created to jdbc:unit://h/s?password=*****&trustCertificateKeyStorePassword=second-secret&x=1 with driver unit"
  fill_liquibase_globals
  readonly DATABASE_POSTURE_KNOWN=true
  database_tls_mode=preferred

  run database::exec_liquibase
  assert_failure 7
  assert_output --partial "trustCertificateKeyStorePassword=*****&x=1 with driver unit"
  refute_output --partial second-secret

  database_indent_output=true
  run database::exec_liquibase
  assert_failure 7
  assert_output --partial "    Connection could not be created to"
  assert_output --partial "trustCertificateKeyStorePassword=*****&x=1 with driver unit"
  refute_output --partial second-secret
}

@test "database::main: passes without the second read when the history table is absent" {
  prepare_database_package harmony-ap
  # shellcheck source=components/shared/overlays/common/usr/lib/component/bin/harmony-database
  source "${BATS_TEST_TMPDIR}/harmony-ap/bin/harmony-database"
  stub_log
  stub_db_client_command
  stub_liquibase 0
  declare -A client_answers=([history-table]=0)

  run main_liquibase --db-url jdbc:mysql://db.unit.local:3306/unit_schema -- update

  assert_success
  calls="$(< "${BATS_TEST_TMPDIR}/calls")"
  assert_equal "${calls}" $'history-table\nsettle\nliquibase'
}

@test "database::main: passes when the history carries no 2.x name" {
  prepare_database_package harmony-ap
  # shellcheck source=components/shared/overlays/common/usr/lib/component/bin/harmony-database
  source "${BATS_TEST_TMPDIR}/harmony-ap/bin/harmony-database"
  stub_log
  stub_db_client_command
  stub_liquibase 0
  declare -A client_answers=([history-table]=1 [history-names]=0)

  run main_liquibase --db-url jdbc:mysql://db.unit.local:3306/unit_schema -- update

  assert_success
  calls="$(< "${BATS_TEST_TMPDIR}/calls")"
  assert_equal "${calls}" $'history-table\nhistory-names\nsettle\nliquibase'
  assert_file_not_contains "${BATS_TEST_TMPDIR}/history-table.arguments" unit-secret
  assert_file_not_contains "${BATS_TEST_TMPDIR}/history-names.arguments" unit-secret
  assert_file_not_contains "${BATS_TEST_TMPDIR}/settle.arguments" unit-secret
}

@test "database::main: reads the history from the selected schema under the posture's client options when the command is update" {
  prepare_database_package harmony-ap
  # shellcheck source=components/shared/overlays/common/usr/lib/component/bin/harmony-database
  source "${BATS_TEST_TMPDIR}/harmony-ap/bin/harmony-database"
  stub_log
  stub_db_client_command
  stub_liquibase 0
  declare -A client_answers=([history-table]=1 [history-names]=0)
  options_text="$(database::client_tls_options sql_client disabled)"
  readarray -t expected <<<"${options_text}"
  expected+=(-hdb.unit.local -P3306 -uunit -Dunit_schema -N -s -e)

  run main_liquibase --db-url jdbc:mysql://db.unit.local:3306/unit_schema --db-tls-mode disabled -- update

  assert_success
  readarray -t arguments < "${BATS_TEST_TMPDIR}/history-table.arguments"
  assert_equal "${#arguments[@]}" "$(( ${#expected[@]} + 1 ))"
  assert_equal "${arguments[*]:0:${#expected[@]}}" "${expected[*]}"
  readarray -t arguments < "${BATS_TEST_TMPDIR}/history-names.arguments"
  assert_equal "${#arguments[@]}" "$(( ${#expected[@]} + 1 ))"
  assert_equal "${arguments[*]:0:${#expected[@]}}" "${expected[*]}"
}

@test "database::main: reads no history when the command is not update" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-database
  stub_log
  stub_db_client_command
  stub_liquibase 0
  declare -A client_answers=([history-table]=1 [history-names]=1)

  run main_liquibase --db-url jdbc:mysql://db.unit.local:3306/unit_schema -- status

  assert_success
  calls="$(< "${BATS_TEST_TMPDIR}/calls")"
  assert_equal "${calls}" $'settle\nliquibase'
}

@test "database::main: composes the URL with the posture when the tuple is given" {
  prepare_database_package harmony-ap
  # shellcheck source=components/shared/overlays/common/usr/lib/component/bin/harmony-database
  source "${BATS_TEST_TMPDIR}/harmony-ap/bin/harmony-database"
  stub_log
  stub_db_client_command
  stub_liquibase 0
  declare -A client_answers=([history-table]=0)
  ca="${BATS_TEST_TMPDIR}/ca.pem"

  run main_liquibase --db-type mysql --db-host db.unit.local --db-port 3306 --db-schema unit_schema \
    --db-tls-mode verify-full --db-tls-ca-path "${ca}" -- update
  assert_success
  assert_output --partial "Running db.changelog.xml under the database TLS posture 'verify-full'"
  expected_url="$(database::build_url mysql db.unit.local 3306 unit_schema verify-full "${ca}")"
  url_record="$(grep -e '^LIQUIBASE_COMMAND_URL=' "${BATS_TEST_TMPDIR}/liquibase.environment")"
  assert_equal "${url_record}" "LIQUIBASE_COMMAND_URL=${expected_url}"

  run main_liquibase --db-type mariadb --db-host db.unit.local --db-port 3306 --db-schema unit_schema \
    --db-tls-mode verify-ca --db-tls-ca-path "${ca}" -- update
  assert_success
  assert_output --partial "Running db.changelog.xml under the database TLS posture 'verify-ca'"
  expected_url="$(database::build_url mariadb db.unit.local 3306 unit_schema verify-ca "${ca}")"
  url_record="$(grep -e '^LIQUIBASE_COMMAND_URL=' "${BATS_TEST_TMPDIR}/liquibase.environment")"
  assert_equal "${url_record}" "LIQUIBASE_COMMAND_URL=${expected_url}"

  HARMONY_DB_TLS_MODE=preferred run main_liquibase --db-type mysql --db-host db.unit.local --db-port 3306 \
    --db-schema unit_schema -- update
  assert_success
  assert_output --partial "Running db.changelog.xml under the database TLS posture 'preferred'"
  expected_url="$(database::build_url mysql db.unit.local 3306 unit_schema preferred "")"
  url_record="$(grep -e '^LIQUIBASE_COMMAND_URL=' "${BATS_TEST_TMPDIR}/liquibase.environment")"
  assert_equal "${url_record}" "LIQUIBASE_COMMAND_URL=${expected_url}"
}

@test "database::main: passes the operator's URL to Liquibase as it is and names no posture when a URL is given with no --db-tls-mode" {
  prepare_database_package harmony-ap
  # shellcheck source=components/shared/overlays/common/usr/lib/component/bin/harmony-database
  source "${BATS_TEST_TMPDIR}/harmony-ap/bin/harmony-database"
  stub_log
  stub_db_client_command
  stub_liquibase 0
  declare -A client_answers=([history-table]=0)
  operator_url="jdbc:mysql://db.unit.local:3306/unit_schema?sslMode=verify_identity&x=1"

  run main_liquibase --db-url "${operator_url}" -- update

  assert_success
  refute_output --partial "under the database TLS posture"
  url_record="$(grep -e '^LIQUIBASE_COMMAND_URL=' "${BATS_TEST_TMPDIR}/liquibase.environment")"
  assert_equal "${url_record}" "LIQUIBASE_COMMAND_URL=${operator_url}"
}

@test "database::main: names the posture and gives the remedy on a failed connection when the URL comes with its mode" {
  prepare_database_package harmony-ap
  # shellcheck source=components/shared/overlays/common/usr/lib/component/bin/harmony-database
  source "${BATS_TEST_TMPDIR}/harmony-ap/bin/harmony-database"
  stub_log
  stub_db_client_command
  stub_liquibase 7 "Connection could not be created to jdbc:unit: client detail"
  declare -A client_answers=([history-table]=0)

  run main_liquibase --db-url jdbc:mysql://db.unit.local:3306/unit_schema --db-tls-mode verify-full -- update

  assert_failure 7
  assert_output --partial "Running db.changelog.xml under the database TLS posture 'verify-full'"
  assert_output --partial "The connection check to db.unit.local:3306 under the database TLS posture 'verify-full' failed."
  assert_output --partial "set HARMONY_DB_TLS_CA_PATH to that CA file"
  refute_output --partial "The URL carries its own TLS settings."
}

@test "database::main: takes the URL from HARMONY_DB_URL when no argument gives a URL or a host" {
  prepare_database_package harmony-ap
  # shellcheck source=components/shared/overlays/common/usr/lib/component/bin/harmony-database
  source "${BATS_TEST_TMPDIR}/harmony-ap/bin/harmony-database"
  stub_log
  stub_db_client_command
  stub_liquibase 0
  declare -A client_answers=([history-table]=0)
  resolved_url=jdbc:mysql://db.unit.local:3306/unit_schema

  HARMONY_DB_URL="${resolved_url}" run main_liquibase -- update
  assert_success
  url_record="$(grep -e '^LIQUIBASE_COMMAND_URL=' "${BATS_TEST_TMPDIR}/liquibase.environment")"
  assert_equal "${url_record}" "LIQUIBASE_COMMAND_URL=${resolved_url}"

  HARMONY_DB_URL=jdbc:mysql://other.unit.local:3306/other_schema \
    run main_liquibase --db-type mysql --db-host db.unit.local --db-port 3306 --db-schema unit_schema -- update
  assert_success
  expected_url="$(database::build_url mysql db.unit.local 3306 unit_schema verify-full "")"
  url_record="$(grep -e '^LIQUIBASE_COMMAND_URL=' "${BATS_TEST_TMPDIR}/liquibase.environment")"
  assert_equal "${url_record}" "LIQUIBASE_COMMAND_URL=${expected_url}"
}

@test "database::main: leaves Liquibase its own lock wait when no wait is asked" {
  prepare_database_package harmony-ap
  # shellcheck source=components/shared/overlays/common/usr/lib/component/bin/harmony-database
  source "${BATS_TEST_TMPDIR}/harmony-ap/bin/harmony-database"
  stub_log
  stub_db_client_command
  stub_liquibase 0
  declare -A client_answers=([history-table]=0 [lock-holder]="node-a since 2026-07-06 10:00:00")

  run main_liquibase --db-url jdbc:mysql://db.unit.local:3306/unit_schema -- update

  assert_success
  assert_file_contains "${BATS_TEST_TMPDIR}/liquibase.environment" "^LIQUIBASE_COMMAND_PASSWORD=unit-secret$"
  assert_file_not_contains "${BATS_TEST_TMPDIR}/liquibase.environment" "^LIQUIBASE_CHANGELOG_LOCK_WAIT_TIME_IN_MINUTES="
  refute_output --partial "changelog lock is held"
}

@test "database::main: hands the wait to Liquibase as environment when the option is given" {
  prepare_database_package harmony-ap
  # shellcheck source=components/shared/overlays/common/usr/lib/component/bin/harmony-database
  source "${BATS_TEST_TMPDIR}/harmony-ap/bin/harmony-database"
  stub_log
  stub_db_client_command
  stub_liquibase 0
  declare -A client_answers=([history-table]=0)

  run main_liquibase --db-url jdbc:mysql://db.unit.local:3306/unit_schema --changelog-lock-wait-minutes 1440 -- update

  assert_success
  assert_file_contains "${BATS_TEST_TMPDIR}/liquibase.environment" "^LIQUIBASE_CHANGELOG_LOCK_WAIT_TIME_IN_MINUTES=1440$"
  refute_output --partial "changelog lock is held"
}

@test "database::main: names the lock's holder before the wait when one holds it" {
  prepare_database_package harmony-ap
  # shellcheck source=components/shared/overlays/common/usr/lib/component/bin/harmony-database
  source "${BATS_TEST_TMPDIR}/harmony-ap/bin/harmony-database"
  stub_log
  stub_db_client_command
  stub_liquibase 0
  declare -A client_answers=([history-table]=0 [lock-holder]="node-a since 2026-07-06 10:00:00")

  run main_liquibase --db-url jdbc:mysql://db.unit.local:3306/unit_schema --changelog-lock-wait-minutes 1440 -- update

  assert_success
  assert_output --partial "Database changelog lock is held by node-a since 2026-07-06 10:00:00."
  assert_output --partial "Waiting up to 1440 minutes"
}

@test "database::main: asks the second read for the names its package's function returns when the history table exists" {
  prepare_database_package harmony-smp
  # shellcheck source=components/shared/overlays/common/usr/lib/component/bin/harmony-database
  source "${BATS_TEST_TMPDIR}/harmony-smp/bin/harmony-database"
  stub_log
  stub_db_client_command
  stub_liquibase 0
  declare -A client_answers=([history-table]=1 [history-names]=1)
  names_text="$(database::legacy_changelog_names)"
  readarray -t names <<<"${names_text}"
  expected_list=""
  for name in "${names[@]}"; do
    expected_list+="${expected_list:+, }'${name}'"
  done

  run main_liquibase --db-url jdbc:mysql://db.unit.local:3306/unit_schema -- update

  assert_failure
  readarray -t arguments < "${BATS_TEST_TMPDIR}/history-names.arguments"
  assert_equal "${arguments[-1]#*FILENAME IN }" "(${expected_list})"
}

@test "database::main: refuses before the settle and Liquibase when the history carries a 2.x name" {
  prepare_database_package harmony-ap
  # shellcheck source=components/shared/overlays/common/usr/lib/component/bin/harmony-database
  source "${BATS_TEST_TMPDIR}/harmony-ap/bin/harmony-database"
  stub_log
  stub_db_client_command
  stub_liquibase 0
  declare -A client_answers=([history-table]=1 [history-names]=1)

  run main_liquibase --db-url jdbc:mysql://db.unit.local:3306/unit_schema -- update

  assert_failure 1
  assert_output --partial "this database still carries the schema history of a harmony-ap 2.x installation"
  calls="$(< "${BATS_TEST_TMPDIR}/calls")"
  assert_equal "${calls}" $'history-table\nhistory-names'
}

@test "database::main: refuses with the client's diagnosis on standard error when a read fails" {
  prepare_database_package harmony-ap
  # shellcheck source=components/shared/overlays/common/usr/lib/component/bin/harmony-database
  source "${BATS_TEST_TMPDIR}/harmony-ap/bin/harmony-database"
  stub_log
  stub_db_client_command
  stub_liquibase 0

  declare -A client_answers=()
  run --separate-stderr main_liquibase --db-url jdbc:mysql://db.unit.local:3306/unit_schema -- update
  assert_failure 1
  refute_output
  assert_stderr --partial "client: no answer to the history-table statement"
  assert_stderr --partial "could not be read, so it cannot be told from that of a 2.x installation"
  assert_stderr --partial "ran under the database TLS posture 'verify-full'"
  assert_stderr --partial "check the following"
  assert_stderr --partial "set HARMONY_DB_TLS_CA_PATH to that CA file"
  assert_stderr --partial "takes its mode from HARMONY_SCHEDULER_DB_TLS_MODE and never from HARMONY_DB_TLS_MODE"
  calls="$(< "${BATS_TEST_TMPDIR}/calls")"
  assert_equal "${calls}" history-table

  : > "${BATS_TEST_TMPDIR}/calls"
  client_answers=([history-table]=1)
  run --separate-stderr main_liquibase --db-url jdbc:mysql://db.unit.local:3306/unit_schema -- update
  assert_failure 1
  refute_output
  assert_stderr --partial "client: no answer to the history-names statement"
  assert_stderr --partial "could not be read, so it cannot be told from that of a 2.x installation"
  assert_stderr --partial "ran under the database TLS posture 'verify-full'"
  assert_stderr --partial "check the following"
  assert_stderr --partial "set HARMONY_DB_TLS_CA_PATH to that CA file"
  assert_stderr --partial "takes its mode from HARMONY_SCHEDULER_DB_TLS_MODE and never from HARMONY_DB_TLS_MODE"
  calls="$(< "${BATS_TEST_TMPDIR}/calls")"
  assert_equal "${calls}" $'history-table\nhistory-names'

  : > "${BATS_TEST_TMPDIR}/calls"
  client_answers=()
  run --separate-stderr main_liquibase --db-url jdbc:mysql://db.unit.local:3306/unit_schema \
    --db-tls-mode preferred -- update
  assert_failure 1
  refute_output
  assert_stderr --partial "could not be read, so it cannot be told from that of a 2.x installation"
  refute_stderr --partial "ran under the database TLS posture"
}

@test "database::main: refuses when a read's answer is not a number, an empty one included" {
  prepare_database_package harmony-ap
  # shellcheck source=components/shared/overlays/common/usr/lib/component/bin/harmony-database
  source "${BATS_TEST_TMPDIR}/harmony-ap/bin/harmony-database"
  stub_log
  stub_db_client_command
  stub_liquibase 0

  declare -A client_answers=([history-table]=ERROR)
  run main_liquibase --db-url jdbc:mysql://db.unit.local:3306/unit_schema -- update
  assert_failure 1
  assert_output --partial "could not be read, so it cannot be told from that of a 2.x installation"
  refute_output --partial "ran under the database TLS posture"
  calls="$(< "${BATS_TEST_TMPDIR}/calls")"
  assert_equal "${calls}" history-table

  : > "${BATS_TEST_TMPDIR}/calls"
  client_answers=([history-table]=1 [history-names]="1 row")
  run main_liquibase --db-url jdbc:mysql://db.unit.local:3306/unit_schema -- update
  assert_failure 1
  assert_output --partial "could not be read, so it cannot be told from that of a 2.x installation"
  refute_output --partial "ran under the database TLS posture"
  calls="$(< "${BATS_TEST_TMPDIR}/calls")"
  assert_equal "${calls}" $'history-table\nhistory-names'

  : > "${BATS_TEST_TMPDIR}/calls"
  client_answers=([history-table]="")
  run main_liquibase --db-url jdbc:mysql://db.unit.local:3306/unit_schema -- update
  assert_failure 1
  assert_output --partial "could not be read, so it cannot be told from that of a 2.x installation"
  calls="$(< "${BATS_TEST_TMPDIR}/calls")"
  assert_equal "${calls}" history-table
}

@test "database::main: names no scheduler setting when the package is the SMP's" {
  prepare_database_package harmony-smp
  # shellcheck source=components/shared/overlays/common/usr/lib/component/bin/harmony-database
  source "${BATS_TEST_TMPDIR}/harmony-smp/bin/harmony-database"
  stub_log
  stub_db_client_command
  stub_liquibase 0
  declare -A client_answers=()

  run --separate-stderr main_liquibase --db-url jdbc:mysql://db.unit.local:3306/unit_schema -- update

  assert_failure 1
  refute_output
  assert_stderr --partial "ran under the database TLS posture 'verify-full'"
  assert_stderr --partial "check the following"
  assert_stderr --partial "set HARMONY_DB_TLS_CA_PATH to that CA file"
  refute_stderr --partial "HARMONY_SCHEDULER_DB_TLS_MODE"
}

@test "database::main: goes no further when its package has no 2.x names" {
  prepare_database_package harmony-other
  # shellcheck source=components/shared/overlays/common/usr/lib/component/bin/harmony-database
  source "${BATS_TEST_TMPDIR}/harmony-other/bin/harmony-database"
  stub_log
  stub_db_client_command
  stub_liquibase 0
  declare -A client_answers=([history-table]=1 [history-names]=1)

  run main_liquibase --db-url jdbc:mysql://db.unit.local:3306/unit_schema -- update

  assert_failure 1
  assert_output --partial "No legacy changelog names are known for 'harmony-other'"
  assert_file_not_exists "${BATS_TEST_TMPDIR}/calls"
}

@test "database::main: refuses before anything connects when the CA path cannot ride the URL or the mode is unsupported or not given" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-database
  stub_log
  stub_db_client_command
  stub_liquibase 0
  declare -A client_answers=([history-table]=0)

  run main_liquibase --db-type mysql --db-host db.unit.local --db-port 3306 --db-schema unit_schema \
    --db-tls-mode verify-full --db-tls-ca-path "${BATS_TEST_TMPDIR}/ca&x.pem" -- update
  assert_failure
  assert_output --partial "cannot be embedded in the JDBC URL"
  assert_file_not_exists "${BATS_TEST_TMPDIR}/calls"

  run main_liquibase --db-type mysql --db-host db.unit.local --db-port 3306 --db-schema unit_schema \
    --db-tls-mode required -- update
  assert_failure
  assert_output --partial "Unsupported database TLS mode: 'required'"
  assert_file_not_exists "${BATS_TEST_TMPDIR}/calls"

  unset HARMONY_DB_TLS_MODE
  run main_liquibase_without_environment_mode --db-type mysql --db-host db.unit.local --db-port 3306 \
    --db-schema unit_schema -- update
  assert_failure
  assert_output --partial "Unsupported database TLS mode: ''"
  assert_file_not_exists "${BATS_TEST_TMPDIR}/calls"

  run main_liquibase_without_environment_mode --db-url jdbc:mysql://db.unit.local:3306/unit_schema -- update
  assert_failure
  assert_output --partial "Unsupported database TLS mode: ''"
  assert_file_not_exists "${BATS_TEST_TMPDIR}/calls"
}

@test "database::main: refuses when the wait is not a positive integer" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-database
  stub_log
  stub_db_client_command
  stub_liquibase 0
  declare -A client_answers=([history-table]=0)

  run main_liquibase --db-url jdbc:mysql://db.unit.local:3306/unit_schema --changelog-lock-wait-minutes soon -- update
  assert_failure 1
  assert_output --partial "--changelog-lock-wait-minutes must be a positive integer, got: 'soon'"

  run main_liquibase --db-url jdbc:mysql://db.unit.local:3306/unit_schema --changelog-lock-wait-minutes 0 -- update
  assert_failure 1
  assert_output --partial "--changelog-lock-wait-minutes must be a positive integer, got: '0'"
}
