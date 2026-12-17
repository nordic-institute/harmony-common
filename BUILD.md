# Building Harmony eDelivery Access

## License

This document is licensed under the Creative Commons Attribution-ShareAlike 4.0 International License.
To view a copy of this license, visit <https://creativecommons.org/licenses/by-sa/4.0/>

## Overview

Harmony Common provides the Gradle build system that produces deployable artifacts for **Harmony Access Point (AP)** and **Harmony Service Metadata Publisher (SMP)** components. The build compiles upstream Maven projects, assembles file trees based on manifest definitions, and outputs Debian packages and Docker images.

This guide covers how to build these artifacts locally and configure the build for different scenarios.

## Prerequisites

| Tool                      | Why it is needed                        | Notes                                          |
|---------------------------|-----------------------------------------|------------------------------------------------|
| Git 2.30+                 | Clone and manage Harmony repositories   | -                                              |
| JDK 17+                   | Run Gradle wrapper and build-logic      | Set `JAVA_HOME` if not using system default    |
| Docker 20.10+ with Buildx | Build Docker images and Debian packages | Run `docker buildx create --use` once per host |
| GnuPG (optional)          | Sign Debian packages                    | Only needed if you plan to sign `.deb` files   |

## Repository Layout

Clone the Harmony repositories into a shared parent directory:

```
<BASE_DIR>/
 ├─ harmony-access-point/    # Maven project for AP
 ├─ harmony-common/          # Gradle build orchestrator (this repo)
 └─ harmony-smp/             # Maven project for SMP
```

**Important**: Run all build commands from the `harmony-common/` directory.

## Quick Start

### Build Debian packages for all distributions

```bash
./gradlew buildDebAp buildDebSmp
```

Outputs: `build/deb/ap/<version>/<distro>/` and `build/deb/smp/<version>/<distro>/`

### Build Docker image

```bash
./gradlew buildDockerAp
```

Image is loaded into your local Docker daemon, tagged with component version (e.g., `niis/harmony-ap:1.0.0`).

### Build without running tests

The default Maven compile runs `clean verify`, so it executes and gates the unit and integration tests (a failing integration test fails the build). Skip both for a fast build:

```bash
./gradlew buildDebAp -Pharmony.compile.skipTests=true
```

### Clean build outputs

```bash
./gradlew clean
```

## Build Tasks Reference

The build system generates tasks dynamically based on components and distributions. Here are the main tasks:

### Compilation Tasks
- `compileJavaAp` - Compile the Access Point using Maven
- `compileJavaSmp` - Compile the Service Metadata Publisher using Maven

### Debian Package Tasks
- `buildDebAp` - Build Debian packages for all configured distributions (default: jammy, noble, resolute)
- `buildDebSmp` - Build SMP Debian packages for all distributions
- `buildDebAp<Distro>` - Build for specific distribution (e.g., `buildDebApJammy`)
- `buildDebSmp<Distro>` - Build SMP for specific distribution

### Docker Image Tasks
- `buildDockerAp` - Build the Access Point Docker image
- `buildDockerSmp` - Build the Service Metadata Publisher Docker image
- `printDockerBaseDigestsAp` / `printDockerBaseDigestsSmp` - Print the digests of the component's base images as JSON, read from `components/<component>/packaging/docker/Dockerfile` with no compilation or staging

### Staging Tasks
These run automatically as dependencies but can be invoked directly:
- `assembleStagingApDocker` - Prepare Docker build context for AP
- `assembleStagingApDeb<Distro>` - Prepare Debian build tree for AP
- Similar tasks exist for SMP

