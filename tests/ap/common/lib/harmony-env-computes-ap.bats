#!/usr/bin/env bats
# shellcheck extended-analysis=local # the full analysis is slow here
# shellcheck disable=SC2030,SC2031 # bats runs each test in a process of its own
load ../../../test_helper.bash

fill_main_datasource() {
  HARMONY_DB_TYPE=mysql
  HARMONY_DB_HOST=db
  HARMONY_DB_PORT=3306
  HARMONY_DB_SCHEMA=harmony_ap
  HARMONY_DB_USER=harmony
  HARMONY_DB_PASSWORD=ap-secret
  HARMONY_DB_TLS_MODE=verify-full
  HARMONY_DB_URL=jdbc:mysql://db:3306/harmony_ap
  HARMONY_DB_DRIVER="$(database::driver_from_url "${HARMONY_DB_URL}")"
  HARMONY_DB_DIALECT="$(database::dialect_from_driver "${HARMONY_DB_DRIVER}")"
}

@test "computes_ap::compute_broker_url: keeps an explicit URL's text and emits no URL" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  source components/ap/overlays/common/usr/lib/harmony-ap/lib/harmony-env-computes-ap
  env_emit_class=derived
  env_emit_origin=broker_url

  HARMONY_BROKER_URL="failover:(ssl://broker1.example.local:61617,ssl://broker2.example.local:61617)?randomize=false&jms.prefetchPolicy.all=100" \
    HARMONY_BROKER_TLS_MODE=verify-full computes_ap::compute_broker_url
  HARMONY_BROKER_URL="failover:ssl://a:61617,ssl://b:61617" HARMONY_BROKER_TLS_MODE=verify-ca computes_ap::compute_broker_url
  HARMONY_BROKER_URL="nio+ssl://a:61617" HARMONY_BROKER_TLS_MODE=verify-full computes_ap::compute_broker_url
  HARMONY_BROKER_URL="ssl://a:61617?verifyHostName=true" HARMONY_BROKER_TLS_MODE=verify-full computes_ap::compute_broker_url
  HARMONY_BROKER_URL="ssl://a:61617?VerifyHostName=TRUE" HARMONY_BROKER_TLS_MODE=verify-full computes_ap::compute_broker_url
  HARMONY_BROKER_URL="failover:(ssl://a:61617)?nested.verifyHostName=true" HARMONY_BROKER_TLS_MODE=verify-full computes_ap::compute_broker_url
  HARMONY_BROKER_URL="ssl://a:61617?verifyHostName=%74rue" HARMONY_BROKER_TLS_MODE=verify-full computes_ap::compute_broker_url
  HARMONY_BROKER_URL="failover:(ssl://a:61617)?priorityURIs=ssl%3A%2F%2Fc%3A61617" HARMONY_BROKER_TLS_MODE=verify-full computes_ap::compute_broker_url
  HARMONY_BROKER_URL="failover:(ssl://a:61617)?nested.verifyHostName=false&x?randomize=false" HARMONY_BROKER_TLS_MODE=verify-full computes_ap::compute_broker_url
  HARMONY_BROKER_URL="failover:(ssl://a:61617)?priorityURIs=ssl://c:61617" HARMONY_BROKER_TLS_MODE=verify-full computes_ap::compute_broker_url
  HARMONY_BROKER_URL="ssl://a:61617?jms.prefetchPolicy.all=100" HARMONY_BROKER_TLS_MODE=verify-full computes_ap::compute_broker_url
  HARMONY_BROKER_URL="failover:(ssl://a:61617)?updateURIsSupported=true&reconnectSupported=false" HARMONY_BROKER_TLS_MODE=verify-full computes_ap::compute_broker_url
  HARMONY_BROKER_URL="vm://localhost?create=false" HARMONY_BROKER_TLS_MODE=disabled computes_ap::compute_broker_url
  HARMONY_BROKER_URL="tcp://localhost:61616" HARMONY_BROKER_TLS_MODE=disabled computes_ap::compute_broker_url
  HARMONY_BROKER_URL="failover:(tcp://a:61616)?jms.prefetchPolicy.all=100" HARMONY_BROKER_TLS_MODE=disabled computes_ap::compute_broker_url
  HARMONY_BROKER_URL="ssl://a:61617?verifyHostName=false&verifyHostName=true" HARMONY_BROKER_TLS_MODE=verify-full computes_ap::compute_broker_url
  HARMONY_BROKER_URL="ssl://a:61617?verifyHostName=true&verifyHostName=false" HARMONY_BROKER_TLS_MODE=verify-full computes_ap::compute_broker_url
  HARMONY_BROKER_URL="failover:(ssl://a:61617)?nested.verifyHostName=false&nested.verifyHostName=true" HARMONY_BROKER_TLS_MODE=verify-full computes_ap::compute_broker_url
  HARMONY_BROKER_URL="ssl://a:61617?verifyHostName=false&%2576erifyHostName=true" HARMONY_BROKER_TLS_MODE=verify-full computes_ap::compute_broker_url
  HARMONY_BROKER_URL="ssl://a:61617?verifyHostName=false&x%3FwireFormat.maxInactivityDuration=0" HARMONY_BROKER_TLS_MODE=verify-full computes_ap::compute_broker_url
  HARMONY_BROKER_URL="failover:(ssl://a:61617)?priorityURIs=tcp://c:61616&x=%41" HARMONY_BROKER_TLS_MODE=verify-full computes_ap::compute_broker_url
  HARMONY_BROKER_URL="failover:(ssl://a:61617)?priorityURIs=tcp://c:61616&priorityURIs=ssl://c:61617" HARMONY_BROKER_TLS_MODE=verify-full computes_ap::compute_broker_url
  HARMONY_BROKER_URL="failover:(ssl://a:61617?jms.trustStore=/tmp/x)" HARMONY_BROKER_TLS_MODE=verify-full computes_ap::compute_broker_url

  assert_equal "${#emit_buffer[@]}" 0
}

