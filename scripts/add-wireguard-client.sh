#!/usr/bin/env bash

set -Eeuo pipefail
umask 077

readonly CONFIG_DIR="/etc/wireguard"
readonly CONFIG_FILE="${CONFIG_DIR}/wg0.conf"
readonly SERVER_KEY_FILE="${CONFIG_DIR}/keys/server_private.key"
readonly CLIENT_KEY_DIR="${CONFIG_DIR}/keys/clients"
readonly CLIENT_CONFIG_DIR="${CONFIG_DIR}/clients"
readonly VPN_SUBNET="10.8.0"
readonly SERVER_ADDRESS="10.8.0.1/24"
readonly DNS_SERVER="1.1.1.1"
readonly CLIENT_ALLOWED_IPS="0.0.0.0/0"
readonly KEEPALIVE="25"

CLIENT_NAME=""
SERVER_ENDPOINT=""
SERVER_PUBLIC_KEY=""
CLIENT_PUBLIC_KEY=""
CLIENT_ADDRESS=""
TEMP_SERVER_CONFIG=""
TEMP_CLIENT_CONFIG=""
TEMP_PRIVATE_KEY=""
TEMP_PUBLIC_KEY=""
PUBLISHED_FILES=()
COMMITTED=0

log() {
    printf '[INFO] %s\n' "$1"
}

error() {
    printf '[ERROR] %s\n' "$1" >&2
    exit 1
}

cleanup() {
    local file

    for file in \
        "$TEMP_SERVER_CONFIG" \
        "$TEMP_CLIENT_CONFIG" \
        "$TEMP_PRIVATE_KEY" \
        "$TEMP_PUBLIC_KEY"; do
        if [[ -n "$file" && -e "$file" ]]; then
            rm -f -- "$file"
        fi
    done

    if [[ "$COMMITTED" -ne 1 ]]; then
        for file in "${PUBLISHED_FILES[@]}"; do
            rm -f -- "$file"
        done
    fi
}

trap cleanup EXIT

check_root() {
    if [[ "$EUID" -ne 0 ]]; then
        error "This script must be run as root. Use sudo."
    fi
}

