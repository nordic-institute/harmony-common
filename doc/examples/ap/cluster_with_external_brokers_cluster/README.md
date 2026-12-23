# Harmony AP cluster with external broker cluster and load balancer

This example shows a minimal setup deploying a Harmony AP cluster connected to a cluster of ActiveMQ brokers and a MySQL database. Nginx is used as a reverse proxy and load balancer to distribute traffic across the service nodes.

This setup is designed for development and testing purposes.

## Overview

This environment demonstrates how to:

1. Generate self-signed TLS certificates and a PKCS#12 keystore for secure communication.
2. Run two instances of the Harmony-AP service in clustered mode.
3. Connect the service cluster to a MySQL database and a cluster of two ActiveMQ brokers.
4. Use Nginx as a reverse proxy, providing both stateless and sticky-session routing.
5. Give the nodes the client's address and the public port, through the forwarded headers Nginx sets.

All components are orchestrated using Docker Compose.

Each node keeps its own data volume, and both nodes mount the same security volume. That security volume and the database hold the state the cluster shares, so they are backed up together and restored together.

## Prerequisites

- Docker (v24.10+) and Docker Compose (v2.20+), installed and running
- Bash shell
- OpenSSL

This example environment is compatible with the following operating systems:

- Linux
- macOS
- Windows with WSL2

> Native Windows environments (without WSL2) are not supported due to compatibility issues with Bash scripts

## Setup and Usage

### 1. Generate TLS Certificates

Make the script `generate-tls.sh` executable and run it:

```bash
chmod +x generate-tls.sh
./generate-tls.sh
```

This will:

- Create a `./certs` directory
- Generate a private key and a self-signed certificate with the alias `harmony-ap`
- Export a PKCS#12 keystore
- Base64-encode the keystore into the `.env` file (used by the Harmony-AP containers)
- Generate a certificate authority and a certificate for the ActiveMQ brokers, signed by it
- Export the brokers' PKCS#12 keystore

TLS is terminated at Nginx. Both Harmony AP nodes explicitly set `HARMONY_SERVER_TLS_MODE=offloaded` to serve plain HTTP on port 8080, matching the Nginx upstreams.

The ActiveMQ brokers of this example serve their messaging connection and their JMX management channel under TLS. `generate-tls.sh` creates a certificate authority and one certificate that names both brokers. Each broker reads it from the keystore `ACTIVEMQ_SSL_OPTS` names, and both nodes trust the authority through `HARMONY_BROKER_TLS_CA_PATH` and `HARMONY_BROKER_JMX_TLS_CA_PATH`. Neither node declares `HARMONY_BROKER_TLS_MODE` or `HARMONY_BROKER_JMX_TLS_MODE`: a node verifies the certificate and host name of an external broker on both channels, which is the default.

The messaging connector of each broker listens on 61617, which `HARMONY_BROKER_PORT` names. JMX is served by the management agent of the broker's JVM, configured in `ACTIVEMQ_SUNJMX_START`, and each `activemq-*.xml` leaves ActiveMQ's own JMX connector off, as ActiveMQ's stock configuration does. The agent authenticates the account of `ACTIVEMQ_JMX_USER`, which both nodes present through `HARMONY_BROKER_JMX_USER` and `HARMONY_BROKER_JMX_PASSWORD`. It refuses a password file that other users can read, so each broker restricts that file before it starts.

Each node runs a member of the distributed cache. `HARMONY_CACHE_DISTRIBUTED_MEMBERS` names both nodes by their service names, so the two members form one cache. Its default, `127.0.0.1`, serves a single node only.

Nginx has the fixed address `10.89.57.10` on this example's `10.89.57.0/24` network. Both nodes enable forwarded headers and set `HARMONY_HTTP_FORWARDED_HEADERS_TRUSTED_PROXY_PATTERN=10\.89\.57\.10`. This Java regular expression matches only Nginx's address, not every private address or a CIDR range. Nginx overwrites the forwarded headers before sending each request to the nodes, so a node records the client's address in its access log and not the address of Nginx. If this subnet overlaps another network in your environment, change the Compose subnet, Nginx address and both escaped patterns together.

`X-Forwarded-Port` is explicitly 8443 to match the Compose publication `8443:443`, so the addresses a node publishes, such as the endpoint address in the WSDL of the WS plugin, name the port callers reach. If you change the public port, change both the Compose mapping and `X-Forwarded-Port` in `nginx.conf`.

### 2. Launch the Stack

Start all services in detached mode:

```bash
docker compose up -d
```

Docker Compose will create and start:
- Nginx (HTTPS entry point and load balancer)
  - Terminates TLS using the generated certificates
  - Routes `/services/wsplugin`, `/services/msh` calls to the stateless upstream
  - Routes admin UI traffic with session stickiness to the sticky upstream for in-memory session affinity
- `harmony-ap-luke` & `harmony-ap-leia` (clustered Harmony AP instances)
- `harmony-broker-gandalf` & `harmony-broker-frodo` (clustered ActiveMQ brokers)
- MySQL database

Both nodes can be started at the same time. They coordinate their first start between themselves, so the database schema and the shared security material are each created once, and they leave an empty coordination file, `.harmony-generate.lease`, in the shared security directory, which is not a secret and must not be removed while a node runs.

## Accessing the Services

Navigate to `https://localhost:8443/` to access the Harmony AP admin UI. The credentials to log in are:
- **Username:** `harmony`
- **Password:** `admin-password-changeme`

The password is the value of `HARMONY_AUTH_CONSOLE_ADMIN_PASSWORD` in `docker-compose.yml`.

## Tear Down

To stop and remove all containers, networks, and volumes created by the `docker compose up` command, run:

```bash
docker compose down -v
```

Using the `-v` flag will **also remove any named or anonymous volumes**, which means all persistent data will be deleted. The next time you run docker compose up, the environment will start from scratch, as if it’s a fresh setup. If you want to preserve volume data (e.g., for databases or other services that store state), omit the `-v` flag.
