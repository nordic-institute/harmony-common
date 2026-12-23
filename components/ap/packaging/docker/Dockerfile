ARG BASE_IMAGE=ubuntu:24.04

FROM ${BASE_IMAGE}

ARG BASE_IMAGE
ARG TARGETARCH
ARG VERSION
ARG VCS_REVISION
ARG BUILD_NUMBER
ARG AP_UID="999"
ARG AP_GID="999"

ENV PS1="$(whoami)@$(hostname):$(pwd)\\$ " \
    HARMONY_COMPONENT_LABEL="Access Point" \
    HARMONY_VERSION=$VERSION \
    S6_VERBOSITY=1 \
    S6_BEHAVIOUR_IF_STAGE2_FAILS=2 \
    S6_KILL_GRACETIME=500 \
    LC_ALL=C.UTF-8

LABEL org.opencontainers.image.vendor="Nordic Institute for Interoperability Solutions (NIIS)" \
      org.opencontainers.image.title="Harmony eDelivery Access - Access Point" \
      org.opencontainers.image.description="Access Point service for Harmony eDelivery Access, packaged with its Tomcat runtime, web application and utilities" \
      org.opencontainers.image.licenses="EUPL-1.2" \
      org.opencontainers.image.source="https://github.com/nordic-institute/harmony-access-point" \
      org.opencontainers.image.documentation="https://github.com/nordic-institute/harmony-common/blob/main/doc/harmony-ap_docker_installation_guide.md" \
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
      openssl \
      sed \
      tzdata; \
    groupadd --gid "$AP_GID" harmony-ap; \
    useradd --system --uid "$AP_UID" --gid "$AP_GID" harmony-ap; \
    rm -rf /var/lib/apt/lists/* /var/log/* /var/tmp/*

ADD vendor-archives/s6-overlay-noarch.tar.xz /
ADD vendor-archives/s6-overlay-${TARGETARCH}.tar.xz /
COPY etc/s6-overlay/ /etc/s6-overlay/
COPY etc/harmony-ap/ /etc/harmony-ap/
COPY usr/ /usr/

RUN set -eux; \
    chmod -R a+rX /usr/lib/harmony-ap/tomcat; \
    chmod 0644 /usr/share/harmony-ap/plugins/lib/ws-plugin.jar; \
    install -d -m 0750 -o harmony-ap -g harmony-ap /etc/harmony-ap/policies; \
    install -d -m 0750 -o harmony-ap -g harmony-ap \
      /var/lib/harmony-ap \
      /var/lib/harmony-ap/security \
      /var/lib/harmony-ap/earchive \
      /var/log/harmony-ap; \
    install -d -m 0750 -o root -g harmony-ap \
      /usr/local/lib/harmony-ap \
      /usr/local/lib/harmony-ap/plugins \
      /usr/local/lib/harmony-ap/plugins/lib \
      /usr/local/lib/harmony-ap/extensions \
      /usr/local/lib/harmony-ap/extensions/lib; \
    chown harmony-ap:harmony-ap /etc/s6-overlay/s6-rc.d/svc-harmonyap/timeout-kill; \
    install -d -o harmony-ap -g harmony-ap /run

USER harmony-ap

ENTRYPOINT ["/usr/lib/harmony-ap/bin/harmony-entrypoint"]
CMD []

STOPSIGNAL SIGTERM

HEALTHCHECK --start-period=300s --interval=30s --timeout=5s --retries=3 \
  CMD ["/usr/lib/harmony-ap/bin/harmony-health"]