@test "computes_ap::compute_broker_url: composes the failover URL from the hosts when the mode is each of the three" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  source components/ap/overlays/common/usr/lib/harmony-ap/lib/harmony-env-computes-ap
  env_emit_class=derived
  env_emit_origin=broker_url

  HARMONY_BROKER_HOST=a HARMONY_BROKER_PORT=61617 HARMONY_BROKER_TLS_MODE=disabled computes_ap::compute_broker_url
  assert_equal "${emit_buffer[HARMONY_BROKER_URL]}" "failover:(tcp://a:61617)?randomize=false"

  unset HARMONY_BROKER_URL
  HARMONY_BROKER_HOST="a, b ," HARMONY_BROKER_PORT=61617 HARMONY_BROKER_TLS_MODE=disabled computes_ap::compute_broker_url
  assert_equal "${emit_buffer[HARMONY_BROKER_URL]}" "failover:(tcp://a:61617,tcp://b:61617)?randomize=false"

  unset HARMONY_BROKER_URL
  HARMONY_BROKER_HOST="a, b ," HARMONY_BROKER_PORT=61617 HARMONY_BROKER_TLS_MODE=verify-ca computes_ap::compute_broker_url
  assert_equal "${emit_buffer[HARMONY_BROKER_URL]}" "failover:(ssl://a:61617,ssl://b:61617)?randomize=false&nested.verifyHostName=false"

  unset HARMONY_BROKER_URL
  HARMONY_BROKER_HOST="a, b ," HARMONY_BROKER_PORT=61617 HARMONY_BROKER_TLS_MODE=verify-full computes_ap::compute_broker_url
  assert_equal "${emit_buffer[HARMONY_BROKER_URL]}" "failover:(ssl://a:61617,ssl://b:61617)?randomize=false&nested.verifyHostName=true"
}

@test "computes_ap::compute_broker_url: publishes the VM URL of the broker's name when the broker is embedded" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  source components/ap/overlays/common/usr/lib/harmony-ap/lib/harmony-env-computes-ap
  env_emit_class=derived
  env_emit_origin=broker_url

  HARMONY_BROKER_HOST=localhost HARMONY_BROKER_NAME=t-broker HARMONY_BROKER_TLS_MODE=disabled computes_ap::compute_broker_url

  assert_equal "${emit_buffer[HARMONY_BROKER_URL]}" "vm://t-broker?create=false"
}

@test "computes_ap::compute_broker_url: defaults the mode to disabled for the embedded broker and to verify-full for any other when none is set" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  source components/ap/overlays/common/usr/lib/harmony-ap/lib/harmony-env-computes-ap
  stub_log
  env_emit_class=derived
  env_emit_origin=broker_url

  HARMONY_BROKER_HOST=localhost HARMONY_BROKER_NAME=t-broker computes_ap::compute_broker_url
  assert_equal "${emit_buffer[HARMONY_BROKER_TLS_MODE]}" disabled
  assert_equal "${env_class[HARMONY_BROKER_TLS_MODE]}" default

  unset HARMONY_BROKER_TLS_MODE HARMONY_BROKER_URL "env_class[HARMONY_BROKER_TLS_MODE]"
  HARMONY_BROKER_URL="vm://localhost?create=false" computes_ap::compute_broker_url
  assert_equal "${emit_buffer[HARMONY_BROKER_TLS_MODE]}" disabled
  assert_equal "${env_class[HARMONY_BROKER_TLS_MODE]}" default

  unset HARMONY_BROKER_TLS_MODE "env_class[HARMONY_BROKER_TLS_MODE]"
  HARMONY_BROKER_HOST=broker.example.org HARMONY_BROKER_PORT=61617 computes_ap::compute_broker_url
  assert_equal "${emit_buffer[HARMONY_BROKER_TLS_MODE]}" verify-full
  assert_equal "${env_class[HARMONY_BROKER_TLS_MODE]}" default
}

@test "computes_ap::compute_broker_url: refuses when the mode is one it does not know" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  source components/ap/overlays/common/usr/lib/harmony-ap/lib/harmony-env-computes-ap
  stub_log

  HARMONY_BROKER_HOST=a HARMONY_BROKER_PORT=61617 HARMONY_BROKER_TLS_MODE=bogus run computes_ap::compute_broker_url

  assert_failure
  assert_output --partial "Unsupported message broker TLS mode: 'bogus'"
}

