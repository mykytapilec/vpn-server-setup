# VPN Server Setup

A self-hosted VPN server setup project based on WireGuard. It provides Bash scripts for installing WireGuard, configuring the server, managing network settings, and generating client configurations.

## Roadmap

This project is based on the following roadmap.sh project:

[VPN Server Setup — roadmap.sh](https://roadmap.sh/projects/vpn-server-setup)

## Features

- Automated WireGuard installation.
- Server key generation.
- WireGuard server configuration and validation.
- Persistent IPv4 forwarding configuration.
- Firewall configuration with UFW.
- NAT configuration for VPN traffic.
- WireGuard service management with systemd.
- Client key and configuration generation.
- Support for multiple VPN clients.

## Technology Stack

- **VPN:** WireGuard
- **Primary operating system:** Ubuntu Server 24.04 LTS
- **Additional operating systems:** Debian 12 and Debian 13
- **Automation:** Bash
- **Firewall:** UFW
- **Service management:** systemd
- **DNS management:** Cloudflare (optional, external DNS management)
- **Infrastructure:** Linux server or VPS

## Project Structure

```text
.
├── config/
│   └── server.conf.example
├── docs/
│   ├── architecture.md
│   ├── installation.md
│   └── security.md
├── scripts/
│   ├── add-wireguard-client.sh
│   ├── configure-firewall.sh
│   ├── configure-ip-forwarding.sh
│   ├── configure-nat.sh
│   ├── configure-wireguard-server.sh
│   ├── enable-wireguard-service.sh
│   ├── generate-wireguard-keys.sh
│   ├── install-wireguard.sh
│   └── validate-wireguard-config.sh
├── .gitignore
├── LICENSE
└── README.md
```

## Requirements

- Ubuntu Server 24.04 LTS, Debian 12, or Debian 13.
- A Linux server or VPS with root or sudo access.
- A public IPv4 address or another reachable network configuration.
- A network interface with internet connectivity.
- The ability to configure the required UDP port.
- systemd for WireGuard service management.

## Installation

Follow the complete installation guide:

[Installation Guide](docs/installation.md)

The installation workflow includes:

1. Installing WireGuard.
2. Generating server keys.
3. Creating and validating the server configuration.
4. Enabling IPv4 forwarding.
5. Configuring firewall rules.
6. Configuring NAT.
7. Enabling and starting the WireGuard service.
8. Generating client configurations.
9. Importing client configurations into WireGuard applications.

## Network Configuration

The default server configuration uses:

| Setting | Default |
|---|---|
| WireGuard interface | `wg0` |
| VPN subnet | `10.8.0.0/24` |
| Server VPN address | `10.8.0.1/24` |
| WireGuard UDP port | `51820` |
| Default client DNS | `1.1.1.1` |
| Default client AllowedIPs | `0.0.0.0/0` |

These defaults may be adjusted when extending the project.

## Cloudflare Integration

Cloudflare is optional and is not required to operate the VPN server.

It may be used for external DNS record management. The VPN server must remain directly reachable through its public network endpoint.

Cloudflare DNS records used for WireGuard must resolve to the server's reachable address. Standard HTTP proxying does not proxy WireGuard UDP traffic.

## Security

- Never commit private keys, credentials, or generated client configurations.
- Protect server private keys and client configuration files.
- Use restricted file permissions for sensitive files.
- Keep the server operating system and WireGuard packages updated.
- Allow only the network traffic required by the deployment.
- Review firewall and NAT configuration before exposing the server.

See [Security Guide](docs/security.md) for additional information.

## Testing

Shell syntax checks can be performed with `bash -n`.

Full functional verification requires a supported Linux server with root privileges, systemd, WireGuard, and UFW.

Client connectivity, public IP verification, and DNS leak testing must be performed using an actual VPN client connected to the deployed server.

## License

Copyright (c) 2026 mykytapilec

Licensed under the MIT License.
