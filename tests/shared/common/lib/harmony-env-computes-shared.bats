#!/usr/bin/env bats
# shellcheck extended-analysis=local # the full analysis is slow here
# shellcheck disable=SC2030,SC2031 # bats runs each test in a process of its own
load ../../../test_helper.bash

@test "computes_shared::settle_db_url_authority_value: leaves a row the operator set alone when it agrees with the URL" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  env_emit_class=derived
  env_emit_origin=t_compute
  env_class[HARMONY_T_ROW]=operator
  env_origin[HARMONY_T_ROW]="env"
  HARMONY_T_ROW=db

  computes_shared::settle_db_url_authority_value HARMONY_T_ROW db HARMONY_T_URL

  assert_equal "${HARMONY_T_ROW}" db
  assert_equal "${env_class[HARMONY_T_ROW]}" operator
  assert_equal "${env_origin[HARMONY_T_ROW]}" env
  assert_equal "${#emit_buffer[@]}" 0
}

@test "computes_shared::settle_db_url_authority_value: gives the row the URL's value and clears its class and origin when neither the operator nor a legacy name set it" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  env_emit_class=derived
  env_emit_origin=t_compute
  env_class[HARMONY_T_DEFAULTED]=default
  env_class[HARMONY_T_DERIVED]=derived
  env_origin[HARMONY_T_DERIVED]=t_earlier_compute
  env_class[HARMONY_T_SETTLED]=default
  HARMONY_T_DEFAULTED=catalog
  HARMONY_T_DERIVED=earlier
  HARMONY_T_SETTLED=catalog

  computes_shared::settle_db_url_authority_value HARMONY_T_DEFAULTED db HARMONY_T_URL
  assert_equal "${emit_buffer[HARMONY_T_DEFAULTED]}" db
  assert_equal "${env_class[HARMONY_T_DEFAULTED]}" derived
  assert_equal "${env_origin[HARMONY_T_DEFAULTED]}" t_compute
  seen_by_child="$(printenv HARMONY_T_DEFAULTED)"
  assert_equal "${seen_by_child}" db

  computes_shared::settle_db_url_authority_value HARMONY_T_DERIVED db HARMONY_T_URL
  assert_equal "${emit_buffer[HARMONY_T_DERIVED]}" db
  assert_equal "${env_origin[HARMONY_T_DERIVED]}" t_compute

  computes_shared::settle_db_url_authority_value HARMONY_T_SETTLED db HARMONY_T_URL false
  assert_equal "${emit_buffer[HARMONY_T_SETTLED]-absent}" absent
  assert_equal "${env_class[HARMONY_T_SETTLED]-absent}" absent
  assert_equal "${env_origin[HARMONY_T_SETTLED]-absent}" absent
  seen_by_child="$(printenv HARMONY_T_SETTLED)"
  assert_equal "${seen_by_child}" db
}

@test "computes_shared::settle_db_url_authority_value: refuses a row the operator or a legacy name set when it differs from the URL" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  stub_log

  env_class[HARMONY_T_ROW]=operator
  HARMONY_T_ROW=other run computes_shared::settle_db_url_authority_value HARMONY_T_ROW db HARMONY_T_URL
  assert_failure
  assert_output --partial "HARMONY_T_ROW='other' contradicts HARMONY_T_URL, which requires 'db'"

  env_class[HARMONY_T_ROW]=legacy
  HARMONY_T_ROW=other run computes_shared::settle_db_url_authority_value HARMONY_T_ROW db HARMONY_T_URL
  assert_failure
  assert_output --partial "HARMONY_T_ROW='other' contradicts HARMONY_T_URL, which requires 'db'"
}

@test "computes_shared::payload_path_follows: points the path at the file under the runtime directory when a payload is set" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  env_emit_class=derived
  env_emit_origin=t_compute
  env_class[HARMONY_T_PATH]=default
  env_origin[HARMONY_T_PATH]=t_earlier_compute

  HARMONY_RUNTIME_DIR=/run/t HARMONY_T_PAYLOAD_B64=cGF5bG9hZA== \
    computes_shared::payload_path_follows HARMONY_T_PATH HARMONY_T_PAYLOAD_B64 t.xml

  assert_equal "${emit_buffer[HARMONY_T_PATH]}" /run/t/t.xml
  assert_equal "${env_class[HARMONY_T_PATH]}" derived
  assert_equal "${env_origin[HARMONY_T_PATH]}" t_compute
}

