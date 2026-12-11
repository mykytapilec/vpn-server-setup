#!/usr/bin/env bash

set -Eeuo pipefail

readonly DEFAULT_SSH_PORT="22"
readonly WIREGUARD_PORT="51820"

SSH_PORT="${SSH_PORT:-$DEFAULT_SSH_PORT}"

log() {
    printf '[INFO] %s\n' "$1"
}

error() {
    printf '[ERROR] %s\n' "$1" >&2
    exit 1
}

check_root() {
    if [[ "$EUID" -ne 0 ]]; then
        error "This script must be run as root. Use: sudo bash scripts/configure-firewall.sh"
    fi
}

check_linux() {
    if [[ "$(uname -s)" != "Linux" ]]; then
        error "This script is supported on Linux only."
    fi

    if [[ ! -r /etc/os-release ]]; then
        error "Cannot identify the Linux distribution: /etc/os-release is unavailable."
    fi
}

check_dependencies() {
    if ! command -v ufw >/dev/null 2>&1; then
        error "UFW is not installed. Install UFW before running this script."
    fi
}

validate_ssh_port() {
    if [[ ! "$SSH_PORT" =~ ^[0-9]+$ ]] ||
        (( SSH_PORT < 1 || SSH_PORT > 65535 )); then
        error "Invalid SSH port: ${SSH_PORT}. Specify a port between 1 and 65535."
    fi
}

check_ufw_status() {
    local status

    if ! status="$(ufw status)"; then
        error "Failed to retrieve UFW status."
    fi

    log "Current UFW status:"
    printf '%s\n' "$status"

    if [[ "$status" == *"Status: active"* ]]; then
        log "UFW is already active. Existing firewall rules will remain in effect."
    else
        log "UFW is inactive. This script will not enable it."
    fi
}

configure_ssh_rule() {
    log "Allowing SSH traffic on TCP port ${SSH_PORT}."

    if ! ufw allow "${SSH_PORT}/tcp" comment 'SSH access'; then
        error "Failed to add the SSH firewall rule."
    fi
}

configure_wireguard_rule() {
    log "Allowing WireGuard traffic on UDP port ${WIREGUARD_PORT}."

    if ! ufw allow "${WIREGUARD_PORT}/udp" comment 'WireGuard'; then
        error "Failed to add the WireGuard firewall rule."
    fi
}


verify_firewall_rules() {
    local added_rules

    if ! added_rules="$(ufw show added)"; then
        error "Failed to retrieve configured UFW rules."
    fi

    if ! printf '%s\n' "$added_rules" |
        grep -Eq "^[[:space:]]*ufw allow ${SSH_PORT}/tcp([[:space:]]|$)"; then
        error "SSH firewall rule verification failed."
    fi

    if ! printf '%s\n' "$added_rules" |
        grep -Eq "^[[:space:]]*ufw allow ${WIREGUARD_PORT}/udp([[:space:]]|$)"; then
        error "WireGuard firewall rule verification failed."
    fi

    log "SSH and WireGuard firewall rules verified successfully."
}

main() {
    log "Starting WireGuard firewall configuration."

    check_root
    check_linux
    check_dependencies
    validate_ssh_port
    check_ufw_status

    configure_ssh_rule
    configure_wireguard_rule
    verify_firewall_rules

    log "Firewall configuration completed successfully."
    log "SSH TCP port: ${SSH_PORT}"
    log "WireGuard UDP port: ${WIREGUARD_PORT}"
    log "UFW has not been enabled or disabled by this script."
}

main "$@"
