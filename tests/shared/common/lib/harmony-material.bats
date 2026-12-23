#!/usr/bin/env bats
# shellcheck disable=SC2030,SC2031 # bats runs each test in a process of its own
load ../../../test_helper.bash

stub_flock() {
  touch "${BATS_TEST_TMPDIR}/flock"
  chmod +x "${BATS_TEST_TMPDIR}/flock"
}

stub_material_lease_try() {
  # shellcheck disable=SC2329 # called by material::lock_acquire at each poll
  material::lease_try() {
    local holder
    if [[ -e "${BATS_TEST_TMPDIR}/lease.holder" ]]; then
      holder="$(< "${BATS_TEST_TMPDIR}/lease.holder")"
      if [[ "${holder}" != "${BASHPID}" ]]; then
        return 1
      fi
    fi
    printf '%s\n' "${BASHPID}" > "${BATS_TEST_TMPDIR}/lease.holder"
  }
}

stub_material_lease_close() {
  # shellcheck disable=SC2329 # called by material::lock_acquire and material::lock_release
  material::lease_close() {
    local held=free claim_state=gone holder
    if (( material_lock_held )); then
      held=held
    fi
    if [[ -e "${claim}" ]]; then
      claim_state=standing
    fi
    printf '%s %s\n' "${held}" "${claim_state}" >> "${BATS_TEST_TMPDIR}/closes"
    if [[ -e "${BATS_TEST_TMPDIR}/lease.holder" ]]; then
      holder="$(< "${BATS_TEST_TMPDIR}/lease.holder")"
      if [[ "${holder}" == "${BASHPID}" ]]; then
        rm "${BATS_TEST_TMPDIR}/lease.holder"
      fi
    fi
  }
}

stub_sleep() {
  polls=0
  # shellcheck disable=SC2329 # called by material::lock_acquire between polls
  sleep() {
    polls=$(( polls + 1 ))
    if (( polls == 2 )); then
      rm -r "${claim}"
      rm -f "${BATS_TEST_TMPDIR}/lease.holder"
    fi
  }
}

@test "material::lock_acquire: takes the claim and names this node as its owner when the claim is free" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-material
  stub_log
  stub_flock
  stub_material_lease_try
  stub_material_lease_close
  HARMONY_SECURITY_DIR="${BATS_TEST_TMPDIR}/security"
  HARMONY_NODE_ID="unit-node"
  mkdir "${HARMONY_SECURITY_DIR}"
  claim="$(material::lock_dir)"

  PATH="${BATS_TEST_TMPDIR}:${PATH}" material::lock_acquire

  assert_dir_exists "${claim}"
  read -r owner_node _ < "${claim}/owner"
  assert_equal "${owner_node}" unit-node
  material::lock_release
  assert_dir_not_exists "${claim}"
}

@test "material::lock_acquire: waits and then takes the claim when the holder releases" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-material
  stub_log
  stub_flock
  stub_material_lease_try
  stub_material_lease_close
  stub_sleep
  HARMONY_SECURITY_DIR="${BATS_TEST_TMPDIR}/security"
  HARMONY_NODE_ID="unit-node"
  mkdir "${HARMONY_SECURITY_DIR}"
  claim="$(material::lock_dir)"
  mkdir "${claim}"

  PATH="${BATS_TEST_TMPDIR}:${PATH}" material::lock_acquire

  assert_equal "${polls}" 2
}

@test "material::lock_acquire: names the holder on its first poll and reports the wait when it enters" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-material
  stub_log
  stub_flock
  stub_material_lease_try
  stub_material_lease_close
  stub_sleep
  HARMONY_SECURITY_DIR="${BATS_TEST_TMPDIR}/security"
  HARMONY_NODE_ID="unit-node"
  mkdir "${HARMONY_SECURITY_DIR}"
  claim="$(material::lock_dir)"
  mkdir "${claim}"
  printf 'peer 1 boot ns\n' > "${claim}/owner"

  PATH="${BATS_TEST_TMPDIR}:${PATH}" run material::lock_acquire

  assert_success
  assert_output --partial "Waiting for the generation lock held by 'peer'"
  assert_output --partial "acquired after waiting"
}