@test "computes_shared::payload_path_follows: leaves the path alone when no payload is set" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  env_emit_class=derived
  env_emit_origin=t_compute
  env_class[HARMONY_T_PATH]=operator
  HARMONY_T_PATH=/etc/t.xml

  HARMONY_RUNTIME_DIR=/run/t computes_shared::payload_path_follows HARMONY_T_PATH HARMONY_T_PAYLOAD_B64 t.xml

  assert_equal "${#emit_buffer[@]}" 0
  assert_equal "${HARMONY_T_PATH}" /etc/t.xml
  assert_equal "${env_class[HARMONY_T_PATH]}" operator
}

@test "computes_shared::undeclared_db_tls_mode: prints preferred when the host is localhost and no URL is given, and verify-full for every other pair" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared

  run computes_shared::undeclared_db_tls_mode localhost ""
  assert_success
  assert_output preferred

  local host
  for host in db.example.org 127.0.0.1 ::1 ""; do
    run computes_shared::undeclared_db_tls_mode "${host}" ""
    assert_success
    assert_output verify-full
  done

  run computes_shared::undeclared_db_tls_mode localhost jdbc:mysql://localhost:3306/harmony_ap
  assert_success
  assert_output verify-full
}

@test "computes_shared::compute_db_url: composes the URL from the tuple under the posture when no URL is set" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  env_emit_class=derived
  env_emit_origin=db_url

  computes_shared::compute_db_url
  assert_equal "${#emit_buffer[@]}" 1
  assert_equal "${emit_buffer[HARMONY_DB_TLS_MODE]}" verify-full

  expected_url="$(database::build_url mysql db 3306 harmony_ap verify-full /etc/harmony-ap/db-ca.pem)"
  HARMONY_DB_TYPE=mysql HARMONY_DB_HOST=db HARMONY_DB_PORT=3306 HARMONY_DB_SCHEMA=harmony_ap \
    HARMONY_DB_TLS_MODE=verify-full HARMONY_DB_TLS_CA_PATH=/etc/harmony-ap/db-ca.pem computes_shared::compute_db_url
  assert_equal "${emit_buffer[HARMONY_DB_URL]}" "${expected_url}"

  unset HARMONY_DB_URL
  expected_url="$(database::build_url mariadb db 3307 harmony_smp verify-ca /etc/harmony-smp/db-ca.pem)"
  HARMONY_DB_TYPE=mariadb HARMONY_DB_HOST=db HARMONY_DB_PORT=3307 HARMONY_DB_SCHEMA=harmony_smp \
    HARMONY_DB_TLS_MODE=verify-ca HARMONY_DB_TLS_CA_PATH=/etc/harmony-smp/db-ca.pem computes_shared::compute_db_url
  assert_equal "${emit_buffer[HARMONY_DB_URL]}" "${expected_url}"
}

@test "computes_shared::compute_db_url: takes type, host, port and schema from the URL and adds the posture to it when a URL is set" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  env_emit_class=derived
  env_emit_origin=db_url
  env_class[HARMONY_DB_TYPE]=default
  env_class[HARMONY_DB_HOST]=default
  env_class[HARMONY_DB_PORT]=default
  env_class[HARMONY_DB_SCHEMA]=default
  HARMONY_DB_TYPE=mysql
  HARMONY_DB_HOST=localhost
  HARMONY_DB_PORT=3306
  HARMONY_DB_SCHEMA=harmony_smp
  HARMONY_DB_URL=jdbc:mariadb://smp-db.example.org/smp
  HARMONY_DB_TLS_MODE=verify-full
  expected_url="$(database::url_with_tls_params "${HARMONY_DB_URL}" mariadb verify-full "")"
  expected_driver="$(database::driver_from_url "${HARMONY_DB_URL}")"

  computes_shared::compute_db_url
  computes_shared::compute_db_driver

  assert_equal "${HARMONY_DB_TYPE}" mariadb
  assert_equal "${HARMONY_DB_HOST}" smp-db.example.org
  assert_equal "${HARMONY_DB_PORT}" "${DATABASE_DEFAULT_PORT}"
  assert_equal "${HARMONY_DB_SCHEMA}" smp
  assert_equal "${emit_buffer[HARMONY_DB_URL]}" "${expected_url}"
  assert_equal "${emit_buffer[HARMONY_DB_DRIVER]}" "${expected_driver}"
}

