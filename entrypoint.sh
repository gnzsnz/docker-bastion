#!/usr/bin/env bash
###############################################################################
# entrypoint.sh
#
# sshd bastion
#
# entrypoint script for sshd bastion docker image. it starts sshd by default,
# takes '-o' sshd option parameters. or run a command in container, ex:
# docker run -it gnzsnz/bastion bash
# at start it refuses to run when SSH_MODE differs from the provisioned mode.
# the banner file follows the mode.
#
###############################################################################

set -e

DAEMON=sshd
PROVISON=/etc/ssh/provisioned_hash
LEGACY_PROVISION=/etc/ssh/bastion_provisioned_hash
MODE_FILE=/etc/ssh/ssh_mode
BANNER_FILE=/bastion_banner.txt
declare -a SSHD_OPT

stop() {
	echo "> Received SIGINT or SIGTERM. Shutting down $DAEMON"
	# Get PID
	local pid
	pid=$(cat /var/run/$DAEMON.pid)
	# Set TERM
	kill -SIGTERM "${pid}"
	# Wait for exit
	wait "${pid}"
	# All done.
	echo "> Done... $?"
}

check_provision() {
	# deployments provisioned by older images only have the legacy manifest
	if [ ! -f "$PROVISON" ] && [ -f "$LEGACY_PROVISION" ]; then
		PROVISON=$LEGACY_PROVISION
	fi

	if [ ! -f $PROVISON ]; then
		echo "> Container not provisioned."
		exit 1
	elif sha256sum -c $PROVISON; then
		echo "> 🔑 checksum valid."
	else
		echo "> checksum FAILED. 🔒 exiting ..."
		echo "> You might want to provision your data/ dir
    docker run -it --rm --env-file .env \
      -v $PWD/data:/data \
      gnzsnz/bastion /provision.sh
    "
		exit 1
	fi
}

check_dropins() {
	# sha256sum -c only checks listed files, but Include loads every *.conf
	if [ "$PROVISON" == "$LEGACY_PROVISION" ]; then
		echo "> legacy manifest, drop-in list not checked"
		return
	fi

	local on_disk listed
	on_disk=$(compgen -G '/etc/ssh/sshd_config.d/*.conf' | sort || true)
	listed=$(awk '{print $2}' "$PROVISON" |
		grep -E '^/etc/ssh/sshd_config\.d/[^/]*\.conf$' | sort || true)
	if [ "$on_disk" != "$listed" ]; then
		echo "> sshd_config.d drop-ins differ from the provisioned list. 🔒 exiting ..."
		diff <(echo "$listed") <(echo "$on_disk") || true
		exit 1
	fi
}

check_mode() {
	local mode=bastion
	if [ -f "$MODE_FILE" ]; then
		read -r mode <"$MODE_FILE" || true
	fi
	SSH_MODE="${SSH_MODE:-bastion}"
	if [ "$SSH_MODE" != "$mode" ]; then
		echo "> SSH_MODE $SSH_MODE does not match provisioned mode $mode. Provision a new empty data dir for mode $SSH_MODE. 🔒 exiting ..."
		exit 1
	fi
	echo "> SSH mode: $mode"
	BANNER_FILE="/${mode}_banner.txt"
	if [ "$mode" == "sftp" ] && [ ! -d /jail ]; then
		echo "> /jail is missing. Mount data/jail at /jail. 🔒 exiting ..."
		exit 1
	fi
	if [ "$mode" == "bastion" ] && [ -e /jail ]; then
		echo "> /jail is present but provisioned mode is bastion. Remove the jail mount. 🔒 exiting ..."
		exit 1
	fi
	if [ -f /etc/ssh/sshd_config.d/bastion.conf ] && [ -f /etc/ssh/sshd_config.d/sftp.conf ]; then
		echo "> sshd_config.d holds both bastion and sftp policies. Re-provision a clean data dir. 🔒 exiting ..."
		exit 1
	fi
	if [ "$mode" == "bastion" ] && [ -f /etc/ssh/sshd_config.d/sftp.conf ]; then
		echo "> sftp policy is present but provisioned mode is bastion. Re-provision a clean data dir. 🔒 exiting ..."
		exit 1
	fi
	if [ "$mode" == "sftp" ] && [ -f /etc/ssh/sshd_config.d/bastion.conf ]; then
		echo "> bastion policy is present but provisioned mode is sftp. Re-provision a clean data dir. 🔒 exiting ..."
		exit 1
	fi
}

bastion_banner() {
	# show banner
	if [ "$BANNER_ENABLED" == "yes" ]; then
		SSHD_OPT+=("-o Banner=$BANNER_FILE")
		echo "> Banner enabled"
		cat "$BANNER_FILE"
	else
		echo "> Banner disabled"
	fi
}

set_totp() {
	#
	# set TOTP sshd paramenters in variable SSHD_OPT
	#
	if [ "$TOTP_ENABLED" == "yes" ]; then
		declare -a SSHD_TOTP
		SSHD_TOTP+=('-o KbdInteractiveAuthentication=yes')
		SSHD_TOTP+=('-o AuthenticationMethods=publickey,keyboard-interactive')
		SSHD_TOTP+=('-o UsePAM=yes')
		SSHD_OPT+=("${SSHD_TOTP[@]}")
		echo "> TOTP ⌛🔑 enabled"
	else
		echo "> TOTP ⌛🔑 disabled"
	fi
}

set_CA() {
	#
	# set CA parameters in SSHD_OPT variable
	#
	if [ "$CA_ENABLED" == "yes" ]; then
		declare -a SSHD_CA
		# set host certificate
		[ ! -f "$SSHD_HOST_CERT" ] && SSHD_HOST_CERT='/etc/ssh/ssh_host_ed25519_key-cert.pub'
		SSHD_CA+=("-o HostCertificate=$SSHD_HOST_CERT")
		# set user CA public key
		[ ! -f "$SSHD_USER_CA" ] && SSHD_USER_CA='/etc/ssh/user_ca.pub'
		SSHD_CA+=("-o TrustedUserCAKeys=$SSHD_USER_CA")

		# add to SSHD options
		SSHD_OPT+=("${SSHD_CA[@]}")
		echo "> SSH CA 🔏 enabled"
	else
		echo "> SSH CA 🔏 disabled"
	fi
}

commmon_start() {
	check_provision
	check_dropins
	check_mode
	set_totp
	set_CA
	bastion_banner
	lslogins
}

echo "> SSH Bastion 🐡🏯"
echo "> Running $*"
if [ "$(basename "$1" 2>/dev/null)" == "$DAEMON" ]; then
	commmon_start
	echo "> Starting $* ... ${SSHD_OPT[*]}"
	trap stop SIGINT SIGTERM
	"$@" "${SSHD_OPT[@]}" &
	pid="$!"
	echo "> $DAEMON pid: $pid"
	wait "${pid}"
	exit $?
elif echo "$*" | grep ^-o; then
	# accept parameters from command line or compose
	commmon_start
	echo "> Starting $* ... ${SSHD_OPT[*]}"
	trap stop SIGINT SIGTERM
	/usr/sbin/sshd -D -e "$@" "${SSHD_OPT[@]}" &
	pid="$!"
	echo "> $DAEMON pid: $pid"
	wait "${pid}"
	exit $?
else
	# run command from docker run
	exec "$@"
fi