@test "computes_ap::compute_broker_url: refuses when a TLS mode is set beside the embedded broker" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  source components/ap/overlays/common/usr/lib/harmony-ap/lib/harmony-env-computes-ap
  stub_log

  HARMONY_BROKER_HOST=localhost HARMONY_BROKER_TLS_MODE=verify-full run computes_ap::compute_broker_url

  assert_failure
  assert_output --partial "HARMONY_BROKER_TLS_MODE='verify-full' has no subject with the embedded broker"
}

@test "computes_ap::compute_broker_jmx_url: keeps an explicit URL when the mode is explicit" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  source components/ap/overlays/common/usr/lib/harmony-ap/lib/harmony-env-computes-ap
  env_emit_class=derived
  env_emit_origin=broker_jmx_url

  HARMONY_BROKER_JMX_URL="service:jmx:rmi:///jndi/rmi://agent.example.org:1099/jmxrmi" \
    HARMONY_BROKER_JMX_TLS_MODE=verify-full HARMONY_BROKER_HOST=localhost computes_ap::compute_broker_jmx_url

  assert_equal "${#emit_buffer[@]}" 0
}

@test "computes_ap::compute_broker_jmx_url: composes one service URL per host and defaults the mode by the topology when no URL is set" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  source components/ap/overlays/common/usr/lib/harmony-ap/lib/harmony-env-computes-ap
  env_emit_class=derived
  env_emit_origin=broker_jmx_url

  HARMONY_BROKER_HOST=localhost HARMONY_BROKER_JMX_PORT=1099 computes_ap::compute_broker_jmx_url
  assert_equal "${emit_buffer[HARMONY_BROKER_JMX_URL]}" "service:jmx:rmi:///jndi/rmi://localhost:1099/jmxrmi"
  assert_equal "${emit_buffer[HARMONY_BROKER_JMX_TLS_MODE]}" disabled

  unset HARMONY_BROKER_JMX_URL HARMONY_BROKER_JMX_TLS_MODE
  HARMONY_BROKER_HOST="a,b" HARMONY_BROKER_JMX_PORT=1099 computes_ap::compute_broker_jmx_url
  assert_equal "${emit_buffer[HARMONY_BROKER_JMX_URL]}" "service:jmx:rmi:///jndi/rmi://a:1099/jmxrmi,service:jmx:rmi:///jndi/rmi://b:1099/jmxrmi"
  assert_equal "${emit_buffer[HARMONY_BROKER_JMX_TLS_MODE]}" verify-full

  unset HARMONY_BROKER_JMX_URL HARMONY_BROKER_JMX_TLS_MODE "emit_buffer[HARMONY_BROKER_JMX_TLS_MODE]"
  HARMONY_BROKER_JMX_TLS_MODE=mutual HARMONY_BROKER_HOST=a HARMONY_BROKER_JMX_PORT=1099 computes_ap::compute_broker_jmx_url
  assert_equal "${emit_buffer[HARMONY_BROKER_JMX_URL]}" "service:jmx:rmi:///jndi/rmi://a:1099/jmxrmi"
  assert_equal "${emit_buffer[HARMONY_BROKER_JMX_TLS_MODE]-absent}" absent
}

@test "computes_ap::compute_broker_jmx_url: refuses when an explicit URL comes without an explicit mode" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  source components/ap/overlays/common/usr/lib/harmony-ap/lib/harmony-env-computes-ap
  stub_log

  HARMONY_BROKER_JMX_URL="service:jmx:rmi:///jndi/rmi://agent.example.org:1099/jmxrmi" run computes_ap::compute_broker_jmx_url
  assert_failure
  assert_output --partial "HARMONY_BROKER_JMX_URL is set: set HARMONY_BROKER_JMX_TLS_MODE explicitly"

  HARMONY_BROKER_JMX_URL="service:jmx:rmi:///jndi/rmi://agent.example.org:1099/jmxrmi" HARMONY_BROKER_JMX_TLS_MODE="" \
    run computes_ap::compute_broker_jmx_url
  assert_failure
  assert_output --partial "HARMONY_BROKER_JMX_URL is set: set HARMONY_BROKER_JMX_TLS_MODE explicitly"
}

@test "computes_ap::compute_broker_jmx_url: refuses when a TLS mode is set on the embedded broker's connector" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  source components/ap/overlays/common/usr/lib/harmony-ap/lib/harmony-env-computes-ap
  stub_log

  HARMONY_BROKER_HOST=localhost HARMONY_BROKER_JMX_TLS_MODE=verify-full run computes_ap::compute_broker_jmx_url

  assert_failure
  assert_output --partial "HARMONY_BROKER_JMX_TLS_MODE='verify-full' has no subject with the embedded broker"
}

