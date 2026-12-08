ARG BASE_VERSION=resolute
FROM ubuntu:${BASE_VERSION}

ARG BASE_VERSION=resolute
ARG USER_ID=1000
ARG USER_GID=1000
ARG USER=bastion
ARG APT_PROXY=
ARG DEBIAN_FRONTEND=noninteractive

SHELL ["/bin/bash", "-o", "pipefail", "-c"]
# hadolint ignore=DL3008
RUN if [ -n "${APT_PROXY}" ]; then \
      echo 'Acquire::http { Proxy "'${APT_PROXY}'"; }'  \
      | tee /etc/apt/apt.conf.d/01proxy \
    ;fi && \
    apt-get update && \
    apt-get install -y \
      --no-install-recommends openssh-server openssh-client && \
    rm -rf /var/lib/apt/lists/* && \
    mkdir -p /run/sshd && \
    cp /etc/ssh/sshd_config /etc/ssh/sshd_config-dist && \
    awk '$5 >= 3071' /etc/ssh/moduli > /etc/ssh/moduli.secure && \
    mv /etc/ssh/moduli.secure /etc/ssh/moduli && \
    if id ubuntu; then \
      userdel -rf ubuntu \
    ;fi && \
    groupadd --gid "${USER_GID}" "${USER}" && \
    adduser --quiet --disabled-password --shell /bin/bash --uid ${USER_ID} \
      --gid ${USER_GID} ${USER} && \
    echo "${USER} ALL=(ALL) NOPASSWD:ALL" | tee -a /etc/sudoers && \
    mkdir /home/${USER}/.ssh && \
    ssh-keygen -N "" -t rsa -f /home/${USER}/.ssh/id_rsa && \
    ssh-keygen -N "" -t ed25519 -f /home/${USER}/.ssh/id_ed25519 && \
    cat /home/${USER}/.ssh/id_rsa.pub >> /home/${USER}/.ssh/authorized_keys && \
    cat /home/${USER}/.ssh/id_ed25519.pub >> /home/${USER}/.ssh/authorized_keys && \
    chown ${USER}:${USER} /home/${USER}/.ssh/id_* && \
    chown ${USER}:${USER} /home/${USER}/.ssh/authorized_keys

VOLUME ["/home/${USER}/.ssh"]

CMD ["/usr/sbin/sshd", "-D", "-e" , "-o", "LogLevel=VERBOSE"]
