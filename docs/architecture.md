# Architecture

## Overview

The project provides an automated setup for a self-hosted WireGuard VPN server.

Cloudflare is used for DNS management and optional infrastructure integration. It does not host the WireGuard server.

## Components

### VPN Server

The VPN server runs WireGuard on a supported Linux distribution.

Primary operating system:
- Ubuntu Server 24.04 LTS

Additional supported systems:
- Debian 12
- Debian 13

### WireGuard

WireGuard provides encrypted communication between the server and connected clients.

### Cloudflare

Cloudflare provides:
- DNS record management.
- DNS API integration.
- Domain management.

Cloudflare Tunnel is not used as a replacement for the WireGuard UDP endpoint.

### VPN Clients

Clients connect to the server using individual WireGuard configurations and cryptographic keys.

## Network Architecture

1. A client initiates a WireGuard connection.
2. The connection reaches the server through its public IP address.
3. WireGuard authenticates the client.
4. Encrypted traffic is routed through the VPN interface.
5. The server forwards permitted traffic to the external network.

## Security Principles

- Generate unique keys for each client.
- Restrict access to the WireGuard listening port.
- Never expose private keys.
- Use least-privilege access.
- Keep the server and its packages updated.
