# Tests of harmony-common

These are the unit tests of the shell that harmony-common ships. They are written in
Bats, with bats-support, bats-assert and bats-file, and `./gradlew check` runs them.

## Coverage boundaries

The unit suite does not check the `_FILE` permission warning or its suppression for
platform-derived pointers. It also does not check a live lock owner whose node, boot
and PID namespace match the current process.

Recovery of an aged claim and of a claim left by a terminated owner is exercised by
the artifact suites. Those scenarios do not preserve the removed unit assertion of
zero polling iterations. The unit suite retains the checks for different or unknown
owner identities and for exclusion while a peer holds the lease.

## Where a test lives

One test file per shipped file, at the path of its subject. The tests of
`components/<tier>/overlays/<scope>/usr/lib/<directory>/<kind>/<name>` are
`tests/<tier>/<scope>/<kind>/<name>.bats`:

| Shipped file | Its tests |
|---|---|
| `components/shared/overlays/common/usr/lib/component/bin/harmony-env` | `tests/shared/common/bin/harmony-env.bats` |
| `components/ap/overlays/docker/usr/lib/harmony-ap/lib/harmony-entrypoint-hook` | `tests/ap/docker/lib/harmony-entrypoint-hook.bats` |

A function is tested in the file of the shipped file that defines it. A shipped file
with no test file has nothing this level can judge.

## Running them

    ./gradlew check
    ./gradlew testShell -Pharmony.exec.bash=/path/to/bash

`check` runs these tests, the unit tests of the build logic and shellcheck, and
`testShell` runs them alone. The tests are run through Gradle and no other way: it
starts Bats at the root of the repository and makes a function run through `run` stop
where it stops in the shipped code. They need bash 5 or later, which
`harmony.exec.bash` names where the first `bash` on `PATH` is older, and `openssl`
and a JDK's `keytool` on `PATH`.
The logger's JSON case additionally needs `jq`. If it is unavailable, Bats skips
only that case and reports the reason. Plain and structured logging still run.
A skipped case represents coverage not executed. Complete verification includes
the JSON case in an environment with `jq`, without requiring it on every host.
The tests run as an ordinary user, and those that rest on a file's mode fail under root.
The report is written to `build/reports/bats`.
