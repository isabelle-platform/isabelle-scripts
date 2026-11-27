#!/bin/bash
# Isabelle project
# This script initializes Isabelle setup and puts configuration
# to files that are easily accessible by other scripts
TOP_DIR="$(cd "$(dirname "$(which "$0")")" ; pwd -P)"
cd "${TOP_DIR}"

. ./lib_header.sh

# Set once the first --cors-origin of this run has truncated .cors_origins.
cors_origins_reset=""

# The Portal self-update channel, for a self-hosted install. Accumulated across
# the flag loop (either order) and written once below, because the token and
# the URL make a single JSON section.
portal_token=""
portal_url=""

while test -n "$1" ; do
    case $1 in
        --flavour)
            echo "$2" > "${DISTR_DIR}/.flavour"
            shift 1
            ;;
        --db)
            echo "$2" > "${DISTR_DIR}/.db"
            shift 1
            ;;
        --db-port)
            echo "$2" > "${DISTR_DIR}/.db_port"
            shift 1
            ;;
        --core-port)
            echo "$2" > "${DISTR_DIR}/.core_port"
            shift 1
            ;;
        --pub-fqdn)
            echo "$2" > "${DISTR_DIR}/.pub_fqdn"
            shift 1
            ;;
        --pub-url)
            echo "$2" > "${DISTR_DIR}/.pub_url"
            shift 1
            ;;
        --cert-owner)
            echo "$2" > "${DISTR_DIR}/.cert_owner"
            shift 1
            ;;
        --srv-port)
            echo "$2" > "${DISTR_DIR}/.srv_port"
            shift 1
            ;;
        --machine-type)
            echo "$2" > "${DISTR_DIR}/.machine_type"
            shift 1
            ;;
        --server-type)
            echo "$2" > "${DISTR_DIR}/.server_type"
            shift 1
            ;;
        --no-cert)
            echo "$2" > "${DISTR_DIR}/.no_cert"
            shift 1
            ;;
        --no-fw)
            echo "$2" > "${DISTR_DIR}/.no_fw"
            shift 1
            ;;
        --no-harden)
            # Leave the host's sshd, fail2ban, updates and Docker rules alone
            # (see harden.sh). --no-fw implies it.
            echo "$2" > "${DISTR_DIR}/.no_harden"
            shift 1
            ;;
        --harden-trust)
            # Addresses fail2ban never bans: the hosts that manage this one.
            # Space-separated; each is an address or a CIDR.
            echo "$2" > "${DISTR_DIR}/.harden_trust"
            shift 1
            ;;
        --cookie-http-insecure)
            echo "$2" > "${DISTR_DIR}/.cookie_http_insecure"
            shift 1
            ;;
        --cors-origin)
            # Extra browser origins allowed to call the API, beyond the one
            # derived from --pub-url — e.g. a public site whose forms post to
            # this installation. Repeat the flag for several. The first one in
            # a run replaces the stored list, so re-running configure.sh with
            # the full list is idempotent; `--cors-origin ""` clears it.
            if [ -z "${cors_origins_reset}" ] ; then
                : > "${DISTR_DIR}/.cors_origins"
                cors_origins_reset=1
            fi
            if [ -n "$2" ] ; then
                echo "$2" >> "${DISTR_DIR}/.cors_origins"
            fi
            shift 1
            ;;
        --no-serve-root)
            echo "$2" > "${DISTR_DIR}/.no_serve_root"
            shift 1
            ;;
        --features-file)
            # What this installation is allowed to do: a `features.js`
            # document, whose contents are the flavour's business and not this
            # script's. A property of the installation rather than of the
            # release, since two hosts running the same tarball may be
            # entitled to different things — so we stash it outside the
            # tarball, and deploy.sh/update.sh install it into data/raw where
            # the core reads it once at startup.
            cp "$2" "${DISTR_DIR}/.features" || fail "Cannot read features file: $2"
            shift 1
            ;;
        --coreenv-file)
            # Runtime secrets of the core and its plugins (payment keys,
            # release credentials, the provisioner token), as NAME='value'
            # lines. We stash the file outside the tarball so it survives
            # in-place updates; run.sh reads it from there at every start.
            cp "$2" "${DISTR_DIR}/.coreenv" || fail "Cannot read env file: $2"
            chmod 600 "${DISTR_DIR}/.coreenv"
            shift 1
            ;;
        --releases-user)
            echo "$2" > "${DISTR_DIR}/.releases_user"
            chmod 600 "${DISTR_DIR}/.releases_user"
            shift 1
            ;;
        --releases-password)
            echo "$2" > "${DISTR_DIR}/.releases_password"
            chmod 600 "${DISTR_DIR}/.releases_password"
            shift 1
            ;;
        --portal-token)
            # The token a self-hosted install updates itself with, issued by
            # the Portal the flavour is distributed from. With it the instance
            # may update itself without the release-server credentials ever
            # landing here. Written (with the Portal URL) as the `updates`
            # section of platform.json by install_platform, below.
            portal_token="$2"
            shift 1
            ;;
        --portal-url)
            # The Portal base this instance updates from. Needed only when the
            # flavour names none (extras/defaults/portal-url) or for another
            # Portal than the one it names.
            portal_url="$2"
            shift 1
            ;;
        *)
            fail "Unknown command: $1"
            ;;
    esac
    shift 1
done

# The Portal self-update section, written only when a token was given. It
# becomes the `updates` section of platform.json (install_platform assembles
# every ${DISTR_DIR}/.platform-*.json), so it survives in-place updates like
# the mail and releases sections. Only the token is sensitive, so the whole
# file is root-owned and 0600. JSON is emitted by python3 (present wherever
# install_platform runs) so the token and URL are escaped rather than
# hand-quoted.
#
# The scripts are shared by every flavour and know no Portal of their own: the
# default URL is the flavour's, from extras/defaults/portal-url in its release.
if [ -n "${portal_token}" ] ; then
    if [ -z "${portal_url}" ] && [ -f extras/defaults/portal-url ] ; then
        portal_url="$(head -n 1 extras/defaults/portal-url | tr -d '[:space:]')"
    fi
    [ -n "${portal_url}" ] \
        || fail "--portal-token needs --portal-url: the ${flavour} flavour names no Portal"
    python3 - "${DISTR_DIR}/.platform-updates.json" "${portal_url}" "${portal_token}" <<'PY' \
        || fail "Cannot write the Portal update section"
import json, sys
path, url, token = sys.argv[1], sys.argv[2], sys.argv[3]
with open(path, "w") as f:
    json.dump({"url": url, "token": token}, f)
PY
    chmod 600 "${DISTR_DIR}/.platform-updates.json"
    chown root "${DISTR_DIR}/.platform-updates.json" 2> /dev/null || true
fi
