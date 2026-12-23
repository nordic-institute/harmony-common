#!/usr/bin/env bats
# shellcheck extended-analysis=local # the full analysis is slow here
load ../../../test_helper.bash

stub_migration_3_0_0_secrets_db_client() {
  # shellcheck disable=SC2329 # called by migration_3_0_0_secrets::sql_query and migration_3_0_0_secrets::sql_exec
  migration_3_0_0_secrets::db_client() {
    local -a issued
    printf '%s\n' "${*: -1}" >> "${BATS_TEST_TMPDIR}/statements"
    mapfile -t issued < "${BATS_TEST_TMPDIR}/statements"
    if [[ -f "${BATS_TEST_TMPDIR}/answer.${#issued[@]}" ]]; then
      cat "${BATS_TEST_TMPDIR}/answer.${#issued[@]}"
    fi
  }
}

script_answers() {
  local index=0 answer
  rm -f "${BATS_TEST_TMPDIR}"/answer.* "${BATS_TEST_TMPDIR}/statements"
  for answer in "$@"; do
    index=$(( index + 1 ))
    printf '%s' "${answer}" > "${BATS_TEST_TMPDIR}/answer.${index}"
  done
}

fill_db_coordinates() {
  HARMONY_DB_HOST=db.unit.local
  HARMONY_DB_PORT=3306
  HARMONY_DB_USER=unit
  HARMONY_DB_SCHEMA=unit_schema
  HARMONY_DB_PASSWORD="unit-db-password"
}

legacy_encrypt() {
  CLUSTER_SECRET_KEY="$1" openssl enc "${MIGRATION_3_0_0_SECRETS_LEGACY_CIPHER_OPTS[@]}" -pass env:CLUSTER_SECRET_KEY
}

@test "migration_3_0_0_secrets::refuse_environment_launcher_settings: refuses naming the variable and its successor, and prints no value, when the environment sets a retired variable" {
  source components/shared/overlays/common/usr/lib/component/migrations/migration-to-3.0.0-secrets
  stub_log
  unset CATALINA_OPTS

  JAVA_OPTS="-Dsecret.option=launcher-value" MAX_MEM=2g \
    run migration_3_0_0_secrets::refuse_environment_launcher_settings JAVA_OPTS MAX_MEM CATALINA_OPTS
  assert_success
  assert_equal "${#lines[@]}" 2
  assert_line --partial "refuse: the environment sets JAVA_OPTS, which Harmony 3.0.0 does not read. Declare HARMONY_JVM_OPTS_EXTRA"
  assert_line --partial "refuse: the environment sets MAX_MEM, which Harmony 3.0.0 does not read. Declare HARMONY_JVM_OPTS_EXTRA"
  refute_output --partial CATALINA_OPTS
  refute_output --partial launcher-value

  JAVA_OPTS="-Dsecret.option=launcher-value" HARMONY_CLASS_OPERATOR=HARMONY_JVM_OPTS_EXTRA \
    run migration_3_0_0_secrets::refuse_environment_launcher_settings JAVA_OPTS
  assert_success
  assert_output ""
}

@test "migration_3_0_0_secrets::refuse_foreign_setenv_lines: refuses naming the file when a line is not the installer's and passes the installer's own lines" {
  source components/shared/overlays/common/usr/lib/component/migrations/migration-to-3.0.0-secrets
  stub_log
  # shellcheck disable=SC2034 # read by name by migration_3_0_0_secrets::refuse_foreign_setenv_lines
  local -a installer=("JAVA_HOME=/usr/lib/jvm/default" "JAVA_OPTS=\"-Xms1g -Djavax.net.ssl.trustStorePassword=")
  setenv="${BATS_TEST_TMPDIR}/setenv.sh"

  printf '%s\n' "JAVA_HOME=/usr/lib/jvm/default" "JAVA_OPTS=\"-Xmx4g -Dcustom.secret=setenv-value\"" > "${setenv}"
  run migration_3_0_0_secrets::refuse_foreign_setenv_lines "${setenv}" installer
  assert_success
  assert_output --partial "refuse: ${setenv} sets JVM options the Harmony 2.x installer did not write"
  refute_output --partial setenv-value

  printf '%s\n' "JAVA_HOME=/usr/lib/jvm/default" "" "   " \
    "JAVA_OPTS=\"-Xms1g -Djavax.net.ssl.trustStorePassword=substituted-secret\"" > "${setenv}"
  run migration_3_0_0_secrets::refuse_foreign_setenv_lines "${setenv}" installer
  assert_success
  assert_output ""

  run migration_3_0_0_secrets::refuse_foreign_setenv_lines "${BATS_TEST_TMPDIR}/absent.sh" installer
  assert_success
  assert_output ""
}

