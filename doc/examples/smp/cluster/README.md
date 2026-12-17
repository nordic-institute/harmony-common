# Harmony SMP cluster with load balancer

This example shows a minimal setup deploying a Harmony SMP cluster connected to a MySQL database. Nginx is used as a reverse proxy and load balancer to distribute traffic across the service nodes.

This setup is designed for development and testing purposes.

## Overview

This environment demonstrates how to:

1. Generate a self-signed TLS certificate for the load balancer.
2. Run two instances of the Harmony SMP service in clustered mode.
3. Share one security volume across both nodes, so the cluster settles its security material once.
4. Connect the service cluster to a MySQL database.
5. Use Nginx as a reverse proxy, providing both stateless and sticky-session routing.
6. Let the SMP publish addresses callers can actually reach, by trusting the forwarded
   headers Nginx sets.

All components are orchestrated using Docker Compose.

Each node keeps its own data volume, and both nodes mount the same security volume. That security volume and the database hold the state the cluster shares, so they are backed up together and restored together. The image ships `security` and `locales`, each empty and owned by the service user, so a named volume mounted at either starts with the right ownership. Each node creates `certs` and `credentials` inside `security` at every start. A file mounted inside a directory the image does not ship makes the engine create the parent as root, and the node then refuses to start naming the directory and the way out. A file mounted inside `certs` or `credentials`, on a volume that does not hold the directory yet, is refused the same way, and works once the directory exists on the volume. A named volume mounted at `certs` or `credentials` starts root-owned, because the image has no directory there, and is refused until the command the message shows has run on it.

A declared Base64 store payload is applied again at every start. While the payload remains
declared, a later console upload does not replace that deployment source, and the next
start applies the declared bytes again. To keep a new store, update its declared payload
together with the password that opens it, or remove the payload declaration from every node
after the store has been admitted by a normal application start. An init-only run prepares
files but does not perform that admission. Keep the shared security volume and the database
together when backing up or restoring the resulting state.

On every start each node creates `tomcat/conf` in its own data volume as a link to `/etc/harmony-smp/tomcat` when nothing usable is in place. A file, a directory or a link that resolves is kept exactly as it is, and a link whose target no longer exists is replaced by the default link.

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

### 1. Generate the TLS certificate

Make the script `generate-tls.sh` executable and run it:

```bash
chmod +x generate-tls.sh
./generate-tls.sh
```

This will:

- Create a `./certs` directory
- Generate a private key and a self-signed certificate for Nginx

TLS is terminated at Nginx. Both SMP nodes explicitly set `HARMONY_SERVER_TLS_MODE=offloaded` to serve plain HTTP on port 8080, matching the Nginx upstreams.

The database of this example serves no certificate a node can verify, so both nodes declare `HARMONY_DB_TLS_MODE=preferred`. Without that line a node verifies the database's certificate and host name, which is the default.

Nginx has the fixed address `10.89.55.10` on this example's `10.89.55.0/24` network. Both nodes enable forwarded headers and set `HARMONY_HTTP_FORWARDED_HEADERS_TRUSTED_PROXY_PATTERN=10\.89\.55\.10`. This Java regular expression matches only Nginx's address, not every private address or a CIDR range. Nginx overwrites the forwarded headers before sending each request to the nodes. If this subnet overlaps another network in your environment, change the Compose subnet, Nginx address and both escaped patterns together.

Nginx forwards the observed request host and the configured public port separately, as Tomcat resolves them separately. `X-Forwarded-Port` is explicitly 8443 to match the Compose publication `8443:443`. If you change the public port, change both the Compose mapping and `X-Forwarded-Port` in `nginx.conf`. If this publication is later parameterized, both values must derive from the same parameter.

When disabling forwarded headers, leave the trusted-proxy pattern undeclared. The resolver then supplies an empty pattern, so Tomcat trusts no proxy.

### 2. Launch the Stack

Start all services in detached mode:

```bash
docker compose up -d
```

Docker Compose will create and start:
- Nginx (HTTPS entry point and load balancer)
  - Terminates TLS using the generated certificate
  - Routes the service metadata paths to the stateless upstream
  - Routes admin UI traffic with session stickiness to the sticky upstream for in-memory session affinity
- `harmony-smp-luke` and `harmony-smp-leia` (clustered Harmony SMP instances)
- MySQL database

Both nodes can be started at the same time. They coordinate their first start between themselves, so the database schema and the shared security material are each created once. They leave two empty coordination files on the shared security volume, `.harmony-generate.lease` and `.harmony-smp-provision.lease`, which are not secrets and must not be removed while a node runs.

## Accessing the Services

Navigate to `https://localhost:8443/ui/` to access the Harmony SMP admin UI.

One node writes the generated admin password to `/var/lib/harmony-smp/security/credentials/initial-admin-credentials` on the shared security volume, readable from either node.

```bash
docker compose exec harmony-smp-luke cat /var/lib/harmony-smp/security/credentials/initial-admin-credentials
```

Change that password on first login.

The published service metadata is served under the same host, for example `https://localhost:8443/` for the resource endpoints.

## Tear Down

To stop and remove all containers, networks, and volumes created by the `docker compose up` command, run:

```bash
docker compose down -v
```

Using the `-v` flag will **also remove any named or anonymous volumes**, which means all persistent data will be deleted. The next time you run docker compose up, the environment will start from scratch, as if it is a fresh setup. If you want to preserve volume data (e.g., for databases or other services that store state), omit the `-v` flag.