@test "computes_shared::compute_db_url: publishes the mode as a default from the host and the URL as declared when none is set" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  env_emit_class=derived
  env_emit_origin=db_url

  expected_url="$(database::build_url mysql localhost 3306 harmony_ap preferred "")"
  HARMONY_DB_TYPE=mysql HARMONY_DB_HOST=localhost HARMONY_DB_PORT=3306 HARMONY_DB_SCHEMA=harmony_ap \
    computes_shared::compute_db_url
  assert_equal "${emit_buffer[HARMONY_DB_TLS_MODE]}" preferred
  assert_equal "${env_class[HARMONY_DB_TLS_MODE]}" default
  assert_equal "${emit_buffer[HARMONY_DB_URL]}" "${expected_url}"

  unset HARMONY_DB_URL HARMONY_DB_TLS_MODE
  emit_buffer=()
  env_class=()
  expected_url="$(database::build_url mysql db 3306 harmony_ap verify-full "")"
  HARMONY_DB_TYPE=mysql HARMONY_DB_HOST=db HARMONY_DB_PORT=3306 HARMONY_DB_SCHEMA=harmony_ap \
    computes_shared::compute_db_url
  assert_equal "${emit_buffer[HARMONY_DB_TLS_MODE]}" verify-full
  assert_equal "${emit_buffer[HARMONY_DB_URL]}" "${expected_url}"

  unset HARMONY_DB_URL HARMONY_DB_TLS_MODE
  emit_buffer=()
  env_class=()
  expected_url="$(database::build_url mysql localhost 3306 harmony_ap verify-ca "")"
  HARMONY_DB_TYPE=mysql HARMONY_DB_HOST=localhost HARMONY_DB_PORT=3306 HARMONY_DB_SCHEMA=harmony_ap \
    HARMONY_DB_TLS_MODE=verify-ca computes_shared::compute_db_url
  assert_equal "${emit_buffer[HARMONY_DB_TLS_MODE]-absent}" absent
  assert_equal "${emit_buffer[HARMONY_DB_URL]}" "${expected_url}"

  unset HARMONY_DB_URL HARMONY_DB_TLS_MODE
  emit_buffer=()
  env_class=([HARMONY_DB_HOST]=default)
  HARMONY_DB_HOST=localhost
  HARMONY_DB_URL=jdbc:mysql://localhost:3306/harmony_ap
  expected_url="$(database::url_with_tls_params "${HARMONY_DB_URL}" mysql verify-full "")"
  computes_shared::compute_db_url
  assert_equal "${emit_buffer[HARMONY_DB_TLS_MODE]}" verify-full
  assert_equal "${emit_buffer[HARMONY_DB_URL]}" "${expected_url}"
}

@test "computes_shared::compute_db_url: leaves a mode set empty as it is on the tuple and on the URL" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  env_emit_class=derived
  env_emit_origin=db_url
  HARMONY_DB_TLS_MODE=""

  expected_url="$(database::build_url mysql db 3306 harmony_ap verify-full "")"
  HARMONY_DB_TYPE=mysql HARMONY_DB_HOST=db HARMONY_DB_PORT=3306 HARMONY_DB_SCHEMA=harmony_ap \
    computes_shared::compute_db_url
  assert_equal "${HARMONY_DB_TLS_MODE-unset}" ""
  assert_equal "${emit_buffer[HARMONY_DB_TLS_MODE]-absent}" absent
  assert_equal "${emit_buffer[HARMONY_DB_URL]}" "${expected_url}"

  emit_buffer=()
  env_class=()
  HARMONY_DB_URL=jdbc:mysql://db:3306/harmony_ap
  expected_url="$(database::url_with_tls_params "${HARMONY_DB_URL}" mysql verify-full "")"
  computes_shared::compute_db_url
  assert_equal "${HARMONY_DB_TLS_MODE-unset}" ""
  assert_equal "${emit_buffer[HARMONY_DB_TLS_MODE]-absent}" absent
  assert_equal "${emit_buffer[HARMONY_DB_URL]}" "${expected_url}"
}

