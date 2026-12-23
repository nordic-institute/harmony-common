#!/usr/bin/env bats
# shellcheck extended-analysis=local # the full analysis is slow here
# shellcheck disable=SC2030,SC2031 # bats runs each test in a process of its own
load ../../../test_helper.bash

@test "computes_smp::compute_sso_cas: composes the callback from the origin when no callback is set" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  source components/smp/overlays/common/usr/lib/harmony-smp/lib/harmony-env-computes-smp
  env_emit_class=derived
  env_emit_origin=sso_cas

  HARMONY_AUTH_CONSOLE_SSO_CAS_CALLBACK_ORIGIN=https://smp.example.org computes_smp::compute_sso_cas
  callback="${emit_buffer[HARMONY_AUTH_CONSOLE_SSO_CAS_CALLBACK_URL]}"
  route="${callback#https://smp.example.org}"
  assert_not_equal "${route}" "${callback}"
  assert_equal "${route:0:1}" /
  assert_not_equal "${route}" /

  unset HARMONY_AUTH_CONSOLE_SSO_CAS_CALLBACK_URL
  HARMONY_AUTH_CONSOLE_SSO_CAS_CALLBACK_ORIGIN=https://other.example.org/ HARMONY_AUTH_CONSOLE_TYPES=DATABASE \
    computes_smp::compute_sso_cas
  assert_equal "${emit_buffer[HARMONY_AUTH_CONSOLE_SSO_CAS_CALLBACK_URL]}" "https://other.example.org${route}"
}

@test "computes_smp::compute_sso_cas: keeps the callback when the operator set one" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  source components/smp/overlays/common/usr/lib/harmony-smp/lib/harmony-env-computes-smp
  env_emit_class=derived
  env_emit_origin=sso_cas
  env_class[HARMONY_AUTH_CONSOLE_SSO_CAS_CALLBACK_URL]=operator
  HARMONY_AUTH_CONSOLE_SSO_CAS_CALLBACK_URL=https://proxy.example.org/cas/callback

  HARMONY_AUTH_CONSOLE_SSO_CAS_CALLBACK_ORIGIN=https://smp.example.org computes_smp::compute_sso_cas

  assert_equal "${HARMONY_AUTH_CONSOLE_SSO_CAS_CALLBACK_URL}" https://proxy.example.org/cas/callback
  assert_equal "${env_class[HARMONY_AUTH_CONSOLE_SSO_CAS_CALLBACK_URL]}" operator
  assert_equal "${#emit_buffer[@]}" 0
}

@test "computes_smp::compute_sso_cas: composes the callback and drops its operator class when the callback is set empty" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  source components/smp/overlays/common/usr/lib/harmony-smp/lib/harmony-env-computes-smp
  env_emit_class=derived
  env_emit_origin=sso_cas
  env_class[HARMONY_AUTH_CONSOLE_SSO_CAS_CALLBACK_URL]=operator
  HARMONY_AUTH_CONSOLE_SSO_CAS_CALLBACK_URL=""

  HARMONY_AUTH_CONSOLE_SSO_CAS_CALLBACK_ORIGIN=https://smp.example.org computes_smp::compute_sso_cas

  callback="${emit_buffer[HARMONY_AUTH_CONSOLE_SSO_CAS_CALLBACK_URL]}"
  assert_equal "${callback:0:23}" https://smp.example.org
  assert_equal "${env_class[HARMONY_AUTH_CONSOLE_SSO_CAS_CALLBACK_URL]}" derived
}

@test "computes_smp::compute_sso_cas: emits nothing when no origin is set" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  source components/smp/overlays/common/usr/lib/harmony-smp/lib/harmony-env-computes-smp
  env_emit_class=derived
  env_emit_origin=sso_cas

  computes_smp::compute_sso_cas

  assert_equal "${#emit_buffer[@]}" 0
}

@test "computes_smp::compute_db_pool_wait: publishes the wait in milliseconds when it is a duration" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  source components/smp/overlays/common/usr/lib/harmony-smp/lib/harmony-env-computes-smp
  env_emit_class=derived
  env_emit_origin=db_pool_wait

  HARMONY_DB_POOL_CONNECTION_TIMEOUT=30s computes_smp::compute_db_pool_wait

  assert_equal "${emit_buffer[HARMONY_DB_POOL_CONNECTION_TIMEOUT_MS]}" 30000
}