@test "computes_ap::compute_broker_embedded_config: empties a declared configuration path and says so when the broker is external" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  source components/ap/overlays/common/usr/lib/harmony-ap/lib/harmony-env-computes-ap
  stub_log
  env_emit_class=derived
  env_emit_origin=broker_embedded_config

  env_class[HARMONY_BROKER_CONFIG_PATH]=operator
  HARMONY_BROKER_CONFIG_PATH=/etc/harmony-ap/activemq.xml
  HARMONY_BROKER_HOST=broker.example.org computes_ap::compute_broker_embedded_config 2> "${BATS_TEST_TMPDIR}/log"
  assert_equal "${emit_buffer[HARMONY_BROKER_CONFIG_PATH]-absent}" ""
  assert_equal "${env_class[HARMONY_BROKER_CONFIG_PATH]}" derived
  assert_file_contains "${BATS_TEST_TMPDIR}/log" "HARMONY_BROKER_CONFIG_PATH is ignored: the message broker is external"

  env_class[HARMONY_BROKER_CONFIG_PATH]=legacy
  env_origin[HARMONY_BROKER_CONFIG_PATH]=T_OLD_CONFIG_PATH
  HARMONY_BROKER_CONFIG_PATH=/etc/harmony-ap/activemq.xml
  HARMONY_BROKER_HOST=broker.example.org computes_ap::compute_broker_embedded_config 2> "${BATS_TEST_TMPDIR}/log"
  assert_equal "${emit_buffer[HARMONY_BROKER_CONFIG_PATH]-absent}" ""
  assert_equal "${env_class[HARMONY_BROKER_CONFIG_PATH]}" derived
  assert_file_contains "${BATS_TEST_TMPDIR}/log" "T_OLD_CONFIG_PATH is ignored: the message broker is external"
}

@test "computes_ap::compute_broker_embedded_config: defaults the path under the configuration directory and follows a payload when the broker is embedded" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  source components/ap/overlays/common/usr/lib/harmony-ap/lib/harmony-env-computes-ap
  env_emit_class=derived
  env_emit_origin=broker_embedded_config

  HARMONY_BROKER_HOST=localhost HARMONY_CONFIG_DIR=/etc/t-config computes_ap::compute_broker_embedded_config
  assert_equal "${emit_buffer[HARMONY_BROKER_CONFIG_PATH]}" /etc/t-config/activemq.xml

  unset HARMONY_BROKER_CONFIG_PATH
  HARMONY_BROKER_HOST=localhost HARMONY_CONFIG_DIR=/etc/t-config HARMONY_BROKER_CONFIG_B64=cGF5bG9hZA== \
    HARMONY_RUNTIME_DIR=/run/t computes_ap::compute_broker_embedded_config
  assert_equal "${emit_buffer[HARMONY_BROKER_CONFIG_PATH]}" /run/t/activemq.xml
}

@test "computes_ap::compute_broker_embedded_config: defaults JMX authentication from whether JMX is enabled when the operator set none" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  source components/ap/overlays/common/usr/lib/harmony-ap/lib/harmony-env-computes-ap
  env_emit_class=derived
  env_emit_origin=broker_embedded_config

  env_class[HARMONY_BROKER_JMX_AUTH_ENABLED]=operator
  HARMONY_BROKER_JMX_AUTH_ENABLED=false
  HARMONY_BROKER_HOST=localhost HARMONY_CONFIG_DIR=/etc/t-config HARMONY_BROKER_JMX_ENABLED=true \
    computes_ap::compute_broker_embedded_config
  assert_equal "${HARMONY_BROKER_JMX_AUTH_ENABLED}" false
  assert_equal "${emit_buffer[HARMONY_BROKER_JMX_AUTH_ENABLED]-absent}" absent

  unset HARMONY_BROKER_JMX_AUTH_ENABLED "env_class[HARMONY_BROKER_JMX_AUTH_ENABLED]"
  HARMONY_BROKER_HOST=localhost HARMONY_CONFIG_DIR=/etc/t-config HARMONY_BROKER_JMX_ENABLED=true \
    computes_ap::compute_broker_embedded_config
  assert_equal "${emit_buffer[HARMONY_BROKER_JMX_AUTH_ENABLED]}" true
  assert_equal "${env_class[HARMONY_BROKER_JMX_AUTH_ENABLED]}" default

  unset HARMONY_BROKER_JMX_AUTH_ENABLED
  HARMONY_BROKER_HOST=localhost HARMONY_CONFIG_DIR=/etc/t-config HARMONY_BROKER_JMX_ENABLED=false \
    computes_ap::compute_broker_embedded_config
  assert_equal "${emit_buffer[HARMONY_BROKER_JMX_AUTH_ENABLED]}" false
}

@test "computes_ap::compute_broker_embedded_config: refuses in either topology when a configuration path sits beside its payload" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  source components/ap/overlays/common/usr/lib/harmony-ap/lib/harmony-env-computes-ap
  stub_log
  env_class[HARMONY_BROKER_CONFIG_PATH]=operator

  HARMONY_BROKER_HOST=localhost HARMONY_BROKER_CONFIG_PATH=/etc/t-config/activemq.xml \
    HARMONY_BROKER_CONFIG_B64=cGF5bG9hZA== run computes_ap::compute_broker_embedded_config
  assert_failure
  assert_output --partial "HARMONY_BROKER_CONFIG_PATH and HARMONY_BROKER_CONFIG_B64 are both set"

  HARMONY_BROKER_HOST=broker.example.org HARMONY_BROKER_CONFIG_PATH=/etc/t-config/activemq.xml \
    HARMONY_BROKER_CONFIG_B64=cGF5bG9hZA== run computes_ap::compute_broker_embedded_config
  assert_failure
  assert_output --partial "HARMONY_BROKER_CONFIG_PATH and HARMONY_BROKER_CONFIG_B64 are both set"
}