@test "computes_shared::compute_db_url: names the payload's file as the CA path before the URL is read when a CA payload is set" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  env_emit_class=derived
  env_emit_origin=db_url
  env_class[HARMONY_DB_TLS_CA_PATH]=default
  HARMONY_DB_TLS_CA_PATH=/etc/harmony-ap/db-ca.pem
  payload_file="$(database::tls_ca_payload_path main /run/harmony-ap)"

  HARMONY_RUNTIME_DIR=/run/harmony-ap HARMONY_DB_TLS_CA_B64=cGF5bG9hZA== HARMONY_DB_TYPE=mysql \
    HARMONY_DB_HOST=db HARMONY_DB_SCHEMA=harmony_ap HARMONY_DB_TLS_MODE=verify-full computes_shared::compute_db_url
  assert_equal "${HARMONY_DB_TLS_CA_PATH}" "${payload_file}"
  assert_equal "${env_class[HARMONY_DB_TLS_CA_PATH]}" derived
  expected_url="$(database::build_url mysql db "" harmony_ap verify-full "${payload_file}")"
  assert_equal "${emit_buffer[HARMONY_DB_URL]}" "${expected_url}"

  unset HARMONY_DB_URL
  HARMONY_RUNTIME_DIR=/run/harmony-ap HARMONY_DB_TLS_CA_B64=cGF5bG9hZA== HARMONY_DB_TYPE=mysql \
    HARMONY_DB_HOST=db HARMONY_DB_SCHEMA=harmony_ap HARMONY_DB_TLS_MODE=preferred computes_shared::compute_db_url
  assert_equal "${HARMONY_DB_TLS_CA_PATH}" "${payload_file}"
  expected_url="$(database::build_url mysql db "" harmony_ap preferred "")"
  assert_equal "${emit_buffer[HARMONY_DB_URL]}" "${expected_url}"
}

@test "computes_shared::compute_db_url: refuses when a split value the operator set contradicts the URL" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  stub_log
  env_class[HARMONY_DB_HOST]=operator

  HARMONY_DB_HOST=other HARMONY_DB_URL=jdbc:mysql://db:3306/harmony_ap run computes_shared::compute_db_url

  assert_failure
  assert_output --partial "HARMONY_DB_HOST='other' contradicts HARMONY_DB_URL"
}

@test "computes_shared::compute_db_url: refuses when an operator's CA path sits beside the payload" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  stub_log
  env_class[HARMONY_DB_TLS_CA_PATH]=operator

  HARMONY_DB_TLS_CA_PATH=/etc/harmony-ap/db-ca.pem HARMONY_DB_TLS_CA_B64=cGF5bG9hZA== \
    HARMONY_RUNTIME_DIR=/run/harmony-ap HARMONY_DB_HOST=db HARMONY_DB_SCHEMA=harmony_ap run computes_shared::compute_db_url

  assert_failure
  assert_output --partial "HARMONY_DB_TLS_CA_PATH and HARMONY_DB_TLS_CA_B64 are both set"
}

