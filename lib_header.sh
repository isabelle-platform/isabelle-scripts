#!/bin/bash
# Isabelle project
# This is a common library for different scripts.

function fail() {
	echo $@ >&2
	exit 1
}

if [ ! -f ${TOP_DIR}/.in_release ] ; then
	fail "Not in release!"
fi

DISTR_DIR="${TOP_DIR}/.."

if [ ! -d "${DISTR_DIR}/data" ] || [ ! -d "${DISTR_DIR}/distr" ] || [ ! -f "${DISTR_DIR}/.flavour" ] ; then
	fail "Doesn't look like distribution directory"
fi

flavour="$(cat ${DISTR_DIR}/.flavour 2> /dev/null)"
db_port="$(cat ${DISTR_DIR}/.db_port 2> /dev/null)"
core_port="$(cat ${DISTR_DIR}/.core_port 2> /dev/null)"
pub_fqdn="$(cat ${DISTR_DIR}/.pub_fqdn 2> /dev/null)"
pub_url="$(cat ${DISTR_DIR}/.pub_url 2> /dev/null)"
cert_owner="$(cat ${DISTR_DIR}/.cert_owner 2> /dev/null)"
srv_port="$(cat ${DISTR_DIR}/.srv_port 2> /dev/null)"
machine_type="$(cat ${DISTR_DIR}/.machine_type 2> /dev/null)"
server_type="$(cat ${DISTR_DIR}/.server_type 2> /dev/null)"
no_cert="$(cat ${DISTR_DIR}/.no_cert 2> /dev/null)"
no_fw="$(cat ${DISTR_DIR}/.no_fw 2> /dev/null)"
no_harden="$(cat ${DISTR_DIR}/.no_harden 2> /dev/null)"
harden_trust="$(cat ${DISTR_DIR}/.harden_trust 2> /dev/null)"
db="$(cat ${DISTR_DIR}/.db 2> /dev/null)"
cookie_http_insecure="$(cat ${DISTR_DIR}/.cookie_http_insecure 2> /dev/null)"
no_serve_root="$(cat ${DISTR_DIR}/.no_serve_root 2> /dev/null)"
# One origin per line; see `configure.sh --cors-origin`.
cors_origins="$(cat ${DISTR_DIR}/.cors_origins 2> /dev/null)"

if [ "$db_port" == "" ] ; then
	db_port="27017"
fi

if [ "$core_port" == "" ] ; then
	core_port="8090"
fi

if [ "$pub_fqdn" == "" ] ; then
	pub_fqdn="localhost"
fi

if [ "$pub_url" == "" ] ; then
	pub_url="http://localhost:${core_port}"
fi

if [ "$srv_port" == "" ] ; then
	srv_port="80"
fi

if [ "${machine_type}" == "" ] ; then
	machine_type=""
fi

if [ "${server_type}" == "" ] ; then
	server_type="nginx"
fi

# no_cert
# no_fw
# no_harden
# harden_trust

if [ "${db}" == "" ] ; then
	db="mongo"
fi

# cookie_http_insecure
# no_serve_root
# cors_origins