@test "computes_ap::compute_broker_embedded_config: refuses when JMX authentication is asked beside an external broker" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  source components/ap/overlays/common/usr/lib/harmony-ap/lib/harmony-env-computes-ap
  stub_log

  HARMONY_BROKER_HOST=broker.example.org HARMONY_BROKER_JMX_AUTH_ENABLED=true run computes_ap::compute_broker_embedded_config

  assert_failure
  assert_output --partial "HARMONY_BROKER_JMX_AUTH_ENABLED=true has no subject with an external broker"
}

@test "computes_ap::compute_broker_embedded_config: refuses when the configuration path is set empty beside the embedded broker" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  source components/ap/overlays/common/usr/lib/harmony-ap/lib/harmony-env-computes-ap
  stub_log

  HARMONY_BROKER_HOST=localhost HARMONY_BROKER_CONFIG_PATH="" run computes_ap::compute_broker_embedded_config

  assert_failure
  assert_output --partial "HARMONY_BROKER_CONFIG_PATH is set but empty"
}

@test "computes_ap::compute_cluster_work_dirs: appends the node id to both work directories when the cluster is enabled" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  source components/ap/overlays/common/usr/lib/harmony-ap/lib/harmony-env-computes-ap
  env_emit_class=derived
  env_emit_origin=cluster_work_dirs

  HARMONY_CLUSTER_ENABLED=false HARMONY_NODE_ID=node-a HARMONY_SERVER_WORK_DIR=/var/lib/t/server \
    HARMONY_BROKER_WORK_DIR=/var/lib/t/broker computes_ap::compute_cluster_work_dirs
  assert_equal "${#emit_buffer[@]}" 0

  HARMONY_CLUSTER_ENABLED=true HARMONY_NODE_ID=node-a HARMONY_SERVER_WORK_DIR=/var/lib/t/server \
    HARMONY_BROKER_WORK_DIR=/var/lib/t/broker computes_ap::compute_cluster_work_dirs
  assert_equal "${emit_buffer[HARMONY_SERVER_WORK_DIR]}" /var/lib/t/server/node-a
  assert_equal "${emit_buffer[HARMONY_BROKER_WORK_DIR]}" /var/lib/t/broker/node-a
}

@test "computes_ap::compute_scheduler_db: emits nothing when no scheduler row is set" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  source components/ap/overlays/common/usr/lib/harmony-ap/lib/harmony-env-computes-ap
  env_emit_class=derived
  env_emit_origin=scheduler_db
  fill_main_datasource

  computes_ap::compute_scheduler_db

  assert_equal "${#emit_buffer[@]}" 0
}

@test "computes_ap::compute_scheduler_db: emits only the rows that differ from the main datasource when the scheduler is pinned" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  source components/ap/overlays/common/usr/lib/harmony-ap/lib/harmony-env-computes-ap
  env_emit_class=derived
  env_emit_origin=scheduler_db
  fill_main_datasource
  expected_url="$(database::build_url mysql db 3306 quartz verify-full "")"

  HARMONY_SCHEDULER_DB_SCHEMA=quartz computes_ap::compute_scheduler_db

  assert_equal "${emit_buffer[HARMONY_SCHEDULER_DB_SCHEMA]}" quartz
  assert_equal "${emit_buffer[HARMONY_SCHEDULER_DB_URL]}" "${expected_url}"
  assert_equal "${emit_buffer[HARMONY_SCHEDULER_DB_TYPE]-absent}" absent
  assert_equal "${emit_buffer[HARMONY_SCHEDULER_DB_HOST]-absent}" absent
  assert_equal "${emit_buffer[HARMONY_SCHEDULER_DB_PORT]-absent}" absent
  assert_equal "${emit_buffer[HARMONY_SCHEDULER_DB_USER]-absent}" absent
  assert_equal "${emit_buffer[HARMONY_SCHEDULER_DB_DRIVER]-absent}" absent
  assert_equal "${emit_buffer[HARMONY_SCHEDULER_DB_DIALECT]-absent}" absent
  assert_equal "${emit_buffer[HARMONY_SCHEDULER_DB_PASSWORD]-absent}" absent
}

@test "computes_ap::compute_scheduler_db: takes the tuple and the driver from the URL when the scheduler has a URL of its own" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  source components/ap/overlays/common/usr/lib/harmony-ap/lib/harmony-env-computes-ap
  env_emit_class=derived
  env_emit_origin=scheduler_db
  fill_main_datasource
  scheduler_url=jdbc:mariadb://quartz-db:3307/quartz
  expected_driver="$(database::driver_from_url "${scheduler_url}")"

  HARMONY_SCHEDULER_DB_URL="${scheduler_url}" HARMONY_SCHEDULER_DB_PASSWORD=quartz-secret computes_ap::compute_scheduler_db

  assert_equal "${emit_buffer[HARMONY_SCHEDULER_DB_TYPE]}" mariadb
  assert_equal "${emit_buffer[HARMONY_SCHEDULER_DB_HOST]}" quartz-db
  assert_equal "${emit_buffer[HARMONY_SCHEDULER_DB_PORT]}" 3307
  assert_equal "${emit_buffer[HARMONY_SCHEDULER_DB_SCHEMA]}" quartz
  assert_equal "${emit_buffer[HARMONY_SCHEDULER_DB_DRIVER]}" "${expected_driver}"
}