@test "migration_3_0_0_secrets::notice_embedded_broker_jmx_account: announces the generated account, the checked one or nothing when the environment configures none, a whole one or half of one" {
  source components/shared/overlays/common/usr/lib/component/migrations/migration-to-3.0.0-secrets
  stub_log
  printf '%s' jmx-file-secret > "${BATS_TEST_TMPDIR}/jmx.password"

  run migration_3_0_0_secrets::notice_embedded_broker_jmx_account
  assert_success
  assert_output --partial "will require an account from the first start of 3.0.0"

  HARMONY_BROKER_JMX_USER=monitor HARMONY_BROKER_JMX_PASSWORD=jmx-unit-secret \
    run migration_3_0_0_secrets::notice_embedded_broker_jmx_account
  assert_success
  assert_output --partial "will check the account of HARMONY_BROKER_JMX_USER"
  refute_output --partial jmx-unit-secret

  HARMONY_BROKER_JMX_USER=monitor HARMONY_BROKER_JMX_PASSWORD_FILE="${BATS_TEST_TMPDIR}/jmx.password" \
    run migration_3_0_0_secrets::notice_embedded_broker_jmx_account
  assert_success
  assert_output --partial "will check the account of HARMONY_BROKER_JMX_USER"
  refute_output --partial jmx-file-secret

  HARMONY_BROKER_JMX_USER=monitor run migration_3_0_0_secrets::notice_embedded_broker_jmx_account
  assert_success
  assert_output ""

  HARMONY_BROKER_HOST=broker.example run migration_3_0_0_secrets::notice_embedded_broker_jmx_account
  assert_success
  assert_output ""
}

@test "migration_3_0_0_secrets::notice_external_broker: announces the resolved host and its posture when the broker is not the embedded one" {
  source components/shared/overlays/common/usr/lib/component/migrations/migration-to-3.0.0-secrets
  stub_log

  HARMONY_BROKER_HOST=broker.example run migration_3_0_0_secrets::notice_external_broker
  assert_success
  assert_output --partial "An external message broker is configured (broker.example). 3.0.0 connects with TLS"

  HARMONY_BROKER_HOST=localhost run migration_3_0_0_secrets::notice_external_broker
  assert_success
  assert_output ""

  run migration_3_0_0_secrets::notice_external_broker
  assert_success
  assert_output ""
}

@test "migration_3_0_0_secrets::password_file_read: answers a plain miss when the file is absent or holds only terminators" {
  source components/shared/overlays/common/usr/lib/component/migrations/migration-to-3.0.0-secrets
  stub_log
  local password

  run migration_3_0_0_secrets::password_file_read "${BATS_TEST_TMPDIR}/absent.password" password
  assert_failure

  printf '%s' $'\n\n' > "${BATS_TEST_TMPDIR}/blank.password"
  run migration_3_0_0_secrets::password_file_read "${BATS_TEST_TMPDIR}/blank.password" password
  assert_failure
}

@test "migration_3_0_0_secrets::password_file_write: writes a file of mode 600 whose read strips exactly the trailing terminators" {
  source components/shared/overlays/common/usr/lib/component/migrations/migration-to-3.0.0-secrets
  stub_log
  local password
  file="${BATS_TEST_TMPDIR}/store.p12.password"
  hostile=$' \tA1a \'single "double $dollar `tick \\back ñ€ end '

  migration_3_0_0_secrets::password_file_write "${file}" pw
  assert_file_permission 600 "${file}"
  migration_3_0_0_secrets::password_file_read "${file}" password
  assert_equal "${password}" pw

  migration_3_0_0_secrets::password_file_write "${file}" $'pw\n'
  migration_3_0_0_secrets::password_file_read "${file}" password
  assert_equal "${password}" pw

  migration_3_0_0_secrets::password_file_write "${file}" $'pw\r\n'
  migration_3_0_0_secrets::password_file_read "${file}" password
  assert_equal "${password}" pw

  migration_3_0_0_secrets::password_file_write "${file}" $'pw\n\n'
  migration_3_0_0_secrets::password_file_read "${file}" password
  assert_equal "${password}" pw

  migration_3_0_0_secrets::password_file_write "${file}" $'pw\n\r'
  migration_3_0_0_secrets::password_file_read "${file}" password
  assert_equal "${password}" pw

  migration_3_0_0_secrets::password_file_write "${file}" $'pw\r'
  migration_3_0_0_secrets::password_file_read "${file}" password
  assert_equal "${password}" pw

  migration_3_0_0_secrets::password_file_write "${file}" $'line1\nline2\n\n'
  migration_3_0_0_secrets::password_file_read "${file}" password
  assert_equal "${password}" $'line1\nline2'

  migration_3_0_0_secrets::password_file_write "${file}" "${hostile}"$'\n'
  assert_file_permission 600 "${file}"
  migration_3_0_0_secrets::password_file_read "${file}" password
  assert_equal "${password}" "${hostile}"

  written="$(find "${BATS_TEST_TMPDIR}" -mindepth 1)"
  assert_equal "${written}" "${file}"
}