# Install the operator-provided `features.js` where the core reads it.
#
# What a host is allowed to do belongs to the installation, not to the
# release: two hosts running the same tarball may be entitled to different
# things, so the document comes from `configure.sh --features-file` and lives
# outside the tarball. The core reads it once at startup and never writes it,
# so this has to run before the service is (re)started, and again after an
# update unpacks a new tarball over `data/raw`.
#
# The contents are the flavour's business. This script neither knows nor
# checks which names mean anything; it checks only that the document is the
# shape the core can read, because a malformed one declares *nothing* and
# that failure would otherwise surface much later, as somebody being refused
# something they are entitled to.
#
# Nothing configured means nothing written. That is deliberate: an
# installation set up before this option existed keeps whatever `features.js`
# it already has, and `tar` leaves files the archive does not contain alone.
# The platform around an installation, as its operator sees it: how to reach
# what the platform runs for it (Bublik, say) and who it is to the services it
# draws on (the releases portal). None of it is the installation's users' to
# configure, so none of it lives in the settings they edit. Each provider keeps
# its own section as ${DISTR_DIR}/.platform-<section>.json - protostar writes
# `releases`, a flavour's extras `bublik` - kept across updates like .features;
# this assembles them into data/raw/platform.json, root-owned and readable by
# the core's group only, so not even the core can change it. Run after the
# extras hooks: they write sections of their own.
function install_platform() {
	local target="${DISTR_DIR}/data/raw/platform.json"
	local sources=( "${DISTR_DIR}"/.platform-*.json )

	[ -e "${sources[0]}" ] || return 0
	[ -d "${DISTR_DIR}/data/raw" ] || fail "No data/raw to install ${target} into"

	python3 - "${target}" "${sources[@]}" <<'PY' || fail "Cannot assemble ${target}"
import json, os, sys
target, sources = sys.argv[1], sys.argv[2:]
doc = {}
for path in sorted(sources):
    name = os.path.basename(path)[len(".platform-"):-len(".json")]
    with open(path) as f:
        section = json.load(f)
    if not isinstance(section, dict):
        sys.exit("%s is not a JSON object" % path)
    doc[name] = section
tmp = target + ".tmp"
with open(tmp, "w") as f:
    json.dump(doc, f, indent=2)
os.replace(tmp, target)
print("Platform: installed " + ", ".join(sorted(doc)))
PY

	chown root "${target}" 2> /dev/null || true
	chgrp --reference="${DISTR_DIR}/data/raw" "${target}" 2> /dev/null || true
	chmod 640 "${target}"
	return 0
}

# Give the core a home it can write to, with the user-level bin directory on
# PATH. Exports HOME and PATH when $1 (the home to use) can be created and
# written; otherwise leaves both untouched so the caller keeps whatever it had.
#
# The service runs as an unprivileged user whose own home (www-data's /var/www)
# belongs to root, under a sandbox that lets it write only inside the
# installation — so tools the core installs or runs for its users (the AI
# assistants' CLIs, their sign-ins and caches; git and ssh state) had nowhere
# to go, and every install failed. A home inside the installation fixes that
# and is kept across updates. Returns 0 either way: a missing home is not fatal,
# the core simply falls back to whatever HOME it inherited.
function setup_core_home() {
	local core_home="$1"
	if [ -n "${core_home}" ] && mkdir -p "${core_home}" 2> /dev/null && [ -w "${core_home}" ] ; then
		export HOME="${core_home}"
		export PATH="${HOME}/.local/bin:${PATH}"
	fi
	return 0
}

function install_features() {
	local source="${DISTR_DIR}/.features"
	local target="${DISTR_DIR}/data/raw/features.js"

	[ -f "${source}" ] || return 0
	[ -d "${DISTR_DIR}/data/raw" ] || fail "No data/raw to install ${target} into"

	# jq is one of the deploy dependencies, so this runs on a deployed host
	# and is skipped anywhere it is genuinely unavailable rather than turning
	# a missing tool into a failed update.
	if command -v jq > /dev/null 2>&1 ; then
		jq -e 'type == "object"' "${source}" > /dev/null 2>&1 ||
			fail "${source} is not a JSON object of feature name to descriptor"
	fi

	cp "${source}" "${target}" || fail "Cannot install ${target}"

	# The core reads this as the service user. An update writes it after the
	# tree has already been handed over, so match the directory rather than
	# leave one root-owned file behind in it.
	chown --reference="${DISTR_DIR}/data/raw" "${target}" 2> /dev/null || true

	echo "Features: installed $(jq -r 'keys | join(", ")' "${target}" 2> /dev/null || echo "${target}")"
	return 0
}

