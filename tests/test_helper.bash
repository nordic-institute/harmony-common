set -uo pipefail

bats_require_minimum_version 1.14.0

bats_load_library bats-support
bats_load_library bats-assert
bats_load_library bats-file

stub_log() {
  # shellcheck disable=SC2329 # called by common::die
  common::log() {
    printf '%s: %s\n' "$1" "$2" >&2
  }
}
