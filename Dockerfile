ARG BASE_VERSION=resolute
FROM ubuntu:${BASE_VERSION}

ARG BASE_VERSION
ARG APT_PROXY
ARG IMAGE_VERSION
ARG DEBIAN_FRONTEND=noninteractive

SHELL ["/bin/bash", "-o", "pipefail", "-c"]
# hadolint ignore=DL3008,SC2028
RUN if [ -n "$APT_PROXY" ]; then \
      echo 'Acquire::http { Proxy "'$APT_PROXY'"; }'  \
      | tee /etc/apt/apt.conf.d/01proxy \
    ;fi && \
    apt-get update && \
    apt-get upgrade -yq && \
    apt-get install --no-install-recommends -y \
    openssh-server libpam-google-authenticator qrencode && \
    ( [ "${BASE_VERSION}" = "resolute" ] && apt-get install --no-install-recommends -y util-linux-extra || true ) &&\
    rm -rf /var/lib/apt/lists/* && \
    mkdir -p /run/sshd && \
    if id ubuntu; then \
      userdel -rf ubuntu \
    ;fi && \
    groupadd -g 59999 ssh-bastion && \
    groupadd -g 59998 sftponly && \
    cp /etc/ssh/sshd_config /etc/ssh/sshd_config-dist && \
    awk '$5 >= 3071' /etc/ssh/moduli > /etc/ssh/moduli.secure && \
    mv /etc/ssh/moduli.secure /etc/ssh/moduli && \
    cp /etc/pam.d/sshd /etc/pam.d/sshd.back && \
    grep -v "include common-auth" /etc/pam.d/sshd.back > /etc/pam.d/sshd && \
    echo -e "# TOTP\nauth required pam_google_authenticator.so nullok\nauth"\
    "required pam_permit.so" >> /etc/pam.d/sshd && \
    rm /etc/ssh/ssh_host_*key*

COPY sshd_config /etc/ssh/
COPY sshd_config.d/ /usr/share/bastion/sshd_config.d/
COPY entrypoint.sh /
COPY provision.sh /
COPY bastion_banner.txt /
COPY sftp_banner.txt /

# hadolint ignore=DL3025
HEALTHCHECK --interval=30m --timeout=15s --start-period=10s \
  CMD timeout 1 bash -c '</dev/tcp/0.0.0.0/22' && echo "SSH Bastion running" || { echo "Port closed or connection timeout"; exit 1; }

ENTRYPOINT ["/entrypoint.sh"]
CMD ["/usr/sbin/sshd", "-D", "-e"]

LABEL org.opencontainers.image.source=https://github.com/gnzsnz/docker-bastion.git
LABEL org.opencontainers.image.url=https://hub.docker.com/r/gnzsnz/bastion
LABEL org.opencontainers.image.description="OpenSSH Bastion container"
LABEL org.opencontainers.image.licenses=Apache-2.0
LABEL org.opencontainers.image.version=${IMAGE_VERSION}-${BASE_VERSION}
