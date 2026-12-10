#!/usr/bin/env bash

set -Eeuo pipefail

readonly CONFIG_DIR="/etc/wireguard"
readonly CONFIG_FILE="${CONFIG_DIR}/wg0.conf"

log() {
    printf '[INFO] %s\n' "$1"
}

error() {
    printf '[ERROR] %s\n' "$1" >&2
    exit 1
}

check_root() {
    if [[ "$EUID" -ne 0 ]]; then
        error "This script must be run as root. Use: sudo bash scripts/validate-wireguard-config.sh"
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

check_config_file() {
    if [[ ! -d "$CONFIG_DIR" ]]; then
        error "WireGuard configuration directory not found: ${CONFIG_DIR}"
    fi

    if [[ ! -f "$CONFIG_FILE" ]]; then
        error "WireGuard configuration file not found: ${CONFIG_FILE}"
    fi

    if [[ ! -r "$CONFIG_FILE" ]]; then
        error "WireGuard configuration file is not readable."
    fi
}

check_interface_section() {
    if ! grep -Eq '^[[:space:]]*\[Interface\][[:space:]]*$' "$CONFIG_FILE"; then
        error "Missing required [Interface] section."
    fi
}

get_config_value() {
    local key="$1"

    awk -v key="$key" '
        /^[[:space:]]*\[Interface\][[:space:]]*$/ {
            in_interface = 1
            next
        }

        /^[[:space:]]*\[/ {
            in_interface = 0
            next
        }

        !in_interface || /^[[:space:]]*#/ {
            next
        }

        index($0, "=") > 0 {
            separator = index($0, "=")
            name = substr($0, 1, separator - 1)
            value = substr($0, separator + 1)

            gsub(/^[[:space:]]+|[[:space:]]+$/, "", name)
            gsub(/^[[:space:]]+|[[:space:]]+$/, "", value)

            if (name == key) {
                print value
                exit
            }
        }
    ' "$CONFIG_FILE"
}

validate_address() {
    local address="$1"

    if [[ ! "$address" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}/[0-9]{1,2}$ ]]; then
        error "Invalid IPv4 CIDR address format."
    fi

    local ip="${address%/*}"
    local prefix="${address#*/}"
    local octet

    IFS='.' read -r -a octets <<< "$ip"

    for octet in "${octets[@]}"; do
        if (( 10#$octet > 255 )); then
            error "Invalid IPv4 address: an octet exceeds 255."
        fi
    done

    if (( 10#$prefix > 32 )); then
        error "Invalid IPv4 CIDR prefix. Expected a value from 0 to 32."
    fi
}

validate_port() {
    local port="$1"

    if [[ ! "$port" =~ ^[0-9]+$ ]]; then
        error "ListenPort must be a numeric value."
    fi

    if (( ${#port} > 5 )); then
        error "ListenPort must be between 1 and 65535."
    fi

    if (( 10#$port < 1 || 10#$port > 65535 )); then
        error "ListenPort must be between 1 and 65535."
    fi
}

validate_private_key() {
    local private_key="$1"

    if [[ -z "$private_key" || "$private_key" == "<SERVER_PRIVATE_KEY>" ]]; then
        error "PrivateKey is missing or still contains the example placeholder."
    fi

    if ! printf '%s' "$private_key" | wg pubkey >/dev/null 2>&1; then
        error "PrivateKey is invalid. The key value has not been displayed."
    fi
}

validate_wireguard_config() {
    local address
    local listen_port
    local private_key

    address="$(get_config_value "Address")"
    listen_port="$(get_config_value "ListenPort")"
    private_key="$(get_config_value "PrivateKey")"

    [[ -n "$address" ]] || error "Required parameter Address is missing."
    [[ -n "$listen_port" ]] || error "Required parameter ListenPort is missing."
    [[ -n "$private_key" ]] || error "Required parameter PrivateKey is missing."

    validate_address "$address"
    validate_port "$listen_port"
    validate_private_key "$private_key"

    if ! wg-quick strip "$CONFIG_FILE" >/dev/null 2>&1; then
        error "WireGuard configuration validation failed. Check the configuration syntax."
    fi
}

main() {
    log "Starting WireGuard configuration validation."

    check_root
    check_dependencies
    check_config_file
    check_interface_section
    validate_wireguard_config

    log "WireGuard configuration is valid."
}

main "$@"