validate_ipv4() {
    local address="$1"
    local octet
    local -a octets

    [[ "$address" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || return 1

    IFS='.' read -r -a octets <<< "$address"
    [[ "${#octets[@]}" -eq 4 ]] || return 1

    for octet in "${octets[@]}"; do
        [[ "$octet" =~ ^[0-9]{1,3}$ ]] || return 1
        (( 10#$octet <= 255 )) || return 1
    done
}

validate_hostname() {
    local hostname="$1"
    local label
    local -a labels

    [[ "${#hostname}" -le 253 ]] || return 1
    [[ "$hostname" != .* && "$hostname" != *..* ]] || return 1

    hostname="${hostname%.}"
    [[ -n "$hostname" ]] || return 1

    # Reject dotted numeric addresses that failed IPv4 validation.
    if [[ "$hostname" =~ ^[0-9]+(\.[0-9]+){3}$ ]]; then
        return 1
    fi

    IFS='.' read -r -a labels <<< "$hostname"

    for label in "${labels[@]}"; do
        [[ "$label" =~ ^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$ ]] || return 1
    done
}

validate_ipv6_literal() {
    local address="$1"
    local group
    local left
    local right
    local count=0
    local -a groups

    [[ "$address" == *:* ]] || return 1
    [[ "$address" != *:::* ]] || return 1
    [[ "$address" =~ ^[0-9a-fA-F:]+$ ]] || return 1

    if [[ "$address" == *::* ]]; then
        [[ "${address#*::}" != *::* ]] || return 1

        left="${address%%::*}"
        right="${address#*::}"

        if [[ -n "$left" ]]; then
            [[ "$left" != :* && "$left" != *: ]] || return 1

            IFS=':' read -r -a groups <<< "$left"
            count=$((count + ${#groups[@]}))

            for group in "${groups[@]}"; do
                [[ "$group" =~ ^[0-9a-fA-F]{1,4}$ ]] || return 1
            done
        fi

        if [[ -n "$right" ]]; then
            [[ "$right" != :* && "$right" != *: ]] || return 1

            IFS=':' read -r -a groups <<< "$right"
            count=$((count + ${#groups[@]}))

            for group in "${groups[@]}"; do
                [[ "$group" =~ ^[0-9a-fA-F]{1,4}$ ]] || return 1
            done
        fi

        (( count < 8 ))
    else
        [[ "$address" != :* && "$address" != *: ]] || return 1

        IFS=':' read -r -a groups <<< "$address"
        [[ "${#groups[@]}" -eq 8 ]] || return 1

        for group in "${groups[@]}"; do
            [[ "$group" =~ ^[0-9a-fA-F]{1,4}$ ]] || return 1
        done
    fi
}

check_arguments() {
    local endpoint_host
    local endpoint_port

    if [[ "$#" -ne 2 ]]; then
        error "Usage: sudo bash scripts/add-wireguard-client.sh CLIENT_NAME SERVER_ENDPOINT"
    fi

    CLIENT_NAME="$1"
    SERVER_ENDPOINT="$2"

    if [[ ! "$CLIENT_NAME" =~ ^[a-zA-Z0-9][a-zA-Z0-9_-]{0,31}$ ]]; then
        error "Invalid client name. Use 1-32 alphanumeric characters, hyphens, or underscores."
    fi

    if [[ "$SERVER_ENDPOINT" =~ ^\[([0-9a-fA-F:]+)\]:([0-9]{1,5})$ ]]; then
        endpoint_host="${BASH_REMATCH[1]}"
        endpoint_port="${BASH_REMATCH[2]}"

        validate_ipv6_literal "$endpoint_host" ||
            error "Invalid IPv6 address in server endpoint."
    elif [[ "$SERVER_ENDPOINT" =~ ^([^:]+):([0-9]{1,5})$ ]]; then
        endpoint_host="${BASH_REMATCH[1]}"
        endpoint_port="${BASH_REMATCH[2]}"

        if validate_ipv4 "$endpoint_host"; then
            :
        elif ! validate_hostname "$endpoint_host"; then
            error "Invalid hostname or IPv4 address in server endpoint."
        fi
    else
        error "Invalid server endpoint. Expected hostname:port, IPv4:port, or [IPv6]:port."
    fi

    if (( 10#$endpoint_port < 1 || 10#$endpoint_port > 65535 )); then
        error "Server endpoint port must be between 1 and 65535."
    fi
}

check_dependencies() {
    local command_name

    for command_name in \
        wg wg-quick awk grep mktemp flock chmod chown stat \
        mkdir rm ln mv cat; do
        if ! command -v "$command_name" >/dev/null 2>&1; then
            error "Required command not found: ${command_name}."
        fi
    done
}

check_directories() {
    if [[ -L "$CONFIG_DIR" || ! -d "$CONFIG_DIR" ]]; then
        error "WireGuard configuration directory is missing or invalid."
    fi

    if [[ -L "${CONFIG_DIR}/keys" || ! -d "${CONFIG_DIR}/keys" ]]; then
        error "WireGuard key directory is missing or invalid."
    fi

    if [[ -L "$CONFIG_FILE" || ! -f "$CONFIG_FILE" || ! -r "$CONFIG_FILE" ]]; then
        error "WireGuard server configuration is missing, invalid, or unreadable."
    fi

    if [[ -L "$SERVER_KEY_FILE" || ! -f "$SERVER_KEY_FILE" || ! -r "$SERVER_KEY_FILE" ]]; then
        error "Server private key file is missing or invalid."
    fi
}

create_client_directories() {
    if [[ -L "$CLIENT_KEY_DIR" || -L "$CLIENT_CONFIG_DIR" ]]; then
        error "Client directories must not be symbolic links."
    fi

    mkdir -p -- "$CLIENT_KEY_DIR" "$CLIENT_CONFIG_DIR"

    if [[ -L "$CLIENT_KEY_DIR" || ! -d "$CLIENT_KEY_DIR" ||
          -L "$CLIENT_CONFIG_DIR" || ! -d "$CLIENT_CONFIG_DIR" ]]; then
        error "Client directories are invalid."
    fi

    chmod 700 "$CLIENT_KEY_DIR" "$CLIENT_CONFIG_DIR"
}

acquire_lock() {
    local lock_file="${CONFIG_DIR}/.add-wireguard-client.lock"

    if [[ -L "$lock_file" ]]; then
        error "Refusing to use a symbolic link as the lock file."
    fi

    exec 9> "$lock_file"

    if ! flock -n 9; then
        error "Another client creation process is already running."
    fi

    chmod 600 "$lock_file"
}

check_existing_client() {
    local private_key_file="${CLIENT_KEY_DIR}/${CLIENT_NAME}_private.key"
    local public_key_file="${CLIENT_KEY_DIR}/${CLIENT_NAME}_public.key"
    local client_config_file="${CLIENT_CONFIG_DIR}/${CLIENT_NAME}.conf"

    if [[ -e "$private_key_file" || -L "$private_key_file" ||
          -e "$public_key_file" || -L "$public_key_file" ||
          -e "$client_config_file" || -L "$client_config_file" ]]; then
        error "Client files already exist. Refusing to overwrite them."
    fi

    if grep -Fqx -- "# Client: ${CLIENT_NAME}" "$CONFIG_FILE"; then
        error "Client already exists in the server configuration."
    fi
}

validate_server_key() {
    local server_private_key
    local config_private_key

    server_private_key="$(< "$SERVER_KEY_FILE")"

    if [[ -z "$server_private_key" ]]; then
        error "Server private key file is empty."
    fi

    if ! printf '%s\n' "$server_private_key" | wg pubkey >/dev/null 2>&1; then
        unset server_private_key
        error "Server private key is invalid."
    fi

    config_private_key="$(awk '
        /^[[:space:]]*\[Interface\][[:space:]]*$/ {
            in_interface = 1
            next
        }

        /^[[:space:]]*\[/ {
            in_interface = 0
        }

        in_interface && /^[[:space:]]*PrivateKey[[:space:]]*=/ {
            line = $0
            sub(/^[^=]*=/, "", line)
            gsub(/^[[:space:]]+|[[:space:]]+$/, "", line)
            print line
            exit
        }
    ' "$CONFIG_FILE")"

    if [[ -z "$config_private_key" ]]; then
        unset server_private_key
        error "PrivateKey was not found in the server Interface section."
    fi

    if [[ "$server_private_key" != "$config_private_key" ]]; then
        unset server_private_key config_private_key
        error "Server private key file does not match the active server configuration."
    fi

    unset server_private_key config_private_key
}

get_server_public_key() {
    local server_private_key

    server_private_key="$(< "$SERVER_KEY_FILE")"

    if ! SERVER_PUBLIC_KEY="$(printf '%s\n' "$server_private_key" | wg pubkey)"; then
        unset server_private_key
        error "Failed to derive the server public key."
    fi

    unset server_private_key
}

check_server_interface() {
    if ! awk -v expected="$SERVER_ADDRESS" '
        /^[[:space:]]*\[Interface\][[:space:]]*$/ {
            in_interface = 1
            next
        }

        /^[[:space:]]*\[/ {
            in_interface = 0
        }

        in_interface && /^[[:space:]]*Address[[:space:]]*=/ {
            line = $0
            sub(/^[^=]*=/, "", line)
            count = split(line, entries, ",")

            for (i = 1; i <= count; i++) {
                gsub(/^[[:space:]]+|[[:space:]]+$/, "", entries[i])
                if (entries[i] == expected) {
                    found = 1
                }
            }
        }

        END {
            exit !found
        }
    ' "$CONFIG_FILE"; then
        error "Expected server address ${SERVER_ADDRESS} was not found in the Interface section."
    fi
}

validate_existing_server_config() {
    if ! wg-quick strip "$CONFIG_FILE" >/dev/null 2>&1; then
        error "Existing server configuration failed validation. No client files were created."
    fi
}

get_used_networks() {
    awk -v server_address="$SERVER_ADDRESS" '
        function emit_ipv4(value) {
            gsub(/^[[:space:]]+|[[:space:]]+$/, "", value)

            if (value !~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+(\/[0-9]+)?$/) {
                return
            }

            print value
        }

        /^[[:space:]]*\[Interface\][[:space:]]*$/ {
            section = "interface"
            next
        }

        /^[[:space:]]*\[Peer\][[:space:]]*$/ {
            section = "peer"
            next
        }

        /^[[:space:]]*\[/ {
            section = ""
        }

        section == "interface" && /^[[:space:]]*Address[[:space:]]*=/ {
            line = $0
            sub(/^[^=]*=/, "", line)
            sub(/[[:space:]]*#.*/, "", line)
            count = split(line, entries, ",")

            for (i = 1; i <= count; i++) {
                gsub(/^[[:space:]]+|[[:space:]]+$/, "", entries[i])
                split(entries[i], address_parts, "/")

                if (address_parts[1] ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/) {
                    if (entries[i] == server_address) {
                        print address_parts[1] "/32"
                    } else if (length(address_parts[2]) > 0) {
                        print address_parts[1] "/" address_parts[2]
                    } else {
                        print address_parts[1] "/32"
                    }
                }
            }
        }

        section == "peer" && /^[[:space:]]*AllowedIPs[[:space:]]*=/ {
            line = $0
            sub(/^[^=]*=/, "", line)
            sub(/[[:space:]]*#.*/, "", line)
            count = split(line, entries, ",")

            for (i = 1; i <= count; i++) {
                emit_ipv4(entries[i])
            }
        }
    ' "$CONFIG_FILE"
}

ipv4_to_integer() {
    local address="$1"
    local octet
    local -a octets

    validate_ipv4 "$address" || return 1

    IFS='.' read -r -a octets <<< "$address"

    IPV4_INTEGER=0
    for octet in "${octets[@]}"; do
        IPV4_INTEGER=$((IPV4_INTEGER * 256 + 10#$octet))
    done
}

cidr_contains_candidate() {
    local cidr="$1"
    local candidate_integer="$2"
    local network_address
    local prefix
    local network_integer
    local mask

    if [[ "$cidr" == */* ]]; then
        network_address="${cidr%/*}"
        prefix="${cidr##*/}"
    else
        network_address="$cidr"
        prefix="32"
    fi

    if [[ ! "$prefix" =~ ^[0-9]{1,2}$ ]] || (( 10#$prefix > 32 )); then
        error "Invalid IPv4 prefix in existing server configuration: ${cidr}"
    fi

    if ! ipv4_to_integer "$network_address"; then
        error "Invalid IPv4 address in existing server configuration: ${cidr}"
    fi
    network_integer="$IPV4_INTEGER"

    mask=$(( (0xFFFFFFFF << (32 - 10#$prefix)) & 0xFFFFFFFF ))

    (( (candidate_integer & mask) == (network_integer & mask) ))
}

allocate_client_address() {
    local used_networks
    local octet
    local candidate
    local candidate_integer
    local network
    local conflict

    used_networks="$(get_used_networks)"

    for octet in {2..254}; do
        candidate="${VPN_SUBNET}.${octet}"

        ipv4_to_integer "$candidate" || error "Failed to calculate client address."
        candidate_integer="$IPV4_INTEGER"
        conflict=0

        while IFS= read -r network; do
            [[ -n "$network" ]] || continue

            if cidr_contains_candidate "$network" "$candidate_integer"; then
                conflict=1
                break
            fi
        done <<< "$used_networks"

        if [[ "$conflict" -eq 0 ]]; then
            CLIENT_ADDRESS="${candidate}/32"
            log "Assigned client address: ${CLIENT_ADDRESS}"
            return
        fi
    done

    error "No available client addresses remain in the VPN subnet."
}

generate_client_keys() {
    local private_key
    local public_key

    private_key="$(wg genkey)" || error "Failed to generate client private key."

    public_key="$(printf '%s\n' "$private_key" | wg pubkey)" || {
        unset private_key
        error "Failed to derive client public key."
    }

    TEMP_PRIVATE_KEY="$(mktemp "${CLIENT_KEY_DIR}/.${CLIENT_NAME}.private.XXXXXX")"
    TEMP_PUBLIC_KEY="$(mktemp "${CLIENT_KEY_DIR}/.${CLIENT_NAME}.public.XXXXXX")"

    if ! printf '%s\n' "$private_key" > "$TEMP_PRIVATE_KEY"; then
        unset private_key public_key
        error "Failed to write client private key."
    fi

    if ! printf '%s\n' "$public_key" > "$TEMP_PUBLIC_KEY"; then
        unset private_key public_key
        error "Failed to write client public key."
    fi

    unset private_key

    chmod 600 "$TEMP_PRIVATE_KEY"
    chmod 644 "$TEMP_PUBLIC_KEY"

    CLIENT_PUBLIC_KEY="$public_key"
    unset public_key
}

create_client_configuration() {
    local client_private_key

    client_private_key="$(< "$TEMP_PRIVATE_KEY")"
    TEMP_CLIENT_CONFIG="$(mktemp "${CLIENT_CONFIG_DIR}/.${CLIENT_NAME}.conf.XXXXXX")"

    if ! {
        printf '[Interface]\n'
        printf 'PrivateKey = %s\n' "$client_private_key"
        printf 'Address = %s\n' "$CLIENT_ADDRESS"
        printf 'DNS = %s\n' "$DNS_SERVER"
        printf '\n'
        printf '[Peer]\n'
        printf 'PublicKey = %s\n' "$SERVER_PUBLIC_KEY"
        printf 'Endpoint = %s\n' "$SERVER_ENDPOINT"
        printf 'AllowedIPs = %s\n' "$CLIENT_ALLOWED_IPS"
        printf 'PersistentKeepalive = %s\n' "$KEEPALIVE"
    } > "$TEMP_CLIENT_CONFIG"; then
        unset client_private_key
        error "Failed to write client configuration."
    fi

    unset client_private_key
    chmod 600 "$TEMP_CLIENT_CONFIG"
}

create_server_configuration() {
    TEMP_SERVER_CONFIG="$(mktemp "${CONFIG_DIR}/.wg0.conf.XXXXXX")"

    if ! {
        cat "$CONFIG_FILE"
        printf '\n# Client: %s\n' "$CLIENT_NAME"
        printf '[Peer]\n'
        printf 'PublicKey = %s\n' "$CLIENT_PUBLIC_KEY"
        printf 'AllowedIPs = %s\n' "$CLIENT_ADDRESS"
    } > "$TEMP_SERVER_CONFIG"; then
        error "Failed to prepare updated server configuration."
    fi

    chmod 600 "$TEMP_SERVER_CONFIG"
    chown 0:0 "$TEMP_SERVER_CONFIG"

    if ! wg-quick strip "$TEMP_SERVER_CONFIG" >/dev/null 2>&1; then
        error "Updated server configuration failed validation."
    fi
}

publish_client_files() {
    local private_key_file="${CLIENT_KEY_DIR}/${CLIENT_NAME}_private.key"
    local public_key_file="${CLIENT_KEY_DIR}/${CLIENT_NAME}_public.key"
    local client_config_file="${CLIENT_CONFIG_DIR}/${CLIENT_NAME}.conf"

    if ! ln -- "$TEMP_PRIVATE_KEY" "$private_key_file"; then
        error "Failed to publish client private key."
    fi
    PUBLISHED_FILES+=("$private_key_file")

    if ! ln -- "$TEMP_PUBLIC_KEY" "$public_key_file"; then
        error "Failed to publish client public key."
    fi
    PUBLISHED_FILES+=("$public_key_file")

    if ! ln -- "$TEMP_CLIENT_CONFIG" "$client_config_file"; then
        error "Failed to publish client configuration."
    fi
    PUBLISHED_FILES+=("$client_config_file")
}

publish_server_configuration() {
    trap '' HUP INT TERM

    if ! mv -f -- "$TEMP_SERVER_CONFIG" "$CONFIG_FILE"; then
        trap - HUP INT TERM
        error "Failed to update server configuration."
    fi

    TEMP_SERVER_CONFIG=""
    COMMITTED=1

    trap - HUP INT TERM
}

main() {
    log "Starting WireGuard client creation."

    check_root
    check_arguments "$@"
    check_dependencies
    check_directories
    create_client_directories
    acquire_lock
    check_existing_client
    validate_server_key
    get_server_public_key
    check_server_interface
    validate_existing_server_config
    allocate_client_address
    generate_client_keys
    create_client_configuration
    create_server_configuration
    publish_client_files
    publish_server_configuration

    log "WireGuard client created successfully."
    log "Client name: ${CLIENT_NAME}"
    log "Client address: ${CLIENT_ADDRESS}"
    log "Client configuration: ${CLIENT_CONFIG_DIR}/${CLIENT_NAME}.conf"
    log "Client private key: ${CLIENT_KEY_DIR}/${CLIENT_NAME}_private.key"
    log "Server configuration updated. The running interface was not changed."
}

main "$@"
