# Security

## Private Keys

- Generate unique private keys for the server and every client.
- Never commit private keys to version control.
- Store private keys with restrictive filesystem permissions.
- Never include private keys in logs.

## Server Security

- Keep the operating system updated.
- Restrict SSH access.
- Allow only required network ports.
- Use firewall rules to control incoming and forwarded traffic.
- Disable unnecessary services.

## WireGuard Security

- Use unique peer configurations.
- Remove revoked clients from the server configuration.
- Restrict client network access when appropriate.
- Use secure key generation.

## Cloudflare Security

- Use API tokens instead of Global API Keys.
- Grant only the required DNS permissions.
- Store credentials outside the repository.
- Never expose API tokens in scripts or documentation.

## Repository Security

The following data must never be committed:

- Private keys.
- API tokens.
- Server credentials.
- Generated client configurations.
- Environment files containing secrets.
