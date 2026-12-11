#!/usr/bin/env bash

set -Eeuo pipefail
umask 022

readonly CONFIG_DIR="/etc/sysctl.d"
readonly CONFIG_FILE="${CONFIG_DIR}/99-wireguard-ip-forwarding.conf"
readonly SYSCTL_KEY="net.ipv4.ip_forward"
readonly EXPECTED_VALUE="1"
readonly EXPECTED_CONFIG="${SYSCTL_KEY} = ${EXPECTED_VALUE}"

TEMP_FILE=""

log() {
    printf '[INFO] %s\n' "$1"
}

error() {
    printf '[ERROR] %s\n' "$1" >&2
    exit 1
}

cleanup() {
    if [[ -n "$TEMP_FILE" && -e "$TEMP_FILE" ]]; then
        rm -f "$TEMP_FILE"
    fi
}

trap cleanup EXIT

check_root() {
    if [[ "$EUID" -ne 0 ]]; then
        error "This script must be run as root. Use: sudo bash scripts/configure-ip-forwarding.sh"
    fi
}

check_linux() {
    if [[ "$(uname -s)" != "Linux" ]]; then
        error "This script is supported on Linux only."
    fi

    if [[ ! -r /etc/os-release ]]; then
        error "Cannot identify the Linux distribution: /etc/os-release is unavailable."
    fi

    if ! command -v sysctl >/dev/null 2>&1; then
        error "Required command not found: sysctl."
    fi
}

check_kernel_support() {
    if [[ ! -e /proc/sys/net/ipv4/ip_forward ]]; then
        error "The kernel does not expose IPv4 forwarding support."
    fi
}

check_config_directory() {
    if [[ -L "$CONFIG_DIR" || ! -d "$CONFIG_DIR" ]]; then
        error "Sysctl configuration directory is missing or invalid: ${CONFIG_DIR}"
    fi
}

check_existing_config() {
    if [[ -L "$CONFIG_FILE" ]]; then
        error "Refusing to modify a symbolic link: ${CONFIG_FILE}"
    fi

    if [[ -e "$CONFIG_FILE" ]]; then
        if [[ ! -f "$CONFIG_FILE" ]]; then
            error "Existing configuration path is not a regular file: ${CONFIG_FILE}"
        fi

        if [[ "$(< "$CONFIG_FILE")" != "$EXPECTED_CONFIG" ]]; then
            error "An existing configuration contains different settings. Refusing to overwrite: ${CONFIG_FILE}"
        fi

        log "Existing WireGuard IP forwarding configuration is valid."
    fi
}

persist_configuration() {
    if [[ -e "$CONFIG_FILE" ]]; then
        return
    fi

    if ! TEMP_FILE="$(mktemp "${CONFIG_DIR}/.wireguard-ip-forwarding.XXXXXX")"; then
        error "Failed to create a temporary sysctl configuration file."
    fi

    if ! printf '%s\n' "$EXPECTED_CONFIG" > "$TEMP_FILE"; then
        error "Failed to write the temporary sysctl configuration."
    fi

    if ! chmod 644 "$TEMP_FILE"; then
        error "Failed to set configuration file permissions."
    fi

    if ! ln "$TEMP_FILE" "$CONFIG_FILE"; then
        error "Failed to publish the sysctl configuration. The destination may already exist."
    fi

    rm -f "$TEMP_FILE"
    TEMP_FILE=""

    log "Persistent IP forwarding configuration created."
}

enable_ip_forwarding() {
    if ! sysctl -w "${SYSCTL_KEY}=${EXPECTED_VALUE}" >/dev/null; then
        error "Failed to enable IPv4 forwarding."
    fi

    local current_value

    if ! current_value="$(sysctl -n "$SYSCTL_KEY")"; then
        error "Failed to read the IPv4 forwarding setting."
    fi

    if [[ "$current_value" != "$EXPECTED_VALUE" ]]; then
        error "IPv4 forwarding verification failed. Current value: ${current_value}"
    fi

    log "IPv4 forwarding is enabled."
}

main() {
    log "Starting IPv4 forwarding configuration."

    check_root
    check_linux
    check_kernel_support
    check_config_directory
    check_existing_config
    persist_configuration
    enable_ip_forwarding

    log "IPv4 forwarding configuration completed successfully."
    log "Persistent configuration: ${CONFIG_FILE}"
}

main "$@"
