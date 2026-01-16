#!/usr/bin/env bash

set -Eeuo pipefail

readonly UFW_CONFIG_DIR="/etc/ufw"
readonly UFW_BEFORE_RULES="${UFW_CONFIG_DIR}/before.rules"
readonly VPN_SUBNET="10.8.0.0/24"
readonly WG_INTERFACE="wg0"
readonly BEGIN_MARKER="# BEGIN WIREGUARD NAT"
readonly END_MARKER="# END WIREGUARD NAT"

EXTERNAL_INTERFACE="${EXTERNAL_INTERFACE:-}"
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
        error "This script must be run as root. Use: sudo bash scripts/configure-nat.sh"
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
    local dependency

    for dependency in ufw ip iptables sysctl awk grep sort mktemp; do
        if ! command -v "$dependency" >/dev/null 2>&1; then
            error "Required command not found: ${dependency}."
        fi
    done
}

check_ipv4_forwarding() {
    local forwarding

    if ! forwarding="$(sysctl -n net.ipv4.ip_forward 2>/dev/null)"; then
        error "Failed to read the IPv4 forwarding setting."
    fi

    if [[ "$forwarding" != "1" ]]; then
        error "IPv4 forwarding is disabled. Run scripts/configure-ip-forwarding.sh first."
    fi

    log "IPv4 forwarding is enabled."
}

check_ufw_configuration() {
    if [[ -L "$UFW_CONFIG_DIR" || ! -d "$UFW_CONFIG_DIR" ]]; then
        error "UFW configuration directory is missing or invalid: ${UFW_CONFIG_DIR}"
    fi

    if [[ -L "$UFW_BEFORE_RULES" ]]; then
        error "Refusing to modify a symbolic link: ${UFW_BEFORE_RULES}"
    fi

    if [[ ! -f "$UFW_BEFORE_RULES" || ! -r "$UFW_BEFORE_RULES" ]]; then
        error "UFW before.rules is missing or unreadable: ${UFW_BEFORE_RULES}"
    fi

    if [[ ! -w "$UFW_BEFORE_RULES" ]]; then
        error "UFW before.rules is not writable: ${UFW_BEFORE_RULES}"
    fi
}

detect_external_interface() {
    local default_interfaces

    if [[ -z "$EXTERNAL_INTERFACE" ]]; then
        log "Detecting the external network interface."

        if ! default_interfaces="$(
            ip -4 route show default |
                awk '{
                    for (i = 1; i <= NF; i++) {
                        if ($i == "dev") {
                            print $(i + 1)
                        }
                    }
                }' |
                sort -u
        )"; then
            error "Failed to detect the external network interface."
        fi

        if [[ -z "$default_interfaces" ]]; then
            error "No IPv4 default route found. Set EXTERNAL_INTERFACE explicitly."
        fi

        if [[ "$default_interfaces" == *$'\n'* ]]; then
            error "Multiple default route interfaces found. Set EXTERNAL_INTERFACE explicitly."
        fi

        EXTERNAL_INTERFACE="$default_interfaces"
    fi

    if [[ ! "$EXTERNAL_INTERFACE" =~ ^[[:alnum:]_.:-]+$ ]]; then
        error "Invalid external interface name: ${EXTERNAL_INTERFACE}"
    fi

    if ! ip link show dev "$EXTERNAL_INTERFACE" >/dev/null 2>&1; then
        error "Network interface does not exist: ${EXTERNAL_INTERFACE}"
    fi

    log "External interface: ${EXTERNAL_INTERFACE}"
}

build_expected_block() {
    printf '%s\n' \
        "$BEGIN_MARKER" \
        "*nat" \
        ":POSTROUTING ACCEPT [0:0]" \
        "-A POSTROUTING -s ${VPN_SUBNET} -o ${EXTERNAL_INTERFACE} -j MASQUERADE" \
        "COMMIT" \
        "$END_MARKER"
}

check_existing_nat_configuration() {
    local begin_count
    local end_count
    local existing_block
    local expected_block
    local filter_count

    begin_count="$(grep -Fxc -- "$BEGIN_MARKER" "$UFW_BEFORE_RULES" || true)"
    end_count="$(grep -Fxc -- "$END_MARKER" "$UFW_BEFORE_RULES" || true)"

    if [[ "$begin_count" -ne 0 || "$end_count" -ne 0 ]]; then
        if [[ "$begin_count" -ne 1 || "$end_count" -ne 1 ]]; then
            error "Incomplete or duplicated WireGuard NAT markers found. Refusing to modify the configuration."
        fi

        existing_block="$(
            awk -v begin="$BEGIN_MARKER" -v end="$END_MARKER" '
                $0 == begin {
                    capture = 1
                }

                capture {
                    print
                }

                $0 == end {
                    exit
                }
            ' "$UFW_BEFORE_RULES"
        )"

        expected_block="$(build_expected_block)"

        if [[ "$existing_block" != "$expected_block" ]]; then
            error "Existing WireGuard NAT configuration differs from the expected settings. Refusing to overwrite it."
        fi

        log "Existing WireGuard NAT configuration is valid."
        return
    fi

    if grep -Fxq -- "*nat" "$UFW_BEFORE_RULES"; then
        error "An existing NAT table was found in UFW before.rules. Manual integration is required to avoid conflicts."
    fi

    filter_count="$(grep -Fxc -- "*filter" "$UFW_BEFORE_RULES" || true)"

    if [[ "$filter_count" -ne 1 ]]; then
        error "Expected exactly one *filter section in UFW before.rules."
    fi
}

