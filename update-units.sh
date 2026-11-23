#!/bin/bash
# Isabelle project
#
# Install the units that let the platform update itself, and switch them on.
#
# The core cannot stop its own service or replace the distribution, and must
# not be able to: it is the part of the system that answers the internet. What
# it can do is write a request file. `isabelle-update-<flavour>.path` notices
# the file and starts `isabelle-update-<flavour>.service`, which runs
# update-runner.sh as root; the runner checks the request before using it.
#
# Run by deploy.sh on a new installation and by update.sh on every update, so
# an installation made before these units existed gets them with its next
# update rather than never. Running it again changes nothing.
#
# A request already lying there is removed before the watch is switched on:
# the path unit fires on the file existing, and a request left from a moment
# when nothing was watching would start an update the moment this finishes,
# long after anybody asked for it.
#
# SYSTEMD_DIR and SYSTEMCTL are for the test (test/update-units.sh).

TOP_DIR="$(cd "$(dirname "$(which "$0")")" ; pwd -P)"
cd "${TOP_DIR}"

. ./lib_header.sh

systemd_dir="${SYSTEMD_DIR:-/lib/systemd/system}"
systemctl_cmd="${SYSTEMCTL:-systemctl}"

[ -n "${flavour}" ] || fail "update-units: no flavour in ${DISTR_DIR}/.flavour"
[ -f service/isabelle-update.service ] && [ -f service/isabelle-update.path ] \
	|| fail "update-units: the unit templates are not in ${TOP_DIR}/service"

distr_dir_esc="$(echo "$(cd "${DISTR_DIR}" && pwd -P)" | sed 's/\//\\\//g')"
top_dir_esc="$(echo "${TOP_DIR}" | sed 's/\//\\\//g')"

sed -e "s/<top_dir>/${top_dir_esc}/g" -e "s/<flavour>/${flavour}/g" \
	service/isabelle-update.service > "${systemd_dir}/isabelle-update-${flavour}.service" \
	|| fail "update-units: could not write the service unit"
sed -e "s/<distr_dir>/${distr_dir_esc}/g" -e "s/<flavour>/${flavour}/g" \
	service/isabelle-update.path > "${systemd_dir}/isabelle-update-${flavour}.path" \
	|| fail "update-units: could not write the path unit"

rm -f "${DISTR_DIR}/data/raw/platform/update-request"

${systemctl_cmd} daemon-reload || fail "update-units: daemon-reload failed"
${systemctl_cmd} enable --now "isabelle-update-${flavour}.path" \
	|| fail "update-units: could not switch on isabelle-update-${flavour}.path"