@test "computes_smp::compute_db_pool_wait: passes the value unconverted when it is the unbounded one" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  source components/smp/overlays/common/usr/lib/harmony-smp/lib/harmony-env-computes-smp
  env_emit_class=derived
  env_emit_origin=db_pool_wait

  HARMONY_DB_POOL_CONNECTION_TIMEOUT=-1 computes_smp::compute_db_pool_wait

  assert_equal "${emit_buffer[HARMONY_DB_POOL_CONNECTION_TIMEOUT_MS]}" -1
}

@test "computes_smp::compute_db_pool_wait: refuses when the operator set the internal row" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  source components/smp/overlays/common/usr/lib/harmony-smp/lib/harmony-env-computes-smp
  stub_log
  env_class[HARMONY_DB_POOL_CONNECTION_TIMEOUT_MS]=operator

  HARMONY_DB_POOL_CONNECTION_TIMEOUT=30s HARMONY_DB_POOL_CONNECTION_TIMEOUT_MS=5000 run computes_smp::compute_db_pool_wait

  assert_failure
  assert_output --partial "HARMONY_DB_POOL_CONNECTION_TIMEOUT_MS is derived from HARMONY_DB_POOL_CONNECTION_TIMEOUT and cannot be set"
}

@test "computes_smp::validate_jwt_bundle_key_source: passes a complete bundle and any bundle when JWT is off" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  source components/smp/overlays/common/usr/lib/harmony-smp/lib/harmony-env-computes-smp

  HARMONY_AUTH_AUTOMATION_TYPES=JWT HARMONY_AUTH_AUTOMATION_JWT_JWKS_URI=https://idp.example.org/jwks \
    run computes_smp::validate_jwt_bundle_key_source
  assert_success

  HARMONY_AUTH_AUTOMATION_TYPES=JWT,CERTIFICATE HARMONY_AUTH_AUTOMATION_JWT_JWKS_URI=https://idp.example.org/jwks \
    HARMONY_AUTH_AUTOMATION_JWT_MTLS_CERT_BOUND_ENABLED=true run computes_smp::validate_jwt_bundle_key_source
  assert_success

  HARMONY_AUTH_AUTOMATION_TYPES=CERTIFICATE HARMONY_AUTH_AUTOMATION_JWT_JWKS_URI=https://idp.example.org/jwks \
    HARMONY_AUTH_AUTOMATION_JWT_ISSUER_LOCATION=https://idp.example.org run computes_smp::validate_jwt_bundle_key_source
  assert_success
}

@test "computes_smp::validate_jwt_bundle_key_source: refuses when the bundle has no key source, more than one, or a certificate binding the types lack" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  source components/smp/overlays/common/usr/lib/harmony-smp/lib/harmony-env-computes-smp
  stub_log

  HARMONY_AUTH_AUTOMATION_TYPES=JWT run computes_smp::validate_jwt_bundle_key_source
  assert_failure
  assert_output --partial "contains JWT but no verification key source is set"

  HARMONY_AUTH_AUTOMATION_TYPES=JWT HARMONY_AUTH_AUTOMATION_JWT_JWKS_URI=https://idp.example.org/jwks \
    HARMONY_AUTH_AUTOMATION_JWT_ISSUER_LOCATION=https://idp.example.org run computes_smp::validate_jwt_bundle_key_source
  assert_failure
  assert_output --partial "verification key source is not unique"

  HARMONY_AUTH_AUTOMATION_TYPES=JWT HARMONY_AUTH_AUTOMATION_JWT_JWKS_URI=https://idp.example.org/jwks \
    HARMONY_AUTH_AUTOMATION_JWT_MTLS_CERT_BOUND_ENABLED=true run computes_smp::validate_jwt_bundle_key_source
  assert_failure
  assert_output --partial "requires HARMONY_AUTH_AUTOMATION_TYPES to additionally contain CERTIFICATE"
}
