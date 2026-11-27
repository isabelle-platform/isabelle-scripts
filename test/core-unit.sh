#!/bin/bash
# Isabelle project
# Fast, hermetic test of install_core_unit (lib_header.sh): the core's unit is
# written for this installation with its priority, systemd is reloaded only
# when the unit changed, and a second run changes nothing. No root, no
# systemd: SYSTEMD_DIR and SYSTEMCTL point elsewhere.

set -u

SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
SRC="${SELF_DIR}/.."

fails=0
check() { # desc, expected, actual
	if [ "$2" = "$3" ] ; then
		echo "ok   - $1"
	else
		echo "FAIL - $1"
		echo "       expected: [$2]"
		echo "       actual:   [$3]"
		fails=$((fails + 1))
	fi
}

root="$(mktemp -d)"
trap 'rm -rf "${root}"' EXIT
inst="${root}/opt/zine"
mkdir -p "${inst}/data/raw" "${inst}/distr/core" "${inst}/scripts/service" "${root}/units"
echo zine > "${inst}/.flavour"
touch "${inst}/scripts/.in_release"
cp "${SRC}/lib_header.sh" "${inst}/scripts/"
cp "${SRC}/service/isabelle.service" "${inst}/scripts/service/"
calls="${root}/calls"
cat > "${root}/systemctl" <<SH
#!/bin/bash
echo "\$*" >> "${calls}"
SH
chmod +x "${root}/systemctl"

run() {
	( cd "${inst}/scripts" && TOP_DIR="${inst}/scripts" SYSTEMD_DIR="${root}/units" \
		SYSTEMCTL="${root}/systemctl" bash -c '. ./lib_header.sh && install_core_unit' )
}

run
unit="${root}/units/isabelle-zine.service"
real_inst="$(cd "${inst}" && pwd -P)"
check "the unit is written" "yes" "$([ -f "${unit}" ] && echo yes)"
check "it runs this installation's run.sh" \
	"ExecStart=${real_inst}/scripts/run.sh" "$(grep '^ExecStart=' "${unit}")"
check "it may write this installation" \
	"ReadWritePaths=${real_inst}" "$(grep '^ReadWritePaths=' "${unit}")"
check "the core goes first for CPU" "CPUWeight=1000" "$(grep '^CPUWeight=' "${unit}")"
check "and for IO" "IOWeight=1000" "$(grep '^IOWeight=' "${unit}")"
check "a little above normal niceness" "Nice=-5" "$(grep '^Nice=' "${unit}")"
check "and the OOM killer takes it last" "OOMScoreAdjust=-900" "$(grep '^OOMScoreAdjust=' "${unit}")"
check "not realtime" "RestrictRealtime=yes" "$(grep '^RestrictRealtime=' "${unit}")"
check "no placeholder is left" "" "$(grep -o '<[a-z_]*>' "${unit}")"
check "systemd is reloaded for a new unit" "daemon-reload" "$(cat "${calls}")"

: > "${calls}"
run
check "an unchanged unit is left alone, without a reload" "" "$(cat "${calls}")"

# An older unit, as a host deployed before the priority existed has.
grep -v '^CPUWeight=' "${unit}" > "${unit}.old" && mv "${unit}.old" "${unit}"
: > "${calls}"
run
check "an older unit is brought up to date" "CPUWeight=1000" "$(grep '^CPUWeight=' "${unit}")"
check "and systemd reloaded" "daemon-reload" "$(cat "${calls}")"

[ ${fails} -eq 0 ] && echo "all passed" || { echo "${fails} failed"; exit 1; }