@test "material::lock_acquire: waits when the claim's owner identity differs or is unknown" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-material
  stub_log
  stub_flock
  stub_material_lease_try
  stub_material_lease_close
  # shellcheck disable=SC2329 # called by material::lock_acquire
  material::boot_id() {
    printf '%s' boot-unit
  }
  # shellcheck disable=SC2329 # called by material::lock_acquire
  material::pid_namespace() {
    printf '%s' 'pid:[unit]'
  }
  HARMONY_SECURITY_DIR="${BATS_TEST_TMPDIR}/security"
  HARMONY_NODE_ID="unit-node"
  mkdir "${HARMONY_SECURITY_DIR}"
  claim="$(material::lock_dir)"
  ( : ) &
  ended_pid=$!
  wait "${ended_pid}"

  mkdir "${claim}"
  printf 'unit-node %s other-boot pid:[unit]\n' "${ended_pid}" > "${claim}/owner"
  stub_sleep
  PATH="${BATS_TEST_TMPDIR}:${PATH}" material::lock_acquire
  assert_equal "${polls}" 2
  material::lock_release

  mkdir "${claim}"
  printf 'unit-node %s boot-unit pid:[other]\n' "${ended_pid}" > "${claim}/owner"
  stub_sleep
  PATH="${BATS_TEST_TMPDIR}:${PATH}" material::lock_acquire
  assert_equal "${polls}" 2
  material::lock_release

  mkdir "${claim}"
  printf 'other-node %s boot-unit pid:[unit]\n' "${ended_pid}" > "${claim}/owner"
  stub_sleep
  PATH="${BATS_TEST_TMPDIR}:${PATH}" material::lock_acquire
  assert_equal "${polls}" 2
  material::lock_release

  mkdir "${claim}"
  printf 'unit-node %s - -\n' "${ended_pid}" > "${claim}/owner"
  stub_sleep
  PATH="${BATS_TEST_TMPDIR}:${PATH}" material::lock_acquire
  assert_equal "${polls}" 2
  material::lock_release

  # shellcheck disable=SC2329 # called by material::lock_acquire
  material::boot_id() {
    printf '%s' -
  }
  # shellcheck disable=SC2329 # called by material::lock_acquire
  material::pid_namespace() {
    printf '%s' -
  }
  mkdir "${claim}"
  printf 'unit-node %s - -\n' "${ended_pid}" > "${claim}/owner"
  stub_sleep
  PATH="${BATS_TEST_TMPDIR}:${PATH}" material::lock_acquire
  assert_equal "${polls}" 2
  material::lock_release
}

@test "material::lock_acquire: waits for the lease holder even when the claim appears stale" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-material
  stub_log
  stub_flock
  stub_material_lease_try
  stub_material_lease_close
  stub_sleep
  HARMONY_SECURITY_DIR="${BATS_TEST_TMPDIR}/security"
  HARMONY_NODE_ID="unit-node"
  mkdir "${HARMONY_SECURITY_DIR}"
  claim="$(material::lock_dir)"
  PATH="${BATS_TEST_TMPDIR}:${PATH}" material::lock_acquire

  # The waiter is a subshell, so the lease's double sees another holder in it.
  # Its clock makes even the new claim look stale.
  (
    # shellcheck disable=SC2329 # called by material::lock_acquire
    material::mtime() {
      printf '%s' 946684800
    }
    PATH="${BATS_TEST_TMPDIR}:${PATH}" material::lock_acquire
    material::lock_release
    printf '%s\n' "${polls}" > "${BATS_TEST_TMPDIR}/waiter.polls"
  ) 2> "${BATS_TEST_TMPDIR}/waiter.log"

  assert_file_contains "${BATS_TEST_TMPDIR}/waiter.log" "Waiting for the generation lock held by 'unit-node'"
  assert_file_not_contains "${BATS_TEST_TMPDIR}/waiter.log" "taken over from a stale owner"
  waiter_polls="$(< "${BATS_TEST_TMPDIR}/waiter.polls")"
  assert_equal "${waiter_polls}" 2
  assert_file_contains "${BATS_TEST_TMPDIR}/waiter.log" "acquired after waiting"
  assert_dir_not_exists "${claim}"
}

@test "material::lock_acquire: refuses naming the lease and claims nothing when the lease cannot be opened" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-material
  stub_log
  stub_flock
  HARMONY_SECURITY_DIR="${BATS_TEST_TMPDIR}/security"
  HARMONY_NODE_ID="unit-node"
  mkdir "${HARMONY_SECURITY_DIR}"
  claim="$(material::lock_dir)"
  lease="$(material::lease_path)"
  mkdir "${lease}"

  PATH="${BATS_TEST_TMPDIR}:${PATH}" run material::lock_acquire

  assert_failure
  assert_output --partial "Cannot open the generation lease '${lease}'"
  assert_dir_not_exists "${claim}"
}

@test "material::lock_acquire: refuses naming the package and claims nothing when flock is not on PATH" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-material
  stub_log
  HARMONY_SECURITY_DIR="${BATS_TEST_TMPDIR}/security"
  HARMONY_NODE_ID="unit-node"
  mkdir "${HARMONY_SECURITY_DIR}"
  claim="$(material::lock_dir)"

  PATH="${BATS_TEST_TMPDIR}" run material::lock_acquire

  assert_failure
  assert_output --partial "flock (util-linux) is required"
  assert_dir_not_exists "${claim}"
}

