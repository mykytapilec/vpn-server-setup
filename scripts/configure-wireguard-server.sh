#!/usr/bin/env bash

set -Eeuo pipefail
umask 077

readonly KEY_FILE="/etc/wireguard/keys/server_private.key"
readonly CONFIG_DIR="/etc/wireguard"
readonly CONFIG_FILE="${CONFIG_DIR}/wg0.conf"
readonly SERVER_ADDRESS="10.8.0.1/24"
readonly LISTEN_PORT="51820"

log() {
    printf '[INFO] %s\n' "$1"
}

error() {
    printf '[ERROR] %s\n' "$1" >&2
    exit 1
}

check_root() {
    if [[ "$EUID" -ne 0 ]]; then
        error "This script must be run as root. Use: sudo bash scripts/configure-wireguard-server.sh"
    fi
}

check_dependencies() {
    local command_name

    for command_name in wg wg-quick; do
        if ! command -v "$command_name" >/dev/null 2>&1; then
            error "Required command not found: ${command_name}. Install WireGuard first."
        fi
    done
}

check_key_file() {
    if [[ -L "$KEY_FILE" || ! -f "$KEY_FILE" ]]; then
        error "Server private key file is missing or is not a regular file: ${KEY_FILE}"
    fi

    if [[ ! -r "$KEY_FILE" ]]; then
        error "Server private key file is not readable: ${KEY_FILE}"
    fi
}

check_config_file() {
    if [[ -L "$CONFIG_FILE" || -e "$CONFIG_FILE" ]]; then
        error "WireGuard configuration already exists. Refusing to overwrite: ${CONFIG_FILE}"
    fi
}

validate_private_key() {
    local private_key

    private_key="$(< "$KEY_FILE")"

    if [[ -z "$private_key" ]]; then
        error "Server private key file is empty."
    fi

    if ! printf '%s\n' "$private_key" | wg pubkey >/dev/null 2>&1; then
        unset private_key
        error "Server private key is invalid."
    fi

    unset private_key
}

create_config_directory() {
    if [[ -L "$CONFIG_DIR" || ! -d "$CONFIG_DIR" ]]; then
        error "WireGuard configuration directory is missing or is not a valid directory: ${CONFIG_DIR}"
    fi

    chmod 700 "$CONFIG_DIR"
}

generate_config() {
    local private_key
    local temp_file

    private_key="$(< "$KEY_FILE")"

    if ! temp_file="$(mktemp "${CONFIG_DIR}/.wg0.conf.XXXXXX")"; then
        unset private_key
        error "Failed to create a temporary configuration file."
    fi

    if ! {
        printf '[Interface]\n'
        printf 'Address = %s\n' "$SERVER_ADDRESS"
        printf 'ListenPort = %s\n' "$LISTEN_PORT"
        printf 'PrivateKey = %s\n' "$private_key"
    } > "$temp_file"; then
        rm -f "$temp_file"
        unset private_key
        error "Failed to write the temporary configuration file."
    fi

    unset private_key

    if ! chmod 600 "$temp_file"; then
        rm -f "$temp_file"
        error "Failed to set secure permissions on the temporary configuration."
    fi

    if ! wg-quick strip "$temp_file" >/dev/null 2>&1; then
        rm -f "$temp_file"
        error "Generated WireGuard configuration failed validation."
    fi

    if ! ln "$temp_file" "$CONFIG_FILE"; then
        rm -f "$temp_file"
        error "Failed to create WireGuard configuration. The destination may already exist."
    fi

    rm -f "$temp_file"
}

main() {
    log "Starting WireGuard server configuration."

    check_root
    check_dependencies
    check_key_file
    check_config_file
    validate_private_key
    create_config_directory
    generate_config

    log "WireGuard server configuration created successfully."
    log "Configuration saved to: ${CONFIG_FILE}"
    log "Configuration permissions set to 600."
}

main "$@"