persist_nat_configuration() {
    if grep -Fqx -- "$BEGIN_MARKER" "$UFW_BEFORE_RULES"; then
        return
    fi

    if ! TEMP_FILE="$(mktemp "${UFW_CONFIG_DIR}/.before.rules.wireguard.XXXXXX")"; then
        error "Failed to create a temporary UFW configuration file."
    fi

    if ! awk \
        -v begin="$BEGIN_MARKER" \
        -v end="$END_MARKER" \
        -v subnet="$VPN_SUBNET" \
        -v interface="$EXTERNAL_INTERFACE" '
            $0 == "*filter" && !inserted {
                print begin
                print "*nat"
                print ":POSTROUTING ACCEPT [0:0]"
                printf "-A POSTROUTING -s %s -o %s -j MASQUERADE\n", subnet, interface
                print "COMMIT"
                print end
                inserted = 1
            }

            {
                print
            }

            END {
                if (!inserted) {
                    exit 42
                }
            }
        ' "$UFW_BEFORE_RULES" > "$TEMP_FILE"; then
        error "Failed to insert the WireGuard NAT configuration."
    fi

    if ! chmod --reference="$UFW_BEFORE_RULES" "$TEMP_FILE"; then
        error "Failed to preserve UFW configuration permissions."
    fi

    if ! chown --reference="$UFW_BEFORE_RULES" "$TEMP_FILE"; then
        error "Failed to preserve UFW configuration ownership."
    fi

    if ! mv -f "$TEMP_FILE" "$UFW_BEFORE_RULES"; then
        error "Failed to publish the updated UFW configuration."
    fi

    TEMP_FILE=""

    log "Persistent WireGuard NAT configuration created."
}

configure_ufw_route() {
    local route_rule
    local added_rules

    route_rule="ufw route allow in on ${WG_INTERFACE} out on ${EXTERNAL_INTERFACE} from ${VPN_SUBNET}"

    if ! added_rules="$(ufw show added)"; then
        error "Failed to retrieve existing UFW rules."
    fi

    if grep -Fqx -- "$route_rule" <<< "$added_rules"; then
        log "WireGuard forwarding rule already exists."
        return
    fi

    log "Adding the WireGuard forwarding rule."

    if ! ufw route allow \
        in on "$WG_INTERFACE" \
        out on "$EXTERNAL_INTERFACE" \
        from "$VPN_SUBNET"; then
        error "Failed to add the WireGuard forwarding rule."
    fi

    if ! added_rules="$(ufw show added)"; then
        error "Failed to verify the WireGuard forwarding rule."
    fi

    if ! grep -Fqx -- "$route_rule" <<< "$added_rules"; then
        error "WireGuard forwarding rule verification failed."
    fi

    log "WireGuard forwarding rule configured successfully."
}

apply_nat_configuration() {
    local status

    if ! status="$(ufw status)"; then
        error "Failed to retrieve UFW status."
    fi

    if [[ "$status" == *"Status: active"* ]]; then
        log "UFW is active. Reloading firewall rules."

        if ! ufw reload; then
            error "Failed to reload UFW."
        fi

        if ! iptables -t nat -C POSTROUTING \
            -s "$VPN_SUBNET" \
            -o "$EXTERNAL_INTERFACE" \
            -j MASQUERADE; then
            error "WireGuard NAT rule verification failed."
        fi

        log "WireGuard NAT rule verified successfully."
    else
        log "UFW is inactive. NAT configuration and forwarding rule have been saved but not applied."
        log "The rules will be loaded when UFW is enabled."
    fi
}

main() {
    log "Starting WireGuard NAT configuration."

    check_root
    check_linux
    check_dependencies
    check_ipv4_forwarding
    check_ufw_configuration
    detect_external_interface
    check_existing_nat_configuration
    persist_nat_configuration
    configure_ufw_route
    apply_nat_configuration

    log "WireGuard NAT configuration completed."
    log "VPN subnet: ${VPN_SUBNET}"
    log "WireGuard interface: ${WG_INTERFACE}"
    log "External interface: ${EXTERNAL_INTERFACE}"
    log "UFW has not been enabled or disabled by this script."
}

main "$@"