@test "material::lock_acquire: refuses with the remediation when the deadline passes under a live claim" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-material
  stub_log
  stub_flock
  stub_material_lease_try
  stub_material_lease_close
  # shellcheck disable=SC2329 # called by material::lock_acquire between polls
  sleep() {
    :
  }
  HARMONY_SECURITY_DIR="${BATS_TEST_TMPDIR}/security"
  HARMONY_NODE_ID="unit-node"
  mkdir "${HARMONY_SECURITY_DIR}"
  claim="$(material::lock_dir)"
  mkdir "${claim}"
  printf 'peer\n' > "${claim}/owner"

  PATH="${BATS_TEST_TMPDIR}:${PATH}" run material::lock_acquire

  assert_failure
  assert_output --partial "Timed out after"
  assert_output --partial "rm -rf '${claim}'"
}

@test "material::lock_release: removes nothing and says nothing when this process holds no claim" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-material
  stub_log
  HARMONY_SECURITY_DIR="${BATS_TEST_TMPDIR}/security"
  mkdir "${HARMONY_SECURITY_DIR}"
  claim="$(material::lock_dir)"
  mkdir "${claim}"
  printf 'peer 1 boot ns\n' > "${claim}/owner"

  run material::lock_release
  assert_success
  assert_dir_exists "${claim}"

  unset HARMONY_SECURITY_DIR
  run material::lock_release
  assert_success
  assert_output ""
}

@test "material::lock_release: leaves the lease file in place and empty" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-material
  stub_log
  stub_flock
  stub_material_lease_try
  stub_material_lease_close
  HARMONY_SECURITY_DIR="${BATS_TEST_TMPDIR}/security"
  HARMONY_NODE_ID="unit-node"
  mkdir "${HARMONY_SECURITY_DIR}"
  claim="$(material::lock_dir)"
  lease="$(material::lease_path)"
  touch "${lease}"
  PATH="${BATS_TEST_TMPDIR}:${PATH}" material::lock_acquire

  material::lock_release

  assert_file_exists "${lease}"
  assert_file_empty "${lease}"
}

@test "material::lock_release: gives the lease back only when the claim is gone" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-material
  stub_log
  stub_flock
  stub_material_lease_try
  stub_material_lease_close
  HARMONY_SECURITY_DIR="${BATS_TEST_TMPDIR}/security"
  HARMONY_NODE_ID="unit-node"
  mkdir "${HARMONY_SECURITY_DIR}"
  claim="$(material::lock_dir)"
  PATH="${BATS_TEST_TMPDIR}:${PATH}" material::lock_acquire

  material::lock_release

  mapfile -t closes < "${BATS_TEST_TMPDIR}/closes"
  assert_equal "${#closes[@]}" 1
  assert_equal "${closes[0]}" "held gone"
}

@test "material::resolve_tls_cert_identity: derives the DN and a DNS entry when the endpoint is a name" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-material

  HARMONY_TLS_FQDN=ap.example.org material::resolve_tls_cert_identity

  assert_equal "${HARMONY_TLS_CERT_DN}" CN=ap.example.org
  assert_equal "${HARMONY_TLS_CERT_SAN}" DNS:ap.example.org
}

@test "material::resolve_tls_cert_identity: writes an IP entry when the endpoint is an IPv4 literal" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-material

  HARMONY_TLS_FQDN=10.1.2.3 material::resolve_tls_cert_identity

  assert_equal "${HARMONY_TLS_CERT_DN}" CN=10.1.2.3
  assert_equal "${HARMONY_TLS_CERT_SAN}" IP:10.1.2.3
}

@test "material::resolve_tls_cert_identity: writes an IP entry when the endpoint is an IPv6 literal" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-material

  HARMONY_TLS_FQDN=2001:db8::1 material::resolve_tls_cert_identity

  assert_equal "${HARMONY_TLS_CERT_SAN}" IP:2001:db8::1
}

@test "material::resolve_tls_cert_identity: leaves the DN and the SAN untouched when the operator set them" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-material
  HARMONY_TLS_CERT_DN="CN=chosen-tls,O=Operator"
  HARMONY_TLS_CERT_SAN="DNS:chosen.example.org,DNS:alias.example.org"

  HARMONY_TLS_FQDN=ap.example.org material::resolve_tls_cert_identity

  assert_equal "${HARMONY_TLS_CERT_DN}" "CN=chosen-tls,O=Operator"
  assert_equal "${HARMONY_TLS_CERT_SAN}" "DNS:chosen.example.org,DNS:alias.example.org"
}