@test "computes_ap::compute_scheduler_db: takes the main mode and the file the main datasource reads when it sets neither a host nor a URL" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  source components/ap/overlays/common/usr/lib/harmony-ap/lib/harmony-env-computes-ap
  env_emit_class=derived
  env_emit_origin=scheduler_db
  fill_main_datasource
  HARMONY_DB_TLS_CA_PATH=/etc/harmony-ap/db-ca.pem

  HARMONY_SCHEDULER_DB_SCHEMA=quartz computes_ap::compute_scheduler_db
  assert_equal "${HARMONY_SCHEDULER_DB_TLS_MODE-unset}" unset
  assert_equal "${emit_buffer[HARMONY_SCHEDULER_DB_TLS_MODE]-absent}" absent
  assert_equal "${HARMONY_SCHEDULER_DB_TLS_CA_PATH-unset}" unset
  assert_equal "${emit_buffer[HARMONY_SCHEDULER_DB_TLS_CA_PATH]-absent}" absent
  expected_url="$(database::build_url mysql db 3306 quartz verify-full /etc/harmony-ap/db-ca.pem)"
  assert_equal "${emit_buffer[HARMONY_SCHEDULER_DB_URL]}" "${expected_url}"

  unset "${!HARMONY_SCHEDULER_@}"
  emit_buffer=()
  env_class=()
  main_payload_file="$(database::tls_ca_payload_path main /run/harmony-ap)"
  HARMONY_DB_TLS_CA_B64=cGF5bG9hZA== HARMONY_RUNTIME_DIR=/run/harmony-ap HARMONY_SCHEDULER_DB_SCHEMA=quartz \
    computes_ap::compute_scheduler_db
  assert_equal "${HARMONY_SCHEDULER_DB_TLS_CA_PATH-unset}" unset
  assert_equal "${emit_buffer[HARMONY_SCHEDULER_DB_TLS_CA_PATH]-absent}" absent
  expected_url="$(database::build_url mysql db 3306 quartz verify-full "${main_payload_file}")"
  assert_equal "${emit_buffer[HARMONY_SCHEDULER_DB_URL]}" "${expected_url}"

  unset "${!HARMONY_SCHEDULER_@}"
  emit_buffer=()
  env_class=()
  HARMONY_SCHEDULER_DB_TLS_MODE=verify-ca computes_ap::compute_scheduler_db
  assert_equal "${emit_buffer[HARMONY_SCHEDULER_DB_TLS_MODE]}" verify-ca
  assert_equal "${HARMONY_SCHEDULER_DB_TLS_CA_PATH-unset}" unset
  assert_equal "${emit_buffer[HARMONY_SCHEDULER_DB_TLS_CA_PATH]-absent}" absent
  expected_url="$(database::build_url mysql db 3306 harmony_ap verify-ca /etc/harmony-ap/db-ca.pem)"
  assert_equal "${emit_buffer[HARMONY_SCHEDULER_DB_URL]}" "${expected_url}"

  unset "${!HARMONY_SCHEDULER_@}"
  emit_buffer=()
  env_class=()
  HARMONY_DB_TLS_MODE=""
  HARMONY_SCHEDULER_DB_SCHEMA=quartz computes_ap::compute_scheduler_db
  expected_url="$(database::build_url mysql db 3306 quartz verify-full /etc/harmony-ap/db-ca.pem)"
  assert_equal "${emit_buffer[HARMONY_SCHEDULER_DB_URL]}" "${expected_url}"
}

