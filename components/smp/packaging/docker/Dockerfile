ARG BASE_IMAGE=ubuntu:24.04

FROM ${BASE_IMAGE}

ARG BASE_IMAGE
ARG TARGETARCH
ARG VERSION
ARG VCS_REVISION
ARG BUILD_NUMBER
ARG SMP_UID="999"
ARG SMP_GID="999"

ENV PS1="$(whoami)@$(hostname):$(pwd)\\$ " \
    HARMONY_COMPONENT_LABEL="Service Metadata Publisher" \
    HARMONY_VERSION=$VERSION \
    S6_VERBOSITY=1 \
    S6_BEHAVIOUR_IF_STAGE2_FAILS=2 \
    S6_KILL_GRACETIME=500 \
    LC_ALL=C.UTF-8

LABEL org.opencontainers.image.vendor="Nordic Institute for Interoperability Solutions (NIIS)" \
      org.opencontainers.image.title="Harmony eDelivery Access - Service Metadata Publisher" \
      org.opencontainers.image.description="Service Metadata Publisher for Harmony eDelivery Access, packaged with its Tomcat runtime, web application and utilities" \
      org.opencontainers.image.licenses="EUPL-1.2" \
      org.opencontainers.image.source="https://github.com/nordic-institute/harmony-smp" \
      org.opencontainers.image.version="$VERSION" \
      org.opencontainers.image.revision="${VCS_REVISION:-local}" \
      org.opencontainers.image.base.name="${BASE_IMAGE}" \
      org.niis.harmony.build-number="${BUILD_NUMBER:-0}"

RUN set -eux; \
    apt-get update -qq; \
    DEBIAN_FRONTEND=noninteractive apt-get install -qqy --no-install-recommends \
      ca-certificates \
      curl \
      grep \
      jq \
      mysql-client \
      openjdk-21-jre-headless \
      sed \
      tzdata; \
    groupadd --gid "$SMP_GID" harmony-smp; \
    useradd --system --uid "$SMP_UID" --gid "$SMP_GID" harmony-smp; \
    rm -rf /var/lib/apt/lists/* /var/log/* /var/tmp/*

ADD vendor-archives/s6-overlay-noarch.tar.xz /
ADD vendor-archives/s6-overlay-${TARGETARCH}.tar.xz /
COPY etc/s6-overlay/ /etc/s6-overlay/
COPY etc/harmony-smp/ /etc/harmony-smp/
COPY usr/ /usr/

RUN set -eux; \
    chmod -R a+rX /usr/lib/harmony-smp/tomcat; \
    install -d -m 0750 -o harmony-smp -g harmony-smp \
      /var/lib/harmony-smp \
      /var/lib/harmony-smp/security \
      /var/lib/harmony-smp/locales \
      /var/log/harmony-smp; \
    install -d -m 0750 -o root -g harmony-smp \
      /usr/local/lib/harmony-smp \
      /usr/local/lib/harmony-smp/extensions \
      /usr/local/lib/harmony-smp/extensions/lib; \
    chown harmony-smp:harmony-smp /etc/s6-overlay/s6-rc.d/svc-harmonysmp/timeout-kill; \
    install -d -o harmony-smp -g harmony-smp /run

USER harmony-smp

ENTRYPOINT ["/usr/lib/harmony-smp/bin/harmony-entrypoint"]
CMD []

STOPSIGNAL SIGTERM

HEALTHCHECK --start-period=300s --interval=30s --timeout=5s --retries=3 \
  CMD ["/usr/lib/harmony-smp/bin/harmony-health"]
