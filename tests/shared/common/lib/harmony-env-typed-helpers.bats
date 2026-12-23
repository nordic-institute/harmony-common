#!/usr/bin/env bats
# shellcheck extended-analysis=local # the full analysis is slow here
load ../../../test_helper.bash

@test "typed_helpers::normalize_byte_size: prints the byte count when the value is integer bytes or carries an IEC unit" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env

  run typed_helpers::normalize_byte_size 67108864
  assert_success
  assert_output 67108864

  run typed_helpers::normalize_byte_size 30MiB
  assert_success
  assert_output 31457280

  run typed_helpers::normalize_byte_size "30 MiB"
  assert_success
  assert_output 31457280

  run typed_helpers::normalize_byte_size "  008 KiB  "
  assert_success
  assert_output 8192

  run typed_helpers::normalize_byte_size "0030 MiB"
  assert_success
  assert_output 31457280

  run typed_helpers::normalize_byte_size 2GiB
  assert_success
  assert_output 2147483648

  run typed_helpers::normalize_byte_size 000
  assert_success
  assert_output 0

  run typed_helpers::normalize_byte_size ""
  assert_success
  refute_output

  run typed_helpers::normalize_byte_size 9223372036854775807
  assert_success
  assert_output 9223372036854775807

  run typed_helpers::normalize_byte_size 9007199254740991KiB
  assert_success
  assert_output 9223372036854774784

  run typed_helpers::normalize_byte_size 8796093022207MiB
  assert_success
  assert_output 9223372036853727232

  run typed_helpers::normalize_byte_size 8589934591GiB
  assert_success
  assert_output 9223372035781033984
}

@test "typed_helpers::normalize_byte_size: refuses naming the variable when the value is outside the grammar" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  stub_log

  run typed_helpers::normalize_byte_size 30mib HARMONY_T_SIZE
  assert_failure
  assert_output --partial "Invalid HARMONY_T_SIZE: '30mib' (expected integer bytes"

  run typed_helpers::normalize_byte_size "64 mb" HARMONY_T_SIZE
  assert_failure
  assert_output --partial "Invalid HARMONY_T_SIZE: '64 mb' (expected integer bytes"

  run typed_helpers::normalize_byte_size 64m HARMONY_T_SIZE
  assert_failure
  assert_output --partial "Invalid HARMONY_T_SIZE: '64m' (expected integer bytes"

  run typed_helpers::normalize_byte_size 30MB HARMONY_T_SIZE
  assert_failure
  assert_output --partial "Invalid HARMONY_T_SIZE: '30MB' (expected integer bytes"

  run typed_helpers::normalize_byte_size 2GB HARMONY_T_SIZE
  assert_failure
  assert_output --partial "Invalid HARMONY_T_SIZE: '2GB' (expected integer bytes"

  run typed_helpers::normalize_byte_size 1TB HARMONY_T_SIZE
  assert_failure
  assert_output --partial "Invalid HARMONY_T_SIZE: '1TB' (expected integer bytes"

  run typed_helpers::normalize_byte_size 1.5GiB HARMONY_T_SIZE
  assert_failure
  assert_output --partial "Invalid HARMONY_T_SIZE: '1.5GiB' (expected integer bytes"

  run typed_helpers::normalize_byte_size "30  MiB" HARMONY_T_SIZE
  assert_failure
  assert_output --partial "Invalid HARMONY_T_SIZE: '30  MiB' (expected integer bytes"

  run typed_helpers::normalize_byte_size "30 000" HARMONY_T_SIZE
  assert_failure
  assert_output --partial "Invalid HARMONY_T_SIZE: '30 000' (expected integer bytes"

  run typed_helpers::normalize_byte_size 12xz HARMONY_T_SIZE
  assert_failure
  assert_output --partial "Invalid HARMONY_T_SIZE: '12xz' (expected integer bytes"

  run typed_helpers::normalize_byte_size -1MiB HARMONY_T_SIZE
  assert_failure
  assert_output --partial "Invalid HARMONY_T_SIZE: '-1MiB' (expected integer bytes"

  run typed_helpers::normalize_byte_size +1MiB HARMONY_T_SIZE
  assert_failure
  assert_output --partial "Invalid HARMONY_T_SIZE: '+1MiB' (expected integer bytes"
}

@test "typed_helpers::normalize_byte_size: refuses a count above the supported size when the product would overflow" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  stub_log

  run typed_helpers::normalize_byte_size 9223372036854775808 HARMONY_T_SIZE
  assert_failure
  assert_output --partial "Invalid HARMONY_T_SIZE: '9223372036854775808' exceeds the supported byte size"

  run typed_helpers::normalize_byte_size 9007199254740992KiB HARMONY_T_SIZE
  assert_failure
  assert_output --partial "Invalid HARMONY_T_SIZE: '9007199254740992KiB' exceeds the supported byte size"

  run typed_helpers::normalize_byte_size 8796093022208MiB HARMONY_T_SIZE
  assert_failure
  assert_output --partial "Invalid HARMONY_T_SIZE: '8796093022208MiB' exceeds the supported byte size"

  run typed_helpers::normalize_byte_size 8589934592GiB HARMONY_T_SIZE
  assert_failure
  assert_output --partial "Invalid HARMONY_T_SIZE: '8589934592GiB' exceeds the supported byte size"
}

@test "typed_helpers::normalize_enum_case: folds the value to the requested case" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env

  run typed_helpers::normalize_enum_case Mysql lower
  assert_success
  assert_output mysql

  run typed_helpers::normalize_enum_case MYSQL lower
  assert_success
  assert_output mysql

  run typed_helpers::normalize_enum_case pkcs12 upper
  assert_success
  assert_output PKCS12

  run typed_helpers::normalize_enum_case mIxEd upper
  assert_success
  assert_output MIXED

  run typed_helpers::normalize_enum_case low
  assert_success
  assert_output LOW

  run typed_helpers::normalize_enum_case "" upper
  assert_success
  refute_output
}

@test "typed_helpers::normalize_enum_case: refuses when the target case is neither upper nor lower" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  stub_log

  run typed_helpers::normalize_enum_case x sideways

  assert_failure
  assert_output --partial "invalid target_case 'sideways'"
}

@test "typed_helpers::normalize_path: collapses repeated slashes and drops a trailing one when the path is not the root" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env

  run typed_helpers::normalize_path /data/
  assert_success
  assert_output /data

  run typed_helpers::normalize_path /etc//harmony
  assert_success
  assert_output /etc/harmony

  run typed_helpers::normalize_path /etc/harmony-ap//logback.xml
  assert_success
  assert_output /etc/harmony-ap/logback.xml

  run typed_helpers::normalize_path /usr/local/lib/harmony-ap/
  assert_success
  assert_output /usr/local/lib/harmony-ap

  run typed_helpers::normalize_path /a///b
  assert_success
  assert_output /a/b

  run typed_helpers::normalize_path ///
  assert_success
  assert_output /

  run typed_helpers::normalize_path /
  assert_success
  assert_output /
}