@test "computes_ap::compute_scheduler_db: takes the mode of its own host and URL when it declares either and no mode" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  source components/ap/overlays/common/usr/lib/harmony-ap/lib/harmony-env-computes-ap
  env_emit_class=derived
  env_emit_origin=scheduler_db
  fill_main_datasource
  HARMONY_DB_TLS_MODE=preferred

  HARMONY_SCHEDULER_DB_HOST=quartz-db HARMONY_SCHEDULER_DB_PASSWORD=quartz-secret computes_ap::compute_scheduler_db
  assert_equal "${emit_buffer[HARMONY_SCHEDULER_DB_TLS_MODE]}" verify-full
  expected_url="$(database::build_url mysql quartz-db 3306 harmony_ap verify-full "")"
  assert_equal "${emit_buffer[HARMONY_SCHEDULER_DB_URL]}" "${expected_url}"

  unset "${!HARMONY_SCHEDULER_@}"
  emit_buffer=()
  env_class=()
  HARMONY_SCHEDULER_DB_HOST=db computes_ap::compute_scheduler_db
  assert_equal "${emit_buffer[HARMONY_SCHEDULER_DB_TLS_MODE]}" verify-full

  unset "${!HARMONY_SCHEDULER_@}"
  emit_buffer=()
  env_class=()
  HARMONY_SCHEDULER_DB_URL=jdbc:mysql://localhost:3306/quartz HARMONY_SCHEDULER_DB_PASSWORD=quartz-secret \
    computes_ap::compute_scheduler_db
  assert_equal "${emit_buffer[HARMONY_SCHEDULER_DB_TLS_MODE]}" verify-full

  unset "${!HARMONY_SCHEDULER_@}"
  emit_buffer=()
  env_class=()
  HARMONY_DB_TLS_MODE=verify-full
  HARMONY_SCHEDULER_DB_HOST=localhost HARMONY_SCHEDULER_DB_PASSWORD=quartz-secret computes_ap::compute_scheduler_db
  assert_equal "${emit_buffer[HARMONY_SCHEDULER_DB_TLS_MODE]}" preferred
  expected_url="$(database::build_url mysql localhost 3306 harmony_ap preferred "")"
  assert_equal "${emit_buffer[HARMONY_SCHEDULER_DB_URL]}" "${expected_url}"

  unset "${!HARMONY_SCHEDULER_@}"
  emit_buffer=()
  env_class=()
  HARMONY_SCHEDULER_DB_HOST=quartz-db HARMONY_SCHEDULER_DB_PASSWORD=quartz-secret computes_ap::compute_scheduler_db
  assert_equal "${HARMONY_SCHEDULER_DB_TLS_MODE-unset}" unset
  assert_equal "${emit_buffer[HARMONY_SCHEDULER_DB_TLS_MODE]-absent}" absent
}

@test "computes_ap::compute_scheduler_db: names its own payload's file as its CA and inherits no payload when the scheduler carries a CA payload" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  source components/ap/overlays/common/usr/lib/harmony-ap/lib/harmony-env-computes-ap
  env_emit_class=derived
  env_emit_origin=scheduler_db
  fill_main_datasource
  scheduler_payload_file="$(database::tls_ca_payload_path scheduler /run/harmony-ap)"
  main_payload_file="$(database::tls_ca_payload_path main /run/harmony-ap)"

  HARMONY_DB_TLS_CA_B64=cGF5bG9hZA== HARMONY_SCHEDULER_DB_TLS_CA_B64=c2NoZWR1bGVy HARMONY_RUNTIME_DIR=/run/harmony-ap \
    computes_ap::compute_scheduler_db

  assert_equal "${HARMONY_SCHEDULER_DB_TLS_CA_PATH}" "${scheduler_payload_file}"
  assert_equal "${emit_buffer[HARMONY_SCHEDULER_DB_TLS_CA_PATH]}" "${scheduler_payload_file}"
  assert_not_equal "${HARMONY_SCHEDULER_DB_TLS_CA_PATH}" "${main_payload_file}"
}

@test "computes_ap::compute_scheduler_db: emits the pointer when the scheduler is pinned by a companion alone" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  source components/ap/overlays/common/usr/lib/harmony-ap/lib/harmony-env-computes-ap
  env_emit_class=derived
  env_emit_origin=scheduler_db
  fill_main_datasource
  printf '%s' ap-secret > "${BATS_TEST_TMPDIR}/scheduler.password"

  HARMONY_SCHEDULER_DB_PASSWORD_FILE="${BATS_TEST_TMPDIR}/scheduler.password" computes_ap::compute_scheduler_db

  assert_equal "${emit_buffer[HARMONY_SCHEDULER_DB_PASSWORD_FILE]}" "${BATS_TEST_TMPDIR}/scheduler.password"
}

@test "computes_ap::compute_scheduler_db: inherits the password in the form it arrived in and emits nothing when the scheduler sets none" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  source components/ap/overlays/common/usr/lib/harmony-ap/lib/harmony-env-computes-ap
  env_emit_class=derived
  env_emit_origin=scheduler_db
  fill_main_datasource
  printf '%s' ap-secret > "${BATS_TEST_TMPDIR}/ap.password"

  HARMONY_SCHEDULER_DB_SCHEMA=quartz computes_ap::compute_scheduler_db
  assert_equal "${HARMONY_SCHEDULER_DB_PASSWORD-unset}" unset
  assert_equal "${emit_buffer[HARMONY_SCHEDULER_DB_PASSWORD]-absent}" absent
  assert_equal "${emit_buffer[HARMONY_SCHEDULER_DB_PASSWORD_FILE]-absent}" absent

  unset "${!HARMONY_SCHEDULER_@}" HARMONY_DB_PASSWORD
  emit_buffer=()
  env_class=()
  HARMONY_DB_PASSWORD_FILE="${BATS_TEST_TMPDIR}/ap.password" HARMONY_SCHEDULER_DB_SCHEMA=quartz computes_ap::compute_scheduler_db
  assert_equal "${HARMONY_SCHEDULER_DB_PASSWORD_FILE-unset}" unset
  assert_equal "${HARMONY_SCHEDULER_DB_PASSWORD-unset}" unset
  assert_equal "${emit_buffer[HARMONY_SCHEDULER_DB_PASSWORD]-absent}" absent
  assert_equal "${emit_buffer[HARMONY_SCHEDULER_DB_PASSWORD_FILE]-absent}" absent
}

