#!/usr/bin/env bats
load ../../../test_helper.bash

@test "boot_hook::apply: leaves the data directory alone and declares nothing derived when the operator set it" {
  source components/shared/overlays/common/usr/lib/component/lib/harmony-common
  source components/ap/overlays/docker/usr/lib/harmony-ap/lib/harmony-entrypoint-hook
  stub_log
  entrypoint_pre_resolve_derived=()

  HARMONY_DATA_DIR=/data
  boot_hook::apply
  assert_equal "${HARMONY_DATA_DIR}" /data
  assert_equal "${#entrypoint_pre_resolve_derived[@]}" 0

  HARMONY_DATA_DIR=""
  boot_hook::apply
  assert_equal "${HARMONY_DATA_DIR-unset}" ""
  assert_equal "${#entrypoint_pre_resolve_derived[@]}" 0
}