@test "computes_shared::compute_tls_flags: publishes the port and cookie defaults and the three flags of the mode when the mode is each of the three" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  env_emit_class=derived
  env_emit_origin=tls_flags

  HARMONY_SERVER_TLS_MODE=direct computes_shared::compute_tls_flags
  assert_equal "${emit_buffer[HARMONY_SERVER_PORT]}" 8443
  assert_equal "${emit_buffer[HARMONY_AUTH_CONSOLE_SESSION_COOKIE_SECURE]}" true
  assert_equal "${emit_buffer[HARMONY_SERVER_SSL_ENABLED]}" true
  assert_equal "${emit_buffer[HARMONY_SERVER_SCHEME]}" https
  assert_equal "${emit_buffer[HARMONY_SERVER_SECURE]}" true

  unset HARMONY_SERVER_PORT HARMONY_AUTH_CONSOLE_SESSION_COOKIE_SECURE
  HARMONY_SERVER_TLS_MODE=offloaded computes_shared::compute_tls_flags
  assert_equal "${emit_buffer[HARMONY_SERVER_PORT]}" 8080
  assert_equal "${emit_buffer[HARMONY_AUTH_CONSOLE_SESSION_COOKIE_SECURE]}" true
  assert_equal "${emit_buffer[HARMONY_SERVER_SSL_ENABLED]}" false
  assert_equal "${emit_buffer[HARMONY_SERVER_SCHEME]}" https
  assert_equal "${emit_buffer[HARMONY_SERVER_SECURE]}" true

  unset HARMONY_SERVER_PORT HARMONY_AUTH_CONSOLE_SESSION_COOKIE_SECURE
  HARMONY_SERVER_TLS_MODE=disabled computes_shared::compute_tls_flags
  assert_equal "${emit_buffer[HARMONY_SERVER_PORT]}" 8080
  assert_equal "${emit_buffer[HARMONY_AUTH_CONSOLE_SESSION_COOKIE_SECURE]}" false
  assert_equal "${emit_buffer[HARMONY_SERVER_SSL_ENABLED]}" false
  assert_equal "${emit_buffer[HARMONY_SERVER_SCHEME]}" http
  assert_equal "${emit_buffer[HARMONY_SERVER_SECURE]}" false
}

@test "computes_shared::compute_tls_flags: defaults the mode to direct when none is set, cluster or not" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  env_emit_class=derived
  env_emit_origin=tls_flags

  computes_shared::compute_tls_flags
  assert_equal "${emit_buffer[HARMONY_SERVER_TLS_MODE]}" direct
  assert_equal "${env_class[HARMONY_SERVER_TLS_MODE]}" default

  unset HARMONY_SERVER_TLS_MODE "env_class[HARMONY_SERVER_TLS_MODE]" "emit_buffer[HARMONY_SERVER_TLS_MODE]"
  HARMONY_CLUSTER_ENABLED=true computes_shared::compute_tls_flags
  assert_equal "${emit_buffer[HARMONY_SERVER_TLS_MODE]}" direct
  assert_equal "${env_class[HARMONY_SERVER_TLS_MODE]}" default
}

@test "computes_shared::compute_tls_flags: leaves the port and the cookie in place when the operator set them" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  env_emit_class=derived
  env_emit_origin=tls_flags
  env_class[HARMONY_SERVER_PORT]=operator
  env_class[HARMONY_AUTH_CONSOLE_SESSION_COOKIE_SECURE]=operator
  HARMONY_SERVER_PORT=9443
  HARMONY_AUTH_CONSOLE_SESSION_COOKIE_SECURE=false

  HARMONY_SERVER_TLS_MODE=direct computes_shared::compute_tls_flags

  assert_equal "${HARMONY_SERVER_PORT}" 9443
  assert_equal "${HARMONY_AUTH_CONSOLE_SESSION_COOKIE_SECURE}" false
  assert_equal "${env_class[HARMONY_SERVER_PORT]}" operator
  assert_equal "${env_class[HARMONY_AUTH_CONSOLE_SESSION_COOKIE_SECURE]}" operator
  assert_equal "${emit_buffer[HARMONY_SERVER_PORT]-absent}" absent
  assert_equal "${emit_buffer[HARMONY_AUTH_CONSOLE_SESSION_COOKIE_SECURE]-absent}" absent
}

