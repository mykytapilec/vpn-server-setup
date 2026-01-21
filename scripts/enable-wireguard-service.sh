#!/usr/bin/env bash

set -Eeuo pipefail

readonly SCRIPT_NAME="enable-wireguard-service.sh"
readonly SERVICE_NAME="wg-quick@wg0.service"
readonly CONFIG_FILE="/etc/wireguard/wg0.conf"
readonly SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
readonly VALIDATOR_SCRIPT="${SCRIPT_DIR}/validate-wireguard-config.sh"

log() {
    printf '[INFO] %s\n' "$1"
}

error() {
    printf '[ERROR] %s\n' "$1" >&2
    exit 1
}

check_root() {
    if [[ "$EUID" -ne 0 ]]; then
        error "This script must be run as root. Use: sudo bash ${SCRIPT_NAME}"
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

    case "${os_id}:${os_version}" in
        ubuntu:24.04|debian:12|debian:13)
            log "Supported operating system detected: ${PRETTY_NAME:-${os_id} ${os_version}}"
            ;;
        *)
            error "Unsupported operating system: ${PRETTY_NAME:-${os_id} ${os_version}}. Supported systems: Ubuntu 24.04, Debian 12 and Debian 13."
            ;;
    esac
}

check_dependencies() {
    local dependency

    for dependency in systemctl wg wg-quick; do
        if ! command -v "$dependency" >/dev/null 2>&1; then
            error "Required command not found: ${dependency}. Install WireGuard and systemd before continuing."
        fi
    done

    log "Required commands are available."
}

check_systemd() {
    if [[ ! -d /run/systemd/system ]]; then
        error "systemd is not running. This script must be executed on a system booted with systemd."
    fi

    if ! systemctl cat wg-quick@.service >/dev/null 2>&1; then
        error "The WireGuard systemd service template wg-quick@.service is not available."
    fi

    log "systemd and the WireGuard service template are available."
}

check_configuration() {
    if [[ ! -f "$CONFIG_FILE" || -L "$CONFIG_FILE" ]]; then
        error "WireGuard configuration not found or invalid: ${CONFIG_FILE}"
    fi

    if [[ ! -r "$CONFIG_FILE" ]]; then
        error "WireGuard configuration is not readable: ${CONFIG_FILE}"
    fi

    if [[ ! -f "$VALIDATOR_SCRIPT" || -L "$VALIDATOR_SCRIPT" ]]; then
        error "Configuration validator not found: ${VALIDATOR_SCRIPT}"
    fi

    if [[ ! -r "$VALIDATOR_SCRIPT" ]]; then
        error "Configuration validator is not readable: ${VALIDATOR_SCRIPT}"
    fi

    log "WireGuard configuration and validator files are available."
}

validate_configuration() {
    log "Validating WireGuard server configuration..."
    bash "$VALIDATOR_SCRIPT"
}

enable_and_start_service() {
    log "Enabling and starting ${SERVICE_NAME}..."

    if ! systemctl enable --now "$SERVICE_NAME"; then
        error "Failed to enable or start WireGuard. Inspect the service logs with: journalctl -u ${SERVICE_NAME} --no-pager"
    fi

    log "WireGuard service enabled and started."
}

verify_service() {
    if ! systemctl is-enabled --quiet "$SERVICE_NAME"; then
        error "WireGuard service is not enabled at boot."
    fi

    if ! systemctl is-active --quiet "$SERVICE_NAME"; then
        error "WireGuard service is not active. Inspect the service logs with: journalctl -u ${SERVICE_NAME} --no-pager"
    fi

    if ! wg show wg0 >/dev/null 2>&1; then
        error "WireGuard interface wg0 is not available."
    fi

    log "WireGuard service is enabled and active."
    log "WireGuard interface wg0 is available."
}

main() {
    log "Starting WireGuard service configuration."

    check_root
    check_operating_system
    check_dependencies
    check_systemd
    check_configuration
    validate_configuration
    enable_and_start_service
    verify_service

    log "WireGuard service configuration completed successfully."
}

main "$@"