# Write the release's extra systemd units and tell systemd about them.
#
# A flavour ships its own services beside the core — bublik, multiverse — as
# unit templates in extras/systemd. `service.sh` starts and stops every one of
# them, but only by name: the unit file itself has to be in /lib/systemd/system
# first. Deploy always wrote them; an update did not, so a service that a new
# release introduced was never installed on a host that was deployed before
# it, and `service.sh start` answered "Unit ... not found" while the update
# reported success. Both now go through here.
#
# Every unit is rewritten, not only the new ones: a release may change a unit
# it already shipped, and a host should run the one its release describes.
# Enabled too, so it comes back after a reboot. Starting is the caller's
# business — deploy restarts each one, an update starts them all with the core.
function install_extra_units() {
	[ -d "${TOP_DIR}/extras/systemd" ] || return 0
	command -v systemctl > /dev/null 2>&1 || return 0

	local distr_dir_norm
	local top_dir_norm
	distr_dir_norm="$(cd "${DISTR_DIR}" && pwd -P)"
	top_dir_norm="$(cd "${TOP_DIR}" && pwd -P)"

	local distr_dir_esc="$(echo ${distr_dir_norm} | sed 's/\//\\\//g')"
	local top_dir_esc="$(echo ${top_dir_norm} | sed 's/\//\\\//g')"
	local pub_fqdn_esc="$(echo ${pub_fqdn} | sed 's/\//\\\//g')"
	local flavour_esc="$(echo ${flavour} | sed 's/\//\\\//g')"

	local unit_src
	local unit_name
	for unit_src in "${TOP_DIR}"/extras/systemd/*.service ; do
		[ -f "${unit_src}" ] || continue
		unit_name="$(basename "${unit_src}")"
		sed -e "s/<distr_dir>/${distr_dir_esc}/g" \
		    -e "s/<top_dir>/${top_dir_esc}/g" \
		    -e "s/<pub_fqdn>/${pub_fqdn_esc}/g" \
		    -e "s/<flavour>/${flavour_esc}/g" \
		    "${unit_src}" > "/lib/systemd/system/${unit_name}" ||
			fail "Cannot write /lib/systemd/system/${unit_name}"
	done

	systemctl daemon-reload

	for unit_src in "${TOP_DIR}"/extras/systemd/*.service ; do
		[ -f "${unit_src}" ] || continue
		systemctl enable "$(basename "${unit_src}")"
	done
	return 0
}

# Write the core's own unit from service/isabelle.service.
#
# Run by deploy and on every service start, like the extra units: an update
# runs the update.sh that was on the host before it, but service.sh comes from
# the release just unpacked, so a release that changes the core's unit (its
# sandboxing, its priority) reaches the hosts already running without anyone
# redeploying them. Only reloads systemd when the unit actually changed.
#
# SYSTEMD_DIR and SYSTEMCTL are for the test (test/core-unit.sh).
function install_core_unit() {
	local systemd_dir="${SYSTEMD_DIR:-/lib/systemd/system}"
	local systemctl_cmd="${SYSTEMCTL:-systemctl}"
	[ -n "${SYSTEMCTL:-}" ] || command -v systemctl > /dev/null 2>&1 || return 0
	[ -f "${TOP_DIR}/service/isabelle.service" ] || return 0

	local run_script_esc
	local distr_dir_esc
	run_script_esc="$(echo "$(cd "${DISTR_DIR}/scripts" && pwd -P)/run.sh" | sed 's/\//\\\//g')"
	distr_dir_esc="$(echo "$(cd "${DISTR_DIR}" && pwd -P)" | sed 's/\//\\\//g')"

	local unit="${systemd_dir}/isabelle-${flavour}.service"
	local new="${unit}.new"
	sed -e "s/<run_script>/${run_script_esc}/g" \
	    -e "s/<distr_dir>/${distr_dir_esc}/g" \
	    -e "s/<flavour>/${flavour}/g" \
	    "${TOP_DIR}/service/isabelle.service" > "${new}" ||
		fail "Cannot write ${new}"
	if cmp -s "${new}" "${unit}" ; then
		rm -f "${new}"
		return 0
	fi
	mv -f "${new}" "${unit}" || fail "Cannot write ${unit}"
	${systemctl_cmd} daemon-reload
	return 0
}

# Harden the host: security updates, sshd, fail2ban, Docker's published ports.
# See harden.sh for what and why.
#
# Run by deploy and on every service start, so a release that changes it
# reaches the hosts already running without anyone having to redeploy them.
# Never fatal: a host that could not be hardened this time still has to come
# back up, and the next start tries again.
#
# `--no-fw` says the host's network is somebody else's to manage — a
# developer's machine, a host fenced from outside — and that covers this too.
function install_hardening() {
	if [ "${no_fw}" != "" ] || [ "${no_harden}" != "" ] ; then
		return 0
	fi
	[ -x "${TOP_DIR}/harden.sh" ] || return 0
	command -v systemctl > /dev/null 2>&1 || return 0

	local args=()
	local addr
	for addr in ${harden_trust} ; do
		args+=(--trust "${addr}")
	done

	"${TOP_DIR}/harden.sh" "${args[@]}" ||
		echo "WARNING: the host is not fully hardened; see above. The next start tries again." >&2
	return 0
}
