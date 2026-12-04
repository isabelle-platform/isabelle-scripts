#!/bin/sh
# Isabelle project
# Prints the distribution packages a deploy installs, on one line.
#
# Some packages change their names between releases of the distribution:
# Ubuntu 26.04 dropped the transitional `letsencrypt` for `certbot`, and
# compose is `docker-compose-v2` in Ubuntu but `docker-compose-plugin` in
# Docker's own repository. For each of those the script prints the first name
# the configured repositories carry, so one list fits every release.
#
#   deps.sh             packages the deploy cannot do without
#   deps.sh --optional  packages the deploy uses when the repositories have
#                       them; only the available ones are printed
#
# Run it after `apt-get update`: it asks apt what is available. Without apt it
# prints nothing. deploy.sh installs this list, and so does a machine prepared
# ahead of its deploy, so that the two cannot differ.

have_pkg() {
    apt-cache show "$1" > /dev/null 2>&1
}

# The first available name of a required package. When none is available,
# the first name is printed all the same: the install then stops with apt's
# own "Unable to locate package", naming what is missing, instead of going on
# without it.
pick() {
    for p in "$@" ; do
        if have_pkg "$p" ; then
            echo "$p"
            return
        fi
    done
    echo "deps.sh: none of '$*' is available" >&2
    echo "$1"
}

# The first available name of an optional package, or nothing.
pick_optional() {
    for p in "$@" ; do
        if have_pkg "$p" ; then
            echo "$p"
            return
        fi
    done
}

command -v apt-cache > /dev/null 2>&1 || exit 0

case "${1:-}" in
    --optional)
        set -- \
            "$(pick_optional libnginx-mod-http-brotli-static)" \
            "$(pick_optional docker-compose-v2 docker-compose-plugin)"
        ;;
    "")
        set -- \
            build-essential cargo curl docker.io docker-buildx git gnupg jq \
            libssl-dev nginx pkg-config python3-certbot-nginx python3-pip \
            sshpass \
            "$(pick certbot letsencrypt)"
        ;;
    *)
        echo "usage: deps.sh [--optional]" >&2
        exit 1
        ;;
esac

# Unquoted on purpose: drops the empty slots of optional packages that are
# not available.
# shellcheck disable=SC2048,SC2086
echo $*