### Verification Tasks
- `check` - Run the unit tests of the `build-logic` plugin, the Bats tests under `tests/` through `testShell`, and shellcheck through `lintShell`. It compiles no component and stages nothing.
- `testShell` - Run the Bats tests under `tests/` alone. See [Run the repository's own tests](#run-the-repositorys-own-tests).
- `lintShell` - Run shellcheck alone over the shell files under `components/`, `tests/` and `doc/examples/`. See [Run the repository's own tests](#run-the-repositorys-own-tests).

### Cleanup Tasks
- `clean` - Remove the `build/` directory
- `cleanAp` / `cleanSmp` - Remove every build output of the component under `build/` for all versions and distributions, the temporary directories of its compile, Docker and Debian tasks, and the `target/` directories of its Maven project. Shared tools, reports and the other component stay
- `cleanAll` - Run `clean` and every component clean, so `build/` and the `target/` directories of every Maven project go

## Configuration

### How Configuration Works

The build system uses a **three-level property fallback system**:

1. **Component-specific**: `harmony.<component>.<property>` (e.g., `harmony.ap.compile.skipTests`)
2. **Global fallback**: `harmony.<property>` (e.g., `harmony.compile.skipTests`)
3. **Built-in default**: Hard-coded defaults in the build logic

This means you can set global defaults and override them per-component when needed.

**Example**: Setting `harmony.compile.skipTests=true` skips tests for all components, but `harmony.ap.compile.skipTests=false` would override this for the Access Point specifically.

### Setting Properties

Properties can be set in three ways:

1. **In `gradle.properties`** (project-level):
   ```properties
   harmony.ap.deb.distros=noble
   harmony.compile.skipTests=true
   ```

2. **In `~/.gradle/gradle.properties`** (user-level):
   ```properties
   harmony.deb.builder.image=my-custom-builder
   ```

3. **On command line** (one-time override):
   ```bash
   ./gradlew buildDebAp -Pharmony.ap.deb.distros=noble
   ```

### Essential Properties

#### Component Versions

The version of a component is the `<version>` of the root `pom.xml` in its repository. The build reads it from that file and no build property sets it. It names the compiled artifacts and the build outputs, gives the Debian package its version and is the default Docker tag.

The value must be a literal. The build does not interpolate a pom, so a version written as a `${...}` placeholder is refused with the file named.

#### Maven Compilation
```properties
# Global settings (apply to all components unless overridden)
harmony.compile.skipTests=false
harmony.compile.maven.goals=clean,verify
harmony.compile.maven.profiles=

# Component-specific overrides
harmony.ap.compile.skipTests=true
harmony.ap.compile.maven.profiles=tomcat,default-plugins,database,UI
```

#### Debian Packages
```properties
# Global distro list (default: jammy,noble,resolute)
harmony.deb.distros=jammy,noble,resolute

# Component-specific distros
harmony.ap.deb.distros=jammy
harmony.smp.deb.distros=noble

# Debian builder image
harmony.deb.builder.image=artifactory.niis.org/harmony-release-docker/niis/harmony-deb-builder
harmony.deb.builder.tag=1.0.0
```

#### Docker Images
```properties
# Image naming
harmony.ap.docker.imageName=niis/harmony-ap
harmony.smp.docker.imageName=my-registry/harmony-smp

# Tags (comma-separated, defaults to component version)
harmony.ap.docker.tags=X.Y.Z,latest

# Multi-platform builds (comma-separated, empty = host architecture)
harmony.docker.platforms=linux/amd64,linux/arm64

# Docker output mode: load | tar | oci-dir | oci-tar
harmony.ap.docker.outputMode=load
```

#### Vendor Dependencies
The build downloads third-party dependencies like Tomcat, Liquibase, and JDBC drivers.

The versions of Tomcat, Liquibase and the two JDBC drivers come from each component's root `pom.xml`, so the packaging ships the version the component compiles and tests against. `gradle.properties` names one pom property prefix per dependency:

```properties
harmony.ap.vendor.tomcat.pomPropertyPrefix=tomcat-embed
harmony.smp.vendor.tomcat.pomPropertyPrefix=spring-boot.tomcat
```

The build reads `<prefix>.version` and `<prefix>.sha256` from that pom. Both are required literals, the `sha256` in 64 lowercase hexadecimal digits, and they change together:
```xml
<tomcat-embed.version>X.Y.Z</tomcat-embed.version>
<tomcat-embed.sha256>SHA-256 of apache-tomcat-X.Y.Z.tar.gz</tomcat-embed.sha256>
```

[Vendor downloads verified by the staging task](#vendor-downloads-verified-by-the-staging-task) describes how the sum is checked and where to take it from.

s6-overlay is the one vendor dependency whose version is a build property, because no component compiles against it:

```properties
harmony.vendor.s6overlay.version=...
```

Additional metadata properties exist for each vendor (group coordinates, classifiers, extensions) - see `gradle.properties` for the complete configuration.

### Complete Property Reference

Properties are organized by category. **Global or per-component** means you can set `harmony.<property>` as a default and override with `harmony.<component>.<property>` for specific components.

#### Global Configuration

| Property                    | Description                               | Default                                                                |
|-----------------------------|-------------------------------------------|------------------------------------------------------------------------|
| `harmony.components`        | Components to build (CSV)                 | `ap,smp`                                                               |
| `harmony.exec.docker`       | Docker CLI path                           | `docker`                                                               |
| `harmony.exec.git`          | Git CLI path                              | `git`                                                                  |
| `harmony.exec.bash`         | Bash that runs `testShell`                | `bash`                                                                 |
| `harmony.exec.timeoutSec`   | External command timeout (seconds)        | `120`                                                                  |

#### Component Version (Read from the Component's pom)

The component version is not a build property, see [Component Versions](#component-versions). In an artifact path of `harmony.<component>.compile.artifact.*` the token `${version}` stands for it.

#### Maven Compilation (Global or Per-Component)

| Property                                       | Description                                           | Default                      |
|------------------------------------------------|-------------------------------------------------------|------------------------------|
| `harmony.compile.skipTests`                    | Skip Maven tests                                      | `false`                      |
| `harmony.compile.maven.goals`                  | Maven goals to execute (CSV)                          | `clean,verify`               |
| `harmony.compile.maven.profiles`               | Maven profiles to activate (CSV)                      | (empty)                      |
| `harmony.compile.maven.localRepo`              | Path to a Maven local repo to use instead of Maven's own | (empty = Maven's configured local repository, `~/.m2/repository` by default) |
| `harmony.compile.javaVersion`                  | Java toolchain version                                | `21`                         |
| `harmony.<component>.compile.repo`             | **Required**. Path to Maven project                   | (none)                       |
| `harmony.<component>.compile.artifact.<alias>` | Per-component only. Path template for build artifacts | (none)                       |

#### Debian Packaging (Global or Per-Component)

`harmony.deb.builder.image`, `harmony.deb.builder.tag` and `harmony.deb.builder.pullPolicy` are global build settings. They do not have component overrides. The other packaging settings use the documented global default and component override rules.

| Property                         | Description                                                         | Default                                                                |
|----------------------------------|---------------------------------------------------------------------|------------------------------------------------------------------------|
| `harmony.deb.distros`            | Ubuntu/Debian distributions to build (CSV)                          | `jammy,noble,resolute`                                                 |
| `harmony.deb.sign`               | Sign packages with GPG                                              | `false`                                                                |
| `harmony.deb.keyId`              | GPG key ID for signing (**required if `sign=true`**)                | (none)                                                                 |
| `harmony.deb.gpgHome`            | Path to GnuPG home directory                                        | `$GNUPGHOME` or `~/.gnupg`                                             |
| `harmony.deb.packageName`        | Debian package name                                                 | `harmony-<component>`                                                  |
| `harmony.deb.revision`           | Debian revision of the package version, an integer                  | `0`                                                                    |
| `harmony.deb.builder.image`      | Docker image for building .deb packages                             | `artifactory.niis.org/harmony-release-docker/niis/harmony-deb-builder` |
| `harmony.deb.builder.tag`        | Tag of the deb builder image                                        | `1.0.0`                                                                |
| `harmony.deb.builder.pullPolicy` | When to pull the builder image: `always`, `if-not-present`, `never` | `if-not-present`                                                       |

The Debian package version is computed by the build: the component version without a `-SNAPSHOT` suffix, a hyphen and the revision, so a component at `3.0.0-SNAPSHOT` or `3.0.0` with the default revision gives `3.0.0-0`. Set `harmony.<component>.deb.revision` to publish a new package of the same component version.

The build also writes `debian/changelog`. It holds one entry, for the version being built, with the source name and the maintainer of `debian/control` and the build's `SOURCE_DATE_EPOCH` as its date, written in UTC. The entry names the changelog the package installs, `/usr/share/doc/<package>/CHANGELOG.md.gz`, with the `Package` name of `debian/control`, which is the `CHANGELOG.md` at the root of the component's repository.

#### Docker Images (Global or Per-Component)

| Property                           | Description                                                                 | Default                     |
|------------------------------------|-----------------------------------------------------------------------------|-----------------------------|
| `harmony.docker.imageName`         | Docker image repository                                                     | `niis/harmony-<component>`  |
| `harmony.docker.tags`              | Image tags (CSV)                                                            | Component version           |
| `harmony.docker.platforms`         | Build platforms (CSV)                                                       | (empty = host architecture) |
| `harmony.docker.outputMode`        | Output destination: `load`, `tar`, `oci-dir`, or `oci-tar`                  | `load`                      |
| `harmony.docker.pullPolicy`        | When to pull base images in Dockerfile: `always`, `if-not-present`, `never` | `if-not-present`            |
| `harmony.docker.provenanceEnabled` | Enable provenance attestation generation                                    | `false`                     |
| `harmony.docker.trackBase`         | Track base image digests for reproducibility                                | `true`                      |
| `harmony.docker.baseImageDigests`  | Pre-computed base image digests (JSON)                                      | (auto-resolved)             |
| `harmony.docker.cache`             | BuildKit's layer cache, and in the archive modes Gradle's reuse of the task | `true`                      |

##### Pull Policies

The `pullPolicy` property controls when Docker images are pulled:

| Policy           | Behavior                                                                     |
|------------------|------------------------------------------------------------------------------|
| `always`         | Always pull before build. Fails if pull fails. Recommended for CI.           |
| `if-not-present` | Pull only if image doesn't exist locally. Recommended for local development. |
| `never`          | Never pull. Fails if image doesn't exist locally.                            |

#### Build Reproducibility (Global or Per-Component)

| Property                 | Description                 | Default                                                   |
|--------------------------|-----------------------------|-----------------------------------------------------------|
| `harmony.build.epoch`    | SOURCE_DATE_EPOCH timestamp | Maximum git commit timestamp across involved repositories |
| `harmony.build.revision` | VCS revision hash           | Git HEAD commit from component repository                 |
| `harmony.build.number`   | Build number                | `0`                                                       |

**Note**: If `harmony.build.epoch` or `harmony.build.revision` are not explicitly set and cannot be determined from git, the build will fail.

#### Vendor Dependencies (Global or Per-Component)

These properties configure external dependencies like Tomcat, Liquibase, and JDBC drivers.

Every vendor dependency states its version through exactly one of the first two properties.

| Property Pattern                                | Description                                                                                         | Default        |
|-------------------------------------------------|-----------------------------------------------------------------------------------------------------|----------------|
| `harmony.vendor.<name>.pomPropertyPrefix`       | Prefix of the properties `<prefix>.version` and `<prefix>.sha256` in the component's root `pom.xml` | (none)         |
| `harmony.vendor.<name>.version`                 | Dependency version, for a dependency no pom states                                                  | (none)         |
| `harmony.vendor.<name>.group`                   | Maven group coordinate                                                                              | `<name>`       |
| `harmony.vendor.<name>.name`                    | Maven artifact name                                                                                 | `<name>`       |
| `harmony.vendor.<name>.extension`               | File extension                                                                                      | (none)         |
| `harmony.vendor.<name>.classifier.<classifier>` | Classifier mapping (e.g., for platform-specific artifacts)                                          | `<classifier>` |

**Vendor configurations** (see `gradle.properties` for the complete list):
- `harmony.<component>.vendor.tomcat.pomPropertyPrefix`
- `harmony.<component>.vendor.liquibase.pomPropertyPrefix`
- `harmony.<component>.vendor.mysqlj.pomPropertyPrefix` (MySQL JDBC)
- `harmony.<component>.vendor.mariadbj.pomPropertyPrefix` (MariaDB JDBC)
- `harmony.vendor.s6overlay.version`

## Common Scenarios

### Build for a single distribution

Instead of building for all distros (jammy, noble, resolute), build only what you need:

```bash
./gradlew buildDebApJammy
```

### Skip tests for faster builds

```bash
./gradlew buildDebAp buildDockerAp -Pharmony.compile.skipTests=true
```

### Force rebuild without cache

Scoped Docker clean:

```bash
./gradlew buildDockerAp -Pharmony.docker.cache=false
```

Full compile, staging and Docker rerun:

```bash
./gradlew buildDockerAp -Pharmony.docker.cache=false --rerun-tasks --no-build-cache
```

`harmony.docker.cache=false` forces only the Docker task to execute without Gradle up-to-date, Gradle build-cache or BuildKit layer reuse. Add `--rerun-tasks --no-build-cache` only when the compile and staging chain must also run clean. Normal local and CI builds keep `harmony.docker.cache=true`.

A persistent buildx builder keeps its own copy of the build context, which neither mode clears. Before a local image build whose content matters and that follows no new commit, run `docker buildx prune --all --force`, and confirm what the image carries by comparing a file inside it with the staged file by checksum.

### Build with custom Docker tags

By default, the image is tagged with the component version. You can override or add additional tags:

```bash
./gradlew buildDockerAp -Pharmony.ap.docker.tags=latest,dev,feature-xyz
```

This creates: `niis/harmony-ap:latest`, `niis/harmony-ap:dev`, `niis/harmony-ap:feature-xyz` (replaces the version tag).

### Use custom Maven profiles

```bash
./gradlew buildDebAp -Pharmony.ap.compile.maven.profiles=tomcat,custom-profile
```

### Build only specific components

To work on just the Access Point:

```bash
./gradlew compileJavaAp assembleStagingApDocker buildDockerAp
```

### Clean and rebuild

```bash
./gradlew clean buildDebAp buildDockerAp
```

### Run the repository's own tests

```bash
./gradlew check
./gradlew testShell -Pharmony.exec.bash=/opt/homebrew/bin/bash
./gradlew lintShell
```

`check` runs the unit tests of the `build-logic` plugin, the Bats tests under `tests/` and shellcheck. `testShell` runs the Bats tests alone and `lintShell` runs shellcheck alone.

The Bats tests need bash 5 or later: where the first `bash` on `PATH` is older, as on macOS, `harmony.exec.bash` names one. The JUnit report is written to `build/reports/bats/`. How a test is written and where it lives is described in [tests/README.md](tests/README.md).

`lintShell` downloads the shellcheck release that `build-logic/gradle/libs.versions.toml` names, for macOS or Linux on x86_64 or arm64, so nothing has to be installed. It checks every `.sh`, `.bash` and `.bats` file and every file with a `sh` or `bash` shebang, under the settings of `.shellcheckrc`, and any finding fails it. The findings are written to `build/reports/shellcheck/report.txt`. To run shellcheck by hand, use the same version from the root of the repository.

## Advanced Topics

### Multi-Platform Docker Builds

To build images for multiple architectures (e.g., for ARM servers or Apple Silicon):

```bash
./gradlew buildDockerAp \
  -Pharmony.ap.docker.platforms=linux/amd64,linux/arm64 \
  -Pharmony.ap.docker.outputMode=oci-tar
docker load < build/docker/ap/1.0.0/image-oci.tar
docker push niis/harmony-ap:1.0.0
```

**Docker Output Modes:**

The `outputMode` property controls how the built image is handled. The build never pushes an image: an image reaches a registry by loading its archive and pushing it with `docker push`.

- **`load`** (default): Load image into local Docker daemon
  - Fast for local development
  - Supports multi-platform with containerd image store (enabled by default in Docker Desktop, on Linux enable it with `"features": {"containerd-snapshotter": true}` in `/etc/docker/daemon.json`)
  - Requires Docker daemon running locally
  - The Docker task runs buildx on every invocation in this mode, because the image lives in the daemon and is no output Gradle can check. BuildKit's layer cache answers an unchanged build

- **`tar`**: Export image filesystem as tarball to `build/docker/<component>/<version>/image.tar`
  - Useful for extracting filesystem contents
  - Exports only the filesystem layers without OCI manifest list, losing multi-architecture support
  - Cannot be loaded with `docker load` as a complete image

- **`oci-dir`**: Export image in OCI format as directory to `build/docker/<component>/<version>/image-oci/`
  - Standard OCI image layout (directory structure)
  - Preserves multi-platform manifest list
  - Can be imported by OCI-compatible tools (e.g., `skopeo`, `crane`)
  - Cannot be loaded directly with `docker load`

- **`oci-tar`**: Export image in OCI format as tarball to `build/docker/<component>/<version>/image-oci.tar`
  - Preserves the OCI manifest list, maintaining multi-architecture support
  - Load later with: `docker load < build/docker/ap/1.0.0/image-oci.tar`
  - Requires containerd image store for multi-platform `docker load` support

In the three archive modes the archive is an output of the Docker task, so Gradle reuses the task while its inputs are unchanged and can restore the archive from the build cache.

**CI Pipeline Example:**

```bash
# Build job: Generate cached OCI image
./gradlew buildDockerAp -Pharmony.ap.docker.outputMode=oci-tar

# Test job (different agent): Load from Gradle cache
docker load < build/docker/ap/1.0.0/image-oci.tar
docker run --rm niis/harmony-ap:1.0.0 /test-script.sh

# Publish job: Load the archive and push it
docker load < build/docker/ap/1.0.0/image-oci.tar
docker push niis/harmony-ap:1.0.0
```

**Important notes:**
- Ensure Docker Buildx is properly configured: `docker buildx create --use`
- You must be authenticated to the target registry when pushing
- For `docker load` with multi-platform OCI images, containerd image store must be enabled:
  - Docker Desktop: Enabled by default
  - Docker Engine 29+: Enabled by default on new installations
  - Docker Engine < 29: Add `"features": {"containerd-snapshotter": true}` to `/etc/docker/daemon.json`

### Signing Debian Packages

Debian package signing signs the `.buildinfo` and `.changes` metadata with GPG. Their checksums identify the `.deb` package. Signing requires `gpg` on the host's `PATH`.

1. Ensure your signing key is available to GPG on the host:
   ```bash
   gpg --list-secret-keys
   ```

2. Configure signing properties:
   ```properties
   harmony.ap.deb.sign=true
   harmony.ap.deb.keyId=YOUR_KEY_ID
   ```

3. Optionally specify a custom GPG home:
   ```properties
   harmony.ap.deb.gpgHome=/path/to/.gnupg
   ```

   The shared property is `harmony.deb.gpgHome`. The default is `GNUPGHOME` when set, otherwise `~/.gnupg`. Relative paths resolve against the harmony-common project directory. When using a custom home, pass `--homedir /path/to/.gnupg` to GPG when checking your keys.

4. Build:
   ```bash
   ./gradlew buildDebAp
   ```

The builder produces the package and unsigned metadata. GPG on the host then signs `.buildinfo`, the builder regenerates `.changes` with the signed file's checksums, and GPG signs `.changes` before the artifacts are published.

With signing enabled, each invocation of the package task rebuilds the package and signs its metadata, even when its inputs have not changed. Compilation and staging can still be up to date. Builds without signing retain Gradle's up-to-date checks and build cache.

Signing uses the agent for the configured GPG home. Leave an existing agent running. For a protected key, the agent needs a cached passphrase or a working host pinentry. The task does not collect passphrases or provide an interactive terminal. If GPG cannot complete either signature, the task fails before publishing the new artifacts.

**Security note**: The task does not copy or mount the GPG home into the builder and does not export private keys. GPG uses the home on the host. Builds with signing disabled do not invoke host GPG or require a GPG home.

### Custom Debian Builder Image

> **Image availability**: Builder images follow the lifecycle of the Harmony versions they support. Images for end-of-life versions may be removed after support ends. If you need long-term access to a specific builder image, consider mirroring it to your own registry.

> **Builder release and target releases**: the builder image runs Ubuntu 24.04 (tag 1.0.0) and builds the packages of every supported target release. An `Architecture: all` package built on one release can fail to install on another through two channels, the compression dpkg-deb writes and the maintainer-script snippets and dependencies debhelper emits, so the packages are verified by installation on every supported release, one run per codename, and a builder move is complete only when that matrix is green.

If you maintain a custom builder image with specific tooling:

```bash
./gradlew buildDebAp \
  -Pharmony.deb.builder.image=my-registry/custom-builder \
  -Pharmony.deb.builder.tag=1.2.3
```

#### Using Local Builder Images

Set `harmony.deb.builder.pullPolicy=never` to use an image already present in the local Docker engine. Set `harmony.deb.builder.image` and `harmony.deb.builder.tag` to that image. The build fails if the image is unavailable. With a pull policy that requests a pull, a failed pull fails the build. There is no fallback from a failed pull to a local image.

### Reproducible Builds

The build system implements reproducible builds by default:

- **Source date epoch**: Derived from the maximum git commit timestamp across the component repository and harmony-common, ensuring changes in either repository result in a new epoch
- **VCS revision**: Taken from the component repository's HEAD commit
- **Build number**: Build ID tracked in output markers
- **Base image digest tracking**: Immutable references to base images for traceability

**Important**: Both `Source date epoch` and `VCS revision` require valid git repositories. If git is unavailable or the repositories are not valid git repositories, the build will fail. You can override these values explicitly:

```properties
harmony.ap.build.epoch=1234567890
harmony.ap.build.revision=abc123
harmony.ap.build.number=456
```

#### Base Image Digest Tracking

When `harmony.docker.trackBase=true` (default), the build resolves and records the immutable digest of each base image referenced in the Dockerfile. This provides:

- **Traceability**: Know exactly which base image version was used
- **Security monitoring**: Detect when base images have been updated with security patches
- **Reproducibility**: Rebuild with the same base image by pinning digests

Tracking reads the base images from the component's source Dockerfile, `components/<component>/packaging/docker/Dockerfile`, which the manifest copies into the Docker staging unchanged. `printDockerBaseDigestsAp` and `printDockerBaseDigestsSmp` print the same resolution as JSON.

When tracking resolves a base map, or the caller supplies one, the single non-null entry becomes `BASE_IMAGE=image@digest` and the Dockerfile consumes it in `FROM`. A map with more than one non-null image is rejected because these images have one base. When tracking is disabled and no map is supplied, the Dockerfile uses its readable `ubuntu:24.04` default.

The digest makes the selected Ubuntu root filesystem immutable and traceable. It does not pin packages installed later from live apt indexes, so two source rebuilds from the same base digest can install different package revisions. Preserve or restore the built OCI archive or its exact Gradle cache artifact when byte-identical replay is required.

The digests are stored in the build marker file (`build/metadata/docker/<component>/<version>.json`) and follow the [OCI Image Spec](https://github.com/opencontainers/image-spec/blob/main/descriptor.md) format, supporting multiple algorithms (sha256, sha512, blake3).

**Example marker output:**
```json
{
  "baseImageDigests": {
    "ubuntu:24.04": "sha256:abc123..."
  }
}
```

Note: The special `scratch` image (empty base) has no digest and is recorded as `null`.

**CI usage**: In CI pipelines, you can pre-compute digests and pass them to avoid repeated registry lookups:

```bash
./gradlew buildDockerAp \
  -Pharmony.docker.baseImageDigests='{"ubuntu:24.04":"sha256:abc...","scratch":null}'
```

### Dependency Verification

The build uses Gradle's dependency verification with `gradle/verification-metadata.xml`, which records the SHA-256 of every binary artifact (jar, tarball, zip) the resolver touches. Gradle refuses to use any artifact whose hash is not registered, protecting the build from tampered artifacts in dependency repositories.

#### Vendor downloads verified by the staging task

Tomcat, Liquibase and the two JDBC drivers have no entry in `gradle/verification-metadata.xml`. The staging task checks each download against the `<prefix>.sha256` of the component's pom before it copies or unpacks the file, and fails naming the pom property and both sums when they differ. Gradle's verification is disabled for those four resolutions alone.

Take the `sha256` from a download checked against the checksum or the signature the vendor publishes, never from the file a build fetched.

While it calculates the task graph Gradle prints `Dependency verification has been disabled.` for those inputs. The lines are expected.

#### What is not verified, and why

`<verify-metadata>` is `false`: POM files, Ivy descriptors and Gradle module metadata are not checked. They carry no executable code, and a tampered one can only point at another artifact, which is itself verified. IntelliJ resolves the POM and module files of the Groovy sources outside any Gradle task (JetBrains IDEA-258328), so no regeneration can record them and verifying them breaks every IDE sync. Sources and javadoc jars are trusted by `<trusted-artifacts>` for the same reasons. Gradle's own build ships the same setting.

#### When to regenerate

Regenerate the metadata file whenever any of the following changes:

- The s6-overlay version in `gradle.properties` (`harmony.vendor.s6overlay.version`)
- The Gradle wrapper version
- Plugins declared in `settings.gradle.kts` or any `build.gradle.kts`
- Dependencies in `build-logic/build.gradle.kts` or `build-logic/gradle/libs.versions.toml`
- Maven dependencies in the component repositories that flow into staged artifacts

#### Regeneration procedure

The file records only the artifacts the resolver touches during the run, and the task list below decides which configurations get resolved, so always regenerate from a cold cache with the full list.

```bash
# 1. Stop the Gradle daemon to drop in-memory caches.
./gradlew --stop

# 2. Remove caches that mask cold resolution paths.
#    The local Maven repo (~/.m2) and the Gradle build cache are not touched,
#    so regeneration stays reasonably fast.
rm -rf ~/.gradle/caches/modules-2/files-2.1
rm -rf ~/.gradle/caches/modules-2/metadata-2.*
rm -rf .gradle/configuration-cache

# 3. Regenerate. Each task chain forces a distinct classpath:
#    - help              -> settings classpath (foojay plugin)
#    - :build-logic:test -> the build-logic test classpath (kotlin-test, JUnit platform, mockk)
#    - dependencies      -> every resolvable configuration of the root project
#    - assembleStaging*  -> Docker staging + vendor downloads + build-logic plugin
#    - buildDeb*         -> deb staging for every configured Debian distribution
./gradlew --write-verification-metadata sha256 --refresh-dependencies \
  help :build-logic:test \
  dependencies \
  assembleStagingApDocker assembleStagingSmpDocker \
  buildDebAp buildDebSmp \
  -Pharmony.compile.skipTests=true
```

Notes:

- `--refresh-dependencies` makes the run behave like a fresh consumer rather than like this machine.
- `buildDebAp` and `buildDebSmp` cover every configured distribution. For Docker the staging tasks are enough, because `buildDocker*` adds nothing to Gradle's resolution.
- Gradle never removes an entry whose consumer is gone: when a dependency leaves, its entries are removed by hand in the same change.
- A run records the shellcheck archive of its own platform alone. When the shellcheck version changes, write the entries of the four platforms by hand, with the SHA-256 that its GitHub release page publishes for each `.tar.gz`.

#### Recovering from a verification failure

A failure of the form

```
Dependency verification failed for configuration 'classpath'
One artifact failed verification: <name>-<version>.jar (...)
```

usually means the last regeneration did not resolve the configuration that carries the artifact: run the full [Regeneration procedure](#regeneration-procedure) and commit the result with the change that exposed the gap. A failure naming a `.pom` or a `.module` means `<verify-metadata>` is no longer `false`. Only register artifacts whose provenance you trust, and investigate the dependency chain of one that comes from an unexpected source before adding it.

### CI/CD Integration

#### Basic CI Pipeline Command

```bash
./gradlew --no-daemon \
  buildDebAp buildDebSmp buildDockerAp buildDockerSmp \
  -Pharmony.compile.skipTests=false
```

#### CI Pipeline with Remote Build Cache

To leverage remote build cache in CI for faster rebuilds:

```bash
./gradlew --no-daemon --build-cache \
  buildDebAp buildDockerAp \
  -Pharmony.ap.docker.outputMode=oci-tar \
  -Pharmony.build.number=${BUILD_NUMBER} \
  -Pharmony.cache.url=https://artifactory.example.com/cache-repo/ \
  -Pharmony.cache.component=ap \
  -Pharmony.cache.version=1.0.0 \
  -Pharmony.cache.discriminator=${BUILD_NUMBER} \
  -Pharmony.cache.push=true \
  -Pharmony.cache.username=${CACHE_USER} \
  -Pharmony.cache.password=${CACHE_PASSWORD}
```

**Cache property explanation:**
- `harmony.build.number` - Identifies this specific build (embedded in artifacts)
- `harmony.cache.component` - First path segment: `<url>/<component>/...`
- `harmony.cache.version` - Second path segment: `<url>/<component>/<version>/...`
- `harmony.cache.discriminator` - Discriminates between builds: `<url>/<component>/<version>/<discriminator>/`
- `harmony.cache.push=true` - Uploads build results to cache after successful build
- `harmony.cache.restoreOnly=true` - (Optional) Fails if cache miss, useful for publish jobs
- `harmony.ap.docker.outputMode=oci-tar` - Builds the image as an archive, the only form the Docker task stores in the cache and restores from it

**Example cache paths:**
- Without discriminator: `https://artifactory.example.com/cache-repo/ap/1.0.0/`
- With discriminator=123: `https://artifactory.example.com/cache-repo/ap/1.0.0/123/`

**CI environment considerations:**
- Use `--no-daemon` to avoid leaving background processes
- Use `--build-cache` to enable remote caching
- Authenticate to Docker registries before pushing images
- Set `harmony.exec.docker=docker` explicitly if needed
- Archive outputs from `build/deb/` and `build/metadata/` for provenance
- Use same `harmony.cache.discriminator` across jobs to share build artifacts via cache

### Customizing Component Repositories

If your Maven projects are in non-standard locations:

```properties
harmony.ap.compile.repo=/custom/path/to/access-point
harmony.smp.compile.repo=/custom/path/to/smp
```

## Troubleshooting

### Docker Buildx not found or not initialized

**Error**: `docker: 'buildx' is not a docker command`

**Solution**: Initialize Buildx:
```bash
docker buildx create --use
```

Or upgrade to a Docker version that includes Buildx (Docker 19.03+).

### Manifest alias not found

**Error**: `Unknown artifact alias 'xyz' in manifest`

**Cause**: The manifest references an artifact that wasn't produced during compilation.

**Solution**: Check `components/<component>/manifest.yml` and verify:
- Artifact aliases match those defined in `gradle.properties` under `harmony.<component>.compile.artifact.*`
- The compilation step succeeded: `./gradlew compileJava<Component> --info`

### Vendor download failures

**Error**: `Could not resolve harmony.vendor.<name>`, `Dependency verification failed` or `Vendor input '<name>' does not match the checksum`

**Causes**:
1. Missing or incorrect vendor version configuration
2. Checksum mismatch in `gradle/verification-metadata.xml`, or against the `sha256` property of a component's pom
3. Network connectivity issues

**Solutions**:

1. Verify where the vendor takes its version: a pom property prefix or, for s6-overlay, `harmony.vendor.s6overlay.version`, as [Vendor Dependencies](#vendor-dependencies) describes.

2. If the staging task reports that a vendor input does not match its checksum, the message names the pom property to correct.

3. If you changed the s6-overlay version, plugins, or any dependency declaration, regenerate the verification metadata using the procedure in [Dependency Verification](#dependency-verification). The procedure exists precisely because shorter recipes leave gaps that surface later on a cold cache.

4. Check network access to dependency repositories (Maven Central, GitHub releases, Apache archives).

5. If verification keeps failing on a single artifact whose provenance you have audited, follow the recovery steps in [Recovering from a verification failure](#recovering-from-a-verification-failure). Disabling verification entirely (`--no-dependency-verification`) defeats the protection and must not be used for production builds.

### Permission denied on build directories

**Error**: `Permission denied` when writing to `build/staging/` or `build/deb/`

**Cause**: Docker mounts may have incorrect permissions, especially on Linux.

**Solution**:
- Add your user to the `docker` group: `sudo usermod -aG docker $USER` (requires logout)
- Ensure the project directory has correct ownership
- On Linux, consider using Docker rootless mode

### Out of date task outputs

**Symptom**: Tasks show `UP-TO-DATE` but you expect them to re-run.

**Solution**: Force re-execution:
```bash
./gradlew <task> --rerun-tasks --no-build-cache
```

Or clean first:
```bash
./gradlew clean <task>
```

### Maven compilation fails

**Error**: Maven build fails during `compileJava<Component>` task

**Debug steps**:
1. Check the Maven project builds independently:
   ```bash
   cd ../harmony-access-point
   ./mvnw clean package
   ```

2. Verify Java version compatibility:
   ```properties
   harmony.compile.javaVersion=21
   ```

3. Check Maven profiles are correct:
   ```bash
   ./gradlew compileJavaAp --info
   ```

4. Review full output with `--stacktrace`:
   ```bash
   ./gradlew compileJavaAp --info --stacktrace
   ```

### Docker build runs out of space

**Error**: `no space left on device`

**Solution**: Clean up Docker resources:
```bash
docker system prune -a
docker builder prune -a
```

Also clean Gradle build directory:
```bash
./gradlew cleanAll
```

---

## Need Help?

- **Build issues**: Run with `--info --stacktrace` for detailed output
- **Task dependencies**: Use `./gradlew <task> --dry-run` to see execution plan
- **Available tasks**: Run `./gradlew tasks --all` to list all tasks
- **Property values**: Check resolved configuration with `./gradlew properties`
