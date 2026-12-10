# Installation

## Supported Operating Systems

The project targets the following Linux distributions:

| Distribution | Version | Support |
|---|---|---|
| Ubuntu Server | 24.04 LTS | Primary |
| Debian | 12 | Additional |
| Debian | 13 | Additional |

## Prerequisites

Before installation, ensure that:

- You have access to a Linux server.
- You have sudo privileges.
- The server has a reachable network interface.
- The required UDP port can be opened.
- You have access to a terminal.

## Installation Workflow

The automated installation process will include:

1. Detecting the operating system.
2. Updating package repositories.
3. Installing WireGuard.
4. Generating server keys.
5. Configuring the WireGuard interface.
6. Enabling IP forwarding.
7. Configuring firewall and NAT.
8. Enabling the WireGuard service.

## Cloudflare Integration

Cloudflare DNS integration will be optional.

A Cloudflare API token with restricted DNS permissions may be used to manage VPN-related DNS records.

The VPN server must remain independently reachable through its public network endpoint.

## Post-Installation

After installation:

- Verify the WireGuard service status.
- Check the network interface.
- Verify firewall rules.
- Generate a client configuration.
- Test VPN connectivity.