@test "computes_ap::compute_scheduler_db: leaves no scheduler row set that was neither declared nor emitted" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  source components/ap/overlays/common/usr/lib/harmony-ap/lib/harmony-env-computes-ap
  env_emit_class=derived
  env_emit_origin=scheduler_db
  fill_main_datasource
  env_class[HARMONY_SCHEDULER_DB_SCHEMA]=operator
  HARMONY_SCHEDULER_DB_SCHEMA=quartz

  computes_ap::compute_scheduler_db

  assert_equal "${HARMONY_SCHEDULER_DB_SCHEMA}" quartz
  local name
  for name in "${!HARMONY_SCHEDULER_DB_@}"; do
    [[ -n "${env_class[${name}]+set}" ]] || fail "${name} is set without a class"
  done
}

@test "computes_ap::compute_scheduler_db: compares the secrets and not the forms when the scheduler shares the main identity" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  source components/ap/overlays/common/usr/lib/harmony-ap/lib/harmony-env-computes-ap
  stub_log
  fill_main_datasource
  unset HARMONY_DB_PASSWORD
  printf '%s' ap-secret > "${BATS_TEST_TMPDIR}/ap.password"
  printf '%s' ap-secret > "${BATS_TEST_TMPDIR}/ap-copy.password"
  printf '%s' other-secret > "${BATS_TEST_TMPDIR}/other.password"

  HARMONY_DB_PASSWORD_FILE="${BATS_TEST_TMPDIR}/ap.password" \
    HARMONY_SCHEDULER_DB_PASSWORD_FILE="${BATS_TEST_TMPDIR}/ap-copy.password" run computes_ap::compute_scheduler_db
  assert_success

  HARMONY_DB_PASSWORD=ap-secret \
    HARMONY_SCHEDULER_DB_PASSWORD_FILE="${BATS_TEST_TMPDIR}/ap-copy.password" run computes_ap::compute_scheduler_db
  assert_success

  HARMONY_DB_PASSWORD_FILE="${BATS_TEST_TMPDIR}/ap.password" \
    HARMONY_SCHEDULER_DB_PASSWORD_FILE="${BATS_TEST_TMPDIR}/other.password" run computes_ap::compute_scheduler_db
  assert_failure
  assert_output --partial "The scheduler database password does not match the AP one"

  HARMONY_DB_PASSWORD=ap-secret \
    HARMONY_SCHEDULER_DB_PASSWORD_FILE="${BATS_TEST_TMPDIR}/other.password" run computes_ap::compute_scheduler_db
  assert_failure
  assert_output --partial "The scheduler database password does not match the AP one"
}

@test "computes_ap::compute_scheduler_db: refuses when a split value the operator set contradicts the scheduler URL" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  source components/ap/overlays/common/usr/lib/harmony-ap/lib/harmony-env-computes-ap
  stub_log
  fill_main_datasource
  env_class[HARMONY_SCHEDULER_DB_HOST]=operator

  HARMONY_SCHEDULER_DB_HOST=other HARMONY_SCHEDULER_DB_URL=jdbc:mariadb://quartz-db:3307/quartz \
    HARMONY_SCHEDULER_DB_PASSWORD=quartz-secret run computes_ap::compute_scheduler_db

  assert_failure
  assert_output --partial "HARMONY_SCHEDULER_DB_HOST='other' contradicts HARMONY_SCHEDULER_DB_URL"
}

@test "computes_ap::compute_scheduler_db: refuses naming both forms when another identity carries no password" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  source components/ap/overlays/common/usr/lib/harmony-ap/lib/harmony-env-computes-ap
  stub_log
  fill_main_datasource

  HARMONY_SCHEDULER_DB_USER=quartz run computes_ap::compute_scheduler_db

  assert_failure
  assert_output --partial "Set HARMONY_SCHEDULER_DB_PASSWORD or HARMONY_SCHEDULER_DB_PASSWORD_FILE"
}

@test "computes_ap::compute_scheduler_db: refuses when an operator's scheduler CA path sits beside the scheduler's CA payload" {
  source components/shared/overlays/common/usr/lib/component/bin/harmony-env
  source components/shared/overlays/common/usr/lib/component/lib/harmony-env-computes-shared
  source components/ap/overlays/common/usr/lib/harmony-ap/lib/harmony-env-computes-ap
  stub_log
  fill_main_datasource
  env_class[HARMONY_SCHEDULER_DB_TLS_CA_PATH]=operator

  HARMONY_SCHEDULER_DB_TLS_CA_PATH=/etc/harmony-ap/quartz-ca.pem HARMONY_SCHEDULER_DB_TLS_CA_B64=c2NoZWR1bGVy \
    HARMONY_RUNTIME_DIR=/run/harmony-ap run computes_ap::compute_scheduler_db

  assert_failure
  assert_output --partial "HARMONY_SCHEDULER_DB_TLS_CA_PATH and HARMONY_SCHEDULER_DB_TLS_CA_B64 are both set"
}
