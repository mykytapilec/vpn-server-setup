#!/usr/bin/env bash

set -Eeuo pipefail

readonly SCRIPT_NAME="install-wireguard.sh"

log() {
    printf '[INFO] %s\n' "$1"
}

error() {
    printf '[ERROR] %s\n' "$1" >&2
    exit 1
}

handle_error() {
    local exit_code=$?
    local line_number=${BASH_LINENO[0]:-unknown}

    printf '[ERROR] Command failed at line %s (exit code: %s).\n' \
        "$line_number" "$exit_code" >&2

    exit "$exit_code"
}

trap handle_error ERR

check_root() {
    if [[ "$EUID" -ne 0 ]]; then
        error "This script must be run as root. Use: sudo bash $SCRIPT_NAME"
    fi
}

check_operating_system() {
    if [[ ! -f /etc/os-release ]]; then
        error "Cannot detect the operating system: /etc/os-release not found."
    fi

    # shellcheck disable=SC1091
    source /etc/os-release

    local os_id="${ID:-}"
    local os_version="${VERSION_ID:-}"

    case "$os_id:$os_version" in
        ubuntu:24.04|debian:12|debian:13)
            log "Supported operating system detected: ${PRETTY_NAME:-$os_id $os_version}"
            ;;
        *)
            error "Unsupported operating system: ${PRETTY_NAME:-$os_id $os_version}. Supported systems: Ubuntu 24.04, Debian 12 and Debian 13."
            ;;
    esac
}

check_package_manager() {
    if ! command -v apt-get >/dev/null 2>&1; then
        error "apt-get is required but was not found."
    fi
}

install_wireguard() {
    log "Updating package repositories..."
    apt-get update

    log "Installing WireGuard..."
    DEBIAN_FRONTEND=noninteractive apt-get install -y wireguard
}

verify_installation() {
    if ! command -v wg >/dev/null 2>&1; then
        error "WireGuard installation failed: wg command not found."
    fi

    if ! command -v wg-quick >/dev/null 2>&1; then
        error "WireGuard installation failed: wg-quick command not found."
    fi

    log "WireGuard installation verified."
    wg --version
}

main() {
    log "Starting WireGuard installation."

    check_root
    check_operating_system
    check_package_manager
    install_wireguard
    verify_installation

    log "WireGuard installation completed successfully."
}

main "$@"