@test "migration_3_0_0_secrets::legacy_decrypt: decrypts under CLUSTER_SECRET_KEY when the value is a 2.x cipher, and fails otherwise" {
  source components/shared/overlays/common/usr/lib/component/migrations/migration-to-3.0.0-secrets
  stub_log
  local decrypted
  plain='legacy p@ss/with "specials" and spaces'
  cipher="$(printf '%s' "${plain}" | legacy_encrypt unit-legacy-master)"

  CLUSTER_SECRET_KEY="unit-legacy-master" migration_3_0_0_secrets::legacy_decrypt "${cipher}" decrypted
  assert_equal "${decrypted}" "${plain}"

  CLUSTER_SECRET_KEY="unit-legacy-master" run migration_3_0_0_secrets::legacy_decrypt not-a-ciphertext decrypted
  assert_failure
}

@test "migration_3_0_0_secrets::legacy_decrypt: reads the master from the file CLUSTER_SECRET_KEY_FILE names and refuses naming the input when there is none" {
  source components/shared/overlays/common/usr/lib/component/migrations/migration-to-3.0.0-secrets
  stub_log
  local decrypted
  plain='legacy p@ss/with "specials" and spaces'
  cipher="$(printf '%s' "${plain}" | legacy_encrypt unit-legacy-master)"
  printf '%s' unit-legacy-master > "${BATS_TEST_TMPDIR}/legacy-master"

  CLUSTER_SECRET_KEY_FILE="${BATS_TEST_TMPDIR}/legacy-master" migration_3_0_0_secrets::legacy_decrypt "${cipher}" decrypted
  assert_equal "${decrypted}" "${plain}"

  unset CLUSTER_SECRET_KEY
  run migration_3_0_0_secrets::legacy_decrypt "${cipher}" decrypted
  assert_failure 2
  assert_output --partial CLUSTER_SECRET_KEY
}

