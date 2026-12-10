# VPN Server Setup

A self-hosted VPN server setup project based on WireGuard, with Cloudflare integration for DNS management.

## Features

- Automated WireGuard installation.
- Server network configuration.
- Firewall and NAT setup.
- Client configuration generation.
- Cloudflare DNS integration.
- Secure VPN connection management.

## Technology Stack

- **VPN:** WireGuard
- **Primary operating system:** Ubuntu Server 24.04 LTS
- **Additional operating systems:** Debian 12 and Debian 13
- **Automation:** Bash
- **DNS management:** Cloudflare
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
├── .gitignore
├── LICENSE
└── README.md
```

## Requirements

- A Linux server with root or sudo access.
- A public IPv4 address or another reachable network configuration.
- A supported Linux distribution.
- A Cloudflare account for optional DNS integration.

## Configuration

The `config/server.conf.example` file is a template. Replace all placeholder values with actual configuration values before using it.

Never commit private keys, credentials, or generated client configurations.

## Security

Private keys, credentials, and generated client configurations must never be committed to the repository.

## License

Copyright (c) 2026 mykytapilec