@test "computes_shared::compute_tls_flags: refuses naming the mode row when the operator set one of the three flags" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  stub_log

  env_class=([HARMONY_SERVER_SSL_ENABLED]=operator)
  HARMONY_SERVER_TLS_MODE=direct run computes_shared::compute_tls_flags
  assert_failure
  assert_output --partial "HARMONY_SERVER_SSL_ENABLED is derived from HARMONY_SERVER_TLS_MODE and cannot be set"

  env_class=([HARMONY_SERVER_SCHEME]=operator)
  HARMONY_SERVER_TLS_MODE=direct run computes_shared::compute_tls_flags
  assert_failure
  assert_output --partial "HARMONY_SERVER_SCHEME is derived from HARMONY_SERVER_TLS_MODE and cannot be set"

  env_class=([HARMONY_SERVER_SECURE]=operator)
  HARMONY_SERVER_TLS_MODE=direct run computes_shared::compute_tls_flags
  assert_failure
  assert_output --partial "HARMONY_SERVER_SECURE is derived from HARMONY_SERVER_TLS_MODE and cannot be set"
}

@test "computes_shared::compute_forwarded_headers: publishes an empty trusted proxy pattern when the headers are off" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  env_emit_class=derived
  env_emit_origin=forwarded_headers

  HARMONY_HTTP_FORWARDED_HEADERS_ENABLED=false computes_shared::compute_forwarded_headers

  assert_equal "${emit_buffer[HARMONY_HTTP_FORWARDED_HEADERS_TRUSTED_PROXY_PATTERN]-absent}" ""
  assert_equal "${env_class[HARMONY_HTTP_FORWARDED_HEADERS_TRUSTED_PROXY_PATTERN]}" derived
}

@test "computes_shared::compute_forwarded_headers: keeps the operator's pattern when the headers are on" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  env_emit_class=derived
  env_emit_origin=forwarded_headers
  env_class[HARMONY_HTTP_FORWARDED_HEADERS_TRUSTED_PROXY_PATTERN]=operator
  HARMONY_HTTP_FORWARDED_HEADERS_TRUSTED_PROXY_PATTERN="10\.0\.0\.\d+"

  HARMONY_HTTP_FORWARDED_HEADERS_ENABLED=true computes_shared::compute_forwarded_headers

  assert_equal "${HARMONY_HTTP_FORWARDED_HEADERS_TRUSTED_PROXY_PATTERN}" "10\.0\.0\.\d+"
  assert_equal "${env_class[HARMONY_HTTP_FORWARDED_HEADERS_TRUSTED_PROXY_PATTERN]}" operator
  assert_equal "${#emit_buffer[@]}" 0
}

@test "computes_shared::compute_forwarded_headers: refuses an operator's pattern when the headers are off" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  stub_log
  env_class[HARMONY_HTTP_FORWARDED_HEADERS_TRUSTED_PROXY_PATTERN]=operator

  HARMONY_HTTP_FORWARDED_HEADERS_ENABLED=false HARMONY_HTTP_FORWARDED_HEADERS_TRUSTED_PROXY_PATTERN="10\.0\.0\.\d+" \
    run computes_shared::compute_forwarded_headers

  assert_failure
  assert_output --partial "HARMONY_HTTP_FORWARDED_HEADERS_TRUSTED_PROXY_PATTERN is derived from HARMONY_HTTP_FORWARDED_HEADERS_ENABLED and cannot be set"
}

@test "computes_shared::compute_access_log_retention: publishes the age in days when it is a whole number of them" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  env_emit_class=derived
  env_emit_origin=access_log_retention

  HARMONY_SERVER_ACCESS_LOG_MAX_AGE=48h computes_shared::compute_access_log_retention

  assert_equal "${emit_buffer[HARMONY_SERVER_ACCESS_LOG_MAX_DAYS]}" 2
}

@test "computes_shared::compute_access_log_retention: refuses when the operator set the internal row" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  stub_log
  env_class[HARMONY_SERVER_ACCESS_LOG_MAX_DAYS]=operator

  HARMONY_SERVER_ACCESS_LOG_MAX_AGE=48h HARMONY_SERVER_ACCESS_LOG_MAX_DAYS=7 run computes_shared::compute_access_log_retention

  assert_failure
  assert_output --partial "HARMONY_SERVER_ACCESS_LOG_MAX_DAYS is derived from HARMONY_SERVER_ACCESS_LOG_MAX_AGE and cannot be set"
}
