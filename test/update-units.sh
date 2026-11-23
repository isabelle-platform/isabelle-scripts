#!/bin/bash
# Isabelle project
# Fast, hermetic test of update-units.sh: the units the platform's update
# button needs are written for this installation and switched on, a stale
# request is cleared first, and running it twice is the same as once. No root,
# no systemd: SYSTEMD_DIR and SYSTEMCTL point elsewhere.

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
inst="${root}/opt/proteos"
mkdir -p "${inst}/data/raw/platform" "${inst}/distr/core" "${inst}/scripts/service" "${root}/units"
echo proteos > "${inst}/.flavour"
touch "${inst}/scripts/.in_release"
cp "${SRC}/update-units.sh" "${SRC}/lib_header.sh" "${inst}/scripts/"
cp "${SRC}/service/isabelle-update.service" "${SRC}/service/isabelle-update.path" "${inst}/scripts/service/"
calls="${root}/calls"
cat > "${root}/systemctl" <<SH
#!/bin/bash
echo "\$*" >> "${calls}"
SH
chmod +x "${root}/systemctl"

# A request left from when nothing was watching.
echo "version=main-1" > "${inst}/data/raw/platform/update-request"

run() { SYSTEMD_DIR="${root}/units" SYSTEMCTL="${root}/systemctl" "${inst}/scripts/update-units.sh"; }

run
check "it succeeds" "0" "$?"
real="$(cd "${inst}" && pwd -P)"
path="${root}/units/isabelle-update-proteos.path"
svc="${root}/units/isabelle-update-proteos.service"
check "the path unit watches this installation's request" \
	"PathExists=${real}/data/raw/platform/update-request" "$(grep '^PathExists=' "${path}")"
check "the path unit starts this flavour's service" \
	"Unit=isabelle-update-proteos.service" "$(grep '^Unit=' "${path}")"
check "the service runs this installation's runner" \
	"ExecStart=${real}/scripts/update-runner.sh" "$(grep '^ExecStart=' "${svc}")"
check "no placeholder is left" "0" "$(cat "${path}" "${svc}" | grep -c '<[a-z_]*>')"
check "the stale request is gone" "no" "$([ -e "${inst}/data/raw/platform/update-request" ] && echo yes || echo no)"
check "systemd is reloaded, then the watch switched on" \
	"daemon-reload|enable --now isabelle-update-proteos.path" "$(paste -sd'|' "${calls}")"

# Twice is the same as once.
before="$(cat "${path}" "${svc}" | md5sum 2> /dev/null || cat "${path}" "${svc}" | md5)"
run
after="$(cat "${path}" "${svc}" | md5sum 2> /dev/null || cat "${path}" "${svc}" | md5)"
check "a second run writes the same units" "${before}" "${after}"

# Without its templates it says so, and writes nothing.
rm -f "${root}/units/"*
rm "${inst}/scripts/service/isabelle-update.path"
run 2> /dev/null
check "no templates: it fails" "1" "$?"
check "no templates: nothing written" "0" "$(ls "${root}/units" | wc -l | tr -d ' ')"

[ "${fails}" -eq 0 ] && echo "all passed" || echo "${fails} failed"
exit "${fails}"
