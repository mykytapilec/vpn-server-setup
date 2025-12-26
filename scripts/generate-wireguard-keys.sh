#!/usr/bin/env bash

set -Eeuo pipefail
umask 077

readonly KEY_DIR="/etc/wireguard/keys"
readonly PRIVATE_KEY_FILE="${KEY_DIR}/server_private.key"
readonly PUBLIC_KEY_FILE="${KEY_DIR}/server_public.key"

log() {
    printf '[INFO] %s\n' "$1"
}

error() {
    printf '[ERROR] %s\n' "$1" >&2
    exit 1
}

check_root() {
    if [[ "$EUID" -ne 0 ]]; then
        error "This script must be run as root. Use: sudo bash scripts/generate-wireguard-keys.sh"
    fi
}

check_dependencies() {
    if ! command -v wg >/dev/null 2>&1; then
        error "Required command not found: wg. Install WireGuard first."
    fi
}

check_existing_keys() {
    if [[ -e "$PRIVATE_KEY_FILE" || -L "$PRIVATE_KEY_FILE" ||
          -e "$PUBLIC_KEY_FILE" || -L "$PUBLIC_KEY_FILE" ]]; then
        error "WireGuard key files already exist. Refusing to overwrite existing keys."
    fi
}

create_key_directory() {
    if [[ -L "$KEY_DIR" ]]; then
        error "Key directory must not be a symbolic link."
    fi

    if [[ -e "$KEY_DIR" && ! -d "$KEY_DIR" ]]; then
        error "Key directory path exists but is not a directory."
    fi

    if [[ ! -d "$KEY_DIR" ]]; then
        mkdir -p "$KEY_DIR"
    fi

    chmod 700 "$KEY_DIR"
}

generate_keys() {
    local private_key
    local public_key

    private_key="$(wg genkey)" || error "Failed to generate the server private key."

    public_key="$(printf '%s' "$private_key" | wg pubkey)" || {
        unset private_key
        error "Failed to derive the server public key."
    }

    if ! (set -o noclobber; printf '%s\n' "$private_key" > "$PRIVATE_KEY_FILE"); then
        unset private_key public_key
        error "Failed to save the server private key. The file may already exist."
    fi

    unset private_key

    if ! (set -o noclobber; printf '%s\n' "$public_key" > "$PUBLIC_KEY_FILE"); then
        unset public_key
        rm -f "$PRIVATE_KEY_FILE"
        error "Failed to save the server public key. The file may already exist."
    fi

    unset public_key

    chmod 600 "$PRIVATE_KEY_FILE"
    chmod 644 "$PUBLIC_KEY_FILE"
}

main() {
    log "Starting WireGuard key generation."

    check_root
    check_dependencies
    check_existing_keys
    create_key_directory
    generate_keys

    log "WireGuard key pair generated successfully."
    log "Private key saved to: ${PRIVATE_KEY_FILE}"
    log "Public key saved to: ${PUBLIC_KEY_FILE}"
}

main "$@"