@test "migration_3_0_0_secrets::sql_query: starts the client under the operator's TLS posture with the password in its environment" {
  source components/shared/overlays/common/usr/lib/component/migrations/migration-to-3.0.0-secrets
  stub_log
  fill_db_coordinates
  recorder="${BATS_TEST_TMPDIR}/mysql"
  # shellcheck disable=SC2329 # called by the client seam of the migration
  common::db_client_command() {
    printf '%s\n' "${recorder}"
  }
  cat > "${recorder}" <<'RECORDER'
#!/usr/bin/env bash
here="$(dirname "$0")"
printf '%s\0' "$@" > "${here}/client.arguments"
printf '%s' "${MYSQL_PWD-unset}" > "${here}/client.password"
printf '7\n'
RECORDER
  chmod +x "${recorder}"
  local answer options_text
  local -a options expected vector

  HARMONY_DB_TLS_MODE=disabled migration_3_0_0_secrets::sql_query "SELECT 1" answer
  assert_equal "${answer}" 7
  options_text="$(database::client_tls_options "${recorder}" disabled "")"
  readarray -t options <<< "${options_text}"
  expected=("${options[@]}" -hdb.unit.local -P3306 -uunit -Dunit_schema -N -s -e "SELECT 1")
  readarray -d '' -t vector < "${BATS_TEST_TMPDIR}/client.arguments"
  assert_equal "${#vector[@]}" "${#expected[@]}"
  for (( i = 0; i < ${#expected[@]}; i++ )); do
    assert_equal "${vector[i]}" "${expected[i]}"
  done
  password="$(< "${BATS_TEST_TMPDIR}/client.password")"
  assert_equal "${password}" unit-db-password

  HARMONY_DB_TLS_MODE=verify-full HARMONY_DB_TLS_CA_PATH=/unit/ca.pem migration_3_0_0_secrets::sql_query "SELECT 1" answer
  options_text="$(database::client_tls_options "${recorder}" verify-full /unit/ca.pem)"
  readarray -t options <<< "${options_text}"
  expected=("${options[@]}" -hdb.unit.local -P3306 -uunit -Dunit_schema -N -s -e "SELECT 1")
  readarray -d '' -t vector < "${BATS_TEST_TMPDIR}/client.arguments"
  assert_equal "${#vector[@]}" "${#expected[@]}"
  for (( i = 0; i < ${#expected[@]}; i++ )); do
    assert_equal "${vector[i]}" "${expected[i]}"
  done

  HARMONY_DB_TLS_MODE=verify-full migration_3_0_0_secrets::sql_query "SELECT 1" answer
  options_text="$(database::client_tls_options "${recorder}" verify-full "")"
  readarray -t options <<< "${options_text}"
  expected=("${options[@]}" -hdb.unit.local -P3306 -uunit -Dunit_schema -N -s -e "SELECT 1")
  readarray -d '' -t vector < "${BATS_TEST_TMPDIR}/client.arguments"
  assert_equal "${#vector[@]}" "${#expected[@]}"
  for (( i = 0; i < ${#expected[@]}; i++ )); do
    assert_equal "${vector[i]}" "${expected[i]}"
  done
}

@test "migration_3_0_0_secrets::import_password_file: writes the value in a file of mode 600 and reports it by name when the source has a value" {
  source components/shared/overlays/common/usr/lib/component/migrations/migration-to-3.0.0-secrets
  stub_log
  local value=ks-pass-1
  destination="${BATS_TEST_TMPDIR}/ap-keystore.p12.password"

  run migration_3_0_0_secrets::import_password_file "${destination}" "${value}" "identity keystore"

  assert_success
  assert_output --partial "wrote the identity keystore password"
  content="$(< "${destination}")"
  assert_equal "${content}" ks-pass-1
  assert_file_permission 600 "${destination}"
}

@test "migration_3_0_0_secrets::import_password_file: skips, lets the file stand or refuses when the source is empty, equal to the file or different from it" {
  source components/shared/overlays/common/usr/lib/component/migrations/migration-to-3.0.0-secrets
  stub_log
  local empty="" value=ks-pass-1 diverged=something-else
  destination="${BATS_TEST_TMPDIR}/ap-keystore.p12.password"

  run migration_3_0_0_secrets::import_password_file "${destination}" "${empty}" broker
  assert_success
  assert_output --partial "no value in the 2.x source"
  assert_file_not_exists "${destination}"

  printf '%s' ks-pass-1 > "${destination}"
  run migration_3_0_0_secrets::import_password_file "${destination}" "${value}" "identity keystore"
  assert_success
  assert_output --partial "already holds"

  run migration_3_0_0_secrets::import_password_file "${destination}" "${diverged}" "identity keystore"
  assert_failure 2
  assert_output --partial "have diverged"
}

@test "migration_3_0_0_secrets::import_password_file: reports and writes nothing when the run is dry" {
  source components/shared/overlays/common/usr/lib/component/migrations/migration-to-3.0.0-secrets
  stub_log
  local value=dry-pass
  destination="${BATS_TEST_TMPDIR}/tls-keystore.p12.password"

  MIGRATION_3_0_0_SECRETS_DRY_RUN=true run migration_3_0_0_secrets::import_password_file "${destination}" "${value}" "TLS keystore"

  assert_success
  assert_output --partial "would write the TLS keystore password"
  assert_file_not_exists "${destination}"
}

@test "migration_3_0_0_secrets::import_private_password_file: writes a file beside the keystore only when the private password differs" {
  source components/shared/overlays/common/usr/lib/component/migrations/migration-to-3.0.0-secrets
  stub_log
  local keystore=ks-pass-1 equal=ks-pass-1 distinct=priv-pass-9
  keystore_path="${BATS_TEST_TMPDIR}/ap-keystore.p12"

  run migration_3_0_0_secrets::import_private_password_file "${keystore_path}" "${equal}" "${keystore}"
  assert_success
  assert_output --partial "no distinct file is needed"
  written="$(find "${BATS_TEST_TMPDIR}" -mindepth 1)"
  assert_equal "${written}" ""

  run migration_3_0_0_secrets::import_private_password_file "${keystore_path}" "${distinct}" "${keystore}"
  assert_success
  content="$(< "${keystore_path}.key.password")"
  assert_equal "${content}" priv-pass-9
}

@test "migration_3_0_0_secrets::verify_imported: refuses when an imported file no longer reads back equal" {
  source components/shared/overlays/common/usr/lib/component/migrations/migration-to-3.0.0-secrets
  stub_log
  local value=verify-pass
  destination="${BATS_TEST_TMPDIR}/broker.password"
  migration_3_0_0_secrets::import_password_file "${destination}" "${value}" broker

  run migration_3_0_0_secrets::verify_imported
  assert_success
  assert_output --partial "reads back equal"

  printf '%s' TAMPERED > "${destination}"
  run migration_3_0_0_secrets::verify_imported
  assert_failure 2
  assert_output --partial "does not read back equal"
}

@test "migration_3_0_0_secrets::validate_store: accepts the store only when the password opens it" {
  source components/shared/overlays/common/usr/lib/component/migrations/migration-to-3.0.0-secrets
  stub_log
  store="${BATS_TEST_TMPDIR}/keystore.p12"
  KEYTOOL_STOREPASS=store-pass keytool -genkeypair -keyalg RSA -keysize 2048 -alias unit \
    -dname CN=unit -storetype pkcs12 -keystore "${store}" -storepass:env KEYTOOL_STOREPASS 2>/dev/null

  run migration_3_0_0_secrets::require_tools
  assert_success

  run migration_3_0_0_secrets::validate_store "${store}" pkcs12 store-pass
  assert_success

  run migration_3_0_0_secrets::validate_store "${store}" pkcs12 wrong-pass
  assert_failure

  run migration_3_0_0_secrets::validate_store "${BATS_TEST_TMPDIR}/absent.p12" pkcs12 store-pass
  assert_failure
}

@test "migration_3_0_0_secrets::verify_store_opens: checks a store only when both its file and its password exist" {
  source components/shared/overlays/common/usr/lib/component/migrations/migration-to-3.0.0-secrets
  stub_log
  # shellcheck disable=SC2329 # called by migration_3_0_0_secrets::verify_store_opens
  migration_3_0_0_secrets::validate_store() {
    printf '%s\0' "$@" > "${BATS_TEST_TMPDIR}/validate.arguments"
    [[ "$3" != wrong-pass ]]
  }
  local value=ks-pass-1 wrong=wrong-pass absent=""
  store="${BATS_TEST_TMPDIR}/ap-keystore.p12"
  printf '%s' STOREBYTES > "${store}"

  run migration_3_0_0_secrets::verify_store_opens "${store}" PKCS12 "${value}" "identity keystore"
  assert_success
  assert_output --partial "opens"
  readarray -d '' -t received < "${BATS_TEST_TMPDIR}/validate.arguments"
  assert_equal "${#received[@]}" 3
  assert_equal "${received[0]}" "${store}"
  assert_equal "${received[1]}" PKCS12
  assert_equal "${received[2]}" ks-pass-1

  run migration_3_0_0_secrets::verify_store_opens "${store}" PKCS12 "${wrong}" "identity keystore"
  assert_failure 2
  assert_output --partial "does not open"

  run migration_3_0_0_secrets::verify_store_opens "${store}" PKCS12 "${absent}" "TLS keystore"
  assert_success
  assert_output --partial "skipped"

  run migration_3_0_0_secrets::verify_store_opens "${BATS_TEST_TMPDIR}/absent.p12" PKCS12 "${value}" "TLS keystore"
  assert_success
  assert_output --partial "skipped"
}

@test "migration_3_0_0_secrets::import_store_blob: writes the stored blob only when no file exists" {
  source components/shared/overlays/common/usr/lib/component/migrations/migration-to-3.0.0-secrets
  stub_log
  printf '%s' KEYSTOREBYTES > "${BATS_TEST_TMPDIR}/blob.plain"
  local cipher
  cipher="$(legacy_encrypt unit-legacy-master < "${BATS_TEST_TMPDIR}/blob.plain")"
  mkdir "${BATS_TEST_TMPDIR}/security"
  destination="${BATS_TEST_TMPDIR}/security/keystore.p12"

  CLUSTER_SECRET_KEY="unit-legacy-master" run migration_3_0_0_secrets::import_store_blob "${destination}" "${cipher}" "identity keystore"
  assert_success
  assert_output --partial "materialized"
  assert_files_equal "${BATS_TEST_TMPDIR}/blob.plain" "${destination}"

  printf '%s' DISK-EDITED > "${destination}"
  run migration_3_0_0_secrets::import_store_blob "${destination}" "${cipher}" "identity keystore"
  assert_success
  assert_output --partial "primary source"
  content="$(< "${destination}")"
  assert_equal "${content}" DISK-EDITED

  rm "${destination}"
  MIGRATION_3_0_0_SECRETS_DRY_RUN=true run migration_3_0_0_secrets::import_store_blob "${destination}" "${cipher}" "identity keystore"
  assert_success
  assert_output --partial "would materialize"
  written="$(find "${BATS_TEST_TMPDIR}/security" -mindepth 1)"
  assert_equal "${written}" ""
}

@test "migration_3_0_0_secrets::read_cluster_database: fills the maps when the integrity hash verifies, and refuses otherwise" {
  source components/shared/overlays/common/usr/lib/component/migrations/migration-to-3.0.0-secrets
  stub_log
  stub_migration_3_0_0_secrets_db_client
  fill_db_coordinates
  # shellcheck disable=SC2034 # read by name by migration_3_0_0_secrets::read_cluster_database
  local -A passwords=() blobs=()
  plain='legacy p@ss/with "specials" and spaces'
  cipher="$(printf '%s' "${plain}" | legacy_encrypt unit-legacy-master)"
  digest="$(printf '%s' "${plain}" | openssl dgst -sha256)"

  script_answers TLS-KEYSTORE-PASSWORD "${cipher}" "${digest##* }"
  CLUSTER_SECRET_KEY="unit-legacy-master" migration_3_0_0_secrets::read_cluster_database passwords blobs \
    2> "${BATS_TEST_TMPDIR}/read.log"
  assert_equal "${passwords[TLS-KEYSTORE-PASSWORD]}" "${plain}"
  assert_file_contains "${BATS_TEST_TMPDIR}/read.log" "integrity verified"

  script_answers TLS-KEYSTORE-PASSWORD "${cipher}" 0000000000000000000000000000000000000000000000000000000000000000
  CLUSTER_SECRET_KEY="unit-legacy-master" run migration_3_0_0_secrets::read_cluster_database passwords blobs
  assert_failure 2
  assert_output --partial "integrity hash"
}

@test "migration_3_0_0_secrets::read_cluster_database: refuses by name before anything is written when an entry is unknown" {
  source components/shared/overlays/common/usr/lib/component/migrations/migration-to-3.0.0-secrets
  stub_log
  stub_migration_3_0_0_secrets_db_client
  fill_db_coordinates
  # shellcheck disable=SC2034 # read by name by migration_3_0_0_secrets::read_cluster_database
  local -A passwords=() blobs=()
  script_answers $'TLS-KEYSTORE-PASSWORD\nCUSTOM-THING'

  run migration_3_0_0_secrets::read_cluster_database passwords blobs

  assert_failure 2
  assert_output --partial CUSTOM-THING
  mapfile -t statements < "${BATS_TEST_TMPDIR}/statements"
  assert_equal "${#statements[@]}" 1
}

@test "migration_3_0_0_secrets::drop_cluster_tables: reports and issues no statement when the run is dry" {
  source components/shared/overlays/common/usr/lib/component/migrations/migration-to-3.0.0-secrets
  stub_log
  stub_migration_3_0_0_secrets_db_client
  fill_db_coordinates

  MIGRATION_3_0_0_SECRETS_DRY_RUN=true run migration_3_0_0_secrets::drop_cluster_tables
  assert_success
  assert_output --partial "would drop table"
  assert_file_not_exists "${BATS_TEST_TMPDIR}/statements"

  run migration_3_0_0_secrets::drop_cluster_tables
  assert_success
  assert_file_contains "${BATS_TEST_TMPDIR}/statements" "DROP TABLE IF EXISTS"
}

@test "migration_3_0_0_secrets::read_cluster_files: decrypts the known keys and refuses when a name never lived there" {
  source components/shared/overlays/common/usr/lib/component/migrations/migration-to-3.0.0-secrets
  stub_log
  local -A passwords=()
  secrets="${BATS_TEST_TMPDIR}/secrets"
  mkdir "${secrets}"
  printf '%s' fs-admin-pass | legacy_encrypt unit-legacy-master > "${secrets}/ADMIN-PASSWORD"
  printf '%s' stale-backup > "${secrets}/ADMIN-PASSWORD.bak_1700000000"

  CLUSTER_SECRET_KEY="unit-legacy-master" migration_3_0_0_secrets::read_cluster_files "${secrets}" passwords
  assert_equal "${passwords[ADMIN-PASSWORD]}" fs-admin-pass

  printf '%s' KEYSTOREBYTES | legacy_encrypt unit-legacy-master > "${secrets}/SECURITY-KEYSTORE-FILE"
  CLUSTER_SECRET_KEY="unit-legacy-master" run migration_3_0_0_secrets::read_cluster_files "${secrets}" passwords
  assert_failure 2
  assert_output --partial SECURITY-KEYSTORE-FILE
}

@test "migration_3_0_0_secrets::remove_cluster_files: removes the keys and their backups, and only reports when the run is dry" {
  source components/shared/overlays/common/usr/lib/component/migrations/migration-to-3.0.0-secrets
  stub_log
  secrets="${BATS_TEST_TMPDIR}/secrets"
  mkdir "${secrets}"
  printf '%s' cipher > "${secrets}/ADMIN-PASSWORD"
  printf '%s' stale-backup > "${secrets}/ADMIN-PASSWORD.bak_1700000000"

  MIGRATION_3_0_0_SECRETS_DRY_RUN=true run migration_3_0_0_secrets::remove_cluster_files "${secrets}"
  assert_success
  assert_output --partial "would remove 2 file(s)"
  assert_file_exists "${secrets}/ADMIN-PASSWORD"
  assert_file_exists "${secrets}/ADMIN-PASSWORD.bak_1700000000"

  run migration_3_0_0_secrets::remove_cluster_files "${secrets}"
  assert_success
  left="$(find "${secrets}" -mindepth 1)"
  assert_equal "${left}" ""
}

@test "migration_3_0_0_secrets::extract_property: reverses the 2.x escaping and takes the last occurrence when the key is present" {
  source components/shared/overlays/common/usr/lib/component/migrations/migration-to-3.0.0-secrets
  stub_log
  local value
  properties="${BATS_TEST_TMPDIR}/domibus.properties"
  cat > "${properties}" <<'PROPERTIES'
# comment
domibus.security.keystore.password=simple-pass
domibus.security.truststore.password=first
domibus.security.truststore.password=last-wins
domibus.spaced.key = spaced-value
domibus.escaped.value=with\\backslash and ${:$}{placeholder}
domibus.empty.value=
PROPERTIES
  printf 'domibus.crlf.value=crlf-pass\r\n' >> "${properties}"

  migration_3_0_0_secrets::extract_property "${properties}" domibus.security.keystore.password value
  assert_equal "${value}" simple-pass

  migration_3_0_0_secrets::extract_property "${properties}" domibus.security.truststore.password value
  assert_equal "${value}" last-wins

  migration_3_0_0_secrets::extract_property "${properties}" domibus.spaced.key value
  assert_equal "${value}" spaced-value

  migration_3_0_0_secrets::extract_property "${properties}" domibus.escaped.value value
  assert_equal "${value}" "with\\backslash and \${placeholder}"

  migration_3_0_0_secrets::extract_property "${properties}" domibus.crlf.value value
  assert_equal "${value}" crlf-pass

  run migration_3_0_0_secrets::extract_property "${properties}" domibus.empty.value value
  assert_failure

  run migration_3_0_0_secrets::extract_property "${properties}" no.such.key value
  assert_failure

  run migration_3_0_0_secrets::extract_property "${BATS_TEST_TMPDIR}/absent.properties" any value
  assert_failure
}

@test "migration_3_0_0_secrets::extract_property: ends the run naming the file when a source exists and cannot be read" {
  source components/shared/overlays/common/usr/lib/component/migrations/migration-to-3.0.0-secrets
  stub_log
  local value
  properties="${BATS_TEST_TMPDIR}/unreadable.properties"
  xml="${BATS_TEST_TMPDIR}/unreadable.xml"
  printf 'domibus.security.keystore.password=hidden\n' > "${properties}"
  printf '<Connector keystorePass="hidden"/>\n' > "${xml}"
  chmod 000 "${properties}" "${xml}"

  run migration_3_0_0_secrets::extract_property "${properties}" domibus.security.keystore.password value
  assert_failure 2
  assert_output --partial "'${properties}' exists and cannot be read by this user"

  run migration_3_0_0_secrets::extract_xml_attr "${xml}" keystorePass value
  assert_failure 2
  assert_output --partial "'${xml}' exists and cannot be read by this user"

  run migration_3_0_0_secrets::extract_property "${BATS_TEST_TMPDIR}/absent.properties" domibus.security.keystore.password value
  assert_failure 1

  run migration_3_0_0_secrets::extract_xml_attr "${BATS_TEST_TMPDIR}/absent.xml" keystorePass value
  assert_failure 1
}

@test "migration_3_0_0_secrets::extract_xml_attr: reverses the entities when the attribute has one value, and refuses conflicting ones" {
  source components/shared/overlays/common/usr/lib/component/migrations/migration-to-3.0.0-secrets
  stub_log
  local value
  server="${BATS_TEST_TMPDIR}/server.xml"
  cat > "${server}" <<'SERVER'
<Server>
  <Connector port="8443" SSLEnabled="true"
             keystorePass="tls&amp;key&quot;pass" keystoreFile="/x/tls-keystore.p12"
             truststorePass="trust-pass" keyAlias="party"/>
</Server>
SERVER

  migration_3_0_0_secrets::extract_xml_attr "${server}" keystorePass value
  assert_equal "${value}" 'tls&key"pass'

  migration_3_0_0_secrets::extract_xml_attr "${server}" truststorePass value
  assert_equal "${value}" trust-pass

  run migration_3_0_0_secrets::extract_xml_attr "${server}" nosuchattr value
  assert_failure

  printf '<a keystorePass="one"/><b keystorePass="two"/>\n' > "${BATS_TEST_TMPDIR}/conflicted.xml"
  run migration_3_0_0_secrets::extract_xml_attr "${BATS_TEST_TMPDIR}/conflicted.xml" keystorePass value
  assert_failure 2
  assert_output --partial "conflicting values"
}

@test "migration_3_0_0_secrets::place_file: places the file, lets it stand or refuses when the destination is free, equal or different, and keeps the 2.x source each time" {
  source components/shared/overlays/common/usr/lib/component/migrations/migration-to-3.0.0-secrets
  stub_log
  source_file="${BATS_TEST_TMPDIR}/origin-keystore.p12"
  printf '%s' STORE-BYTES > "${source_file}"
  printf '%s' STORE-BYTES > "${BATS_TEST_TMPDIR}/expected.p12"
  destination="${BATS_TEST_TMPDIR}/security/placed/keystore.p12"

  run migration_3_0_0_secrets::place_file "${source_file}" "${destination}" 0640 "identity keystore"
  assert_success
  assert_output --partial "byte-verified"
  assert_files_equal "${BATS_TEST_TMPDIR}/expected.p12" "${destination}"
  assert_file_permission 640 "${destination}"
  assert_files_equal "${BATS_TEST_TMPDIR}/expected.p12" "${source_file}"

  run migration_3_0_0_secrets::place_file "${source_file}" "${destination}" 0640 "identity keystore"
  assert_success
  assert_output --partial "already holds"
  assert_files_equal "${BATS_TEST_TMPDIR}/expected.p12" "${source_file}"

  printf '%s' ANOTHER-STORE > "${destination}"
  run migration_3_0_0_secrets::place_file "${source_file}" "${destination}" 0640 "identity keystore"
  assert_failure 2
  assert_output --partial "exists but differs"
  content="$(< "${destination}")"
  assert_equal "${content}" ANOTHER-STORE
  assert_files_equal "${BATS_TEST_TMPDIR}/expected.p12" "${source_file}"

  rm "${destination}"
  MIGRATION_3_0_0_SECRETS_DRY_RUN=true run migration_3_0_0_secrets::place_file "${source_file}" "${destination}" 0640 "identity keystore"
  assert_success
  assert_output --partial "would place"
  written="$(find "${BATS_TEST_TMPDIR}/security" -type f)"
  assert_equal "${written}" ""
  assert_files_equal "${BATS_TEST_TMPDIR}/expected.p12" "${source_file}"

  run migration_3_0_0_secrets::place_file "${BATS_TEST_TMPDIR}/absent.p12" "${destination}" 0640 "identity keystore"
  assert_success
  assert_output --partial "nothing to place"
  written="$(find "${BATS_TEST_TMPDIR}/security" -type f)"
  assert_equal "${written}" ""
}

@test "migration_3_0_0_secrets::relocate_key_file: moves the key byte for byte with mode 600 and removes the source when the copy verifies" {
  source components/shared/overlays/common/usr/lib/component/migrations/migration-to-3.0.0-secrets
  stub_log
  key_source="${BATS_TEST_TMPDIR}/encrypted.key"
  printf '%s' '#KEYBYTES-IV||KEY' > "${key_source}"
  printf '%s' '#KEYBYTES-IV||KEY' > "${BATS_TEST_TMPDIR}/expected.key"
  destination="${BATS_TEST_TMPDIR}/security/encrypt/encrypted.key"

  run migration_3_0_0_secrets::relocate_key_file "${key_source}" "${destination}" "property-encryption key"

  assert_success
  assert_output --partial "byte-verified"
  assert_files_equal "${BATS_TEST_TMPDIR}/expected.key" "${destination}"
  assert_file_permission 600 "${destination}"
  assert_file_not_exists "${key_source}"
}

@test "migration_3_0_0_secrets::relocate_key_file: removes the source when the destination already holds the same key, and refuses two different keys" {
  source components/shared/overlays/common/usr/lib/component/migrations/migration-to-3.0.0-secrets
  stub_log
  key_source="${BATS_TEST_TMPDIR}/encrypted.key"
  destination="${BATS_TEST_TMPDIR}/destination.key"
  printf '%s' '#KEYBYTES-IV||KEY' > "${destination}"

  printf '%s' '#KEYBYTES-IV||KEY' > "${key_source}"
  run migration_3_0_0_secrets::relocate_key_file "${key_source}" "${destination}" "property-encryption key"
  assert_success
  assert_output --partial "already holds"
  assert_file_not_exists "${key_source}"

  printf '%s' DIFFERENT-KEY > "${key_source}"
  run migration_3_0_0_secrets::relocate_key_file "${key_source}" "${destination}" "property-encryption key"
  assert_failure 2
  assert_output --partial "cannot both be right"
}

@test "migration_3_0_0_secrets::relocate_key_file: reports and moves nothing when the run is dry" {
  source components/shared/overlays/common/usr/lib/component/migrations/migration-to-3.0.0-secrets
  stub_log
  key_source="${BATS_TEST_TMPDIR}/encrypted.key"
  printf '%s' FRESHKEY > "${key_source}"

  MIGRATION_3_0_0_SECRETS_DRY_RUN=true run migration_3_0_0_secrets::relocate_key_file "${key_source}" \
    "${BATS_TEST_TMPDIR}/destination.key" "property-encryption key"

  assert_success
  assert_output --partial "would relocate"
  content="$(< "${key_source}")"
  assert_equal "${content}" FRESHKEY
}

@test "migration_3_0_0_secrets::retire_path: removes a retired key home, and only reports when the run is dry" {
  source components/shared/overlays/common/usr/lib/component/migrations/migration-to-3.0.0-secrets
  stub_log
  home="${BATS_TEST_TMPDIR}/legacy-encrypt"
  mkdir "${home}"
  printf '%s' KEY > "${home}/encrypted.key"

  MIGRATION_3_0_0_SECRETS_DRY_RUN=true run migration_3_0_0_secrets::retire_path "${home}"
  assert_success
  assert_output --partial "would remove"
  assert_dir_exists "${home}"

  run migration_3_0_0_secrets::retire_path "${home}"
  assert_success
  assert_dir_not_exists "${home}"
}

@test "migration_3_0_0_secrets::delete_decrypted_rows: deletes the backup rows, reports their count in a dry run and issues nothing when there are none" {
  source components/shared/overlays/common/usr/lib/component/migrations/migration-to-3.0.0-secrets
  stub_log
  stub_migration_3_0_0_secrets_db_client
  fill_db_coordinates

  script_answers 2
  MIGRATION_3_0_0_SECRETS_DRY_RUN=true run migration_3_0_0_secrets::delete_decrypted_rows
  assert_success
  assert_output --partial "would delete 2"
  mapfile -t statements < "${BATS_TEST_TMPDIR}/statements"
  assert_equal "${#statements[@]}" 1

  script_answers 2
  run migration_3_0_0_secrets::delete_decrypted_rows
  assert_success
  mapfile -t statements < "${BATS_TEST_TMPDIR}/statements"
  assert_equal "${#statements[@]}" 2
  assert_file_contains "${BATS_TEST_TMPDIR}/statements" "DELETE"

  script_answers 0
  run migration_3_0_0_secrets::delete_decrypted_rows
  assert_success
  assert_output --partial "no '.decrypted' backup rows"
  mapfile -t statements < "${BATS_TEST_TMPDIR}/statements"
  assert_equal "${#statements[@]}" 1
}
