#!/bin/bash
# Isabelle project
# This script controls the service associated with the backend.
TOP_DIR="$(cd "$(dirname "$(which "$0")")" ; pwd -P)"
cd "${TOP_DIR}"

. ./lib_header.sh

action="$1"
service_name="isabelle-${flavour}"

# Starting is where a release's extra units are put in place, rather than in
# update.sh: an update runs the update.sh that was on the host before it,
# which knows nothing of what the new release changed, while this script is
# a fresh process of the release just unpacked. So a service a release
# introduces is installed on the very update that brings it.
#
# Hardening is put in place here too, for the same reason: it is how a
# release that changes harden.sh reaches the hosts already running.
case "${action}" in
	start|restart)
		install_core_unit
		install_extra_units
		install_hardening
		;;
esac

systemctl "${action}" "${service_name}"

if [ -d extras/systemd ] ; then
	for unit_src in extras/systemd/*.service ; do
		[ -f "${unit_src}" ] || continue
		unit_name="$(basename "${unit_src}")"
		systemctl "${action}" "${unit_name}"
	done
fi

if [ -d extras/service ] ; then
	for file in $(ls extras/service/*) ; do
		TOP_DIR="${TOP_DIR}" "$file" "${action}"
	done
fi

exit "$?"
