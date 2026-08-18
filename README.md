# OpenVPN Server on Ubuntu 22.04

I built this to keep my OpenVPN setup simple, repeatable, and easy to rebuild.

## What it does
- builds a certificate-based OpenVPN server on Ubuntu 22.04
- routes client traffic through the target server
- supports split tunnel or full tunnel
- lets me add and revoke client profiles later

## Before you start
- a fresh Ubuntu 22.04 VPS
- sudo access on the target server
- a public IP or domain for the server
- the interface names from `ip route`

## Quick start
1. Open `run/config.env` and fill in your values.
2. Copy the `run/` folder to the server.
3. Run `sudo ./setup.sh` from inside `run/`.
4. Download the generated `.ovpn` file.
5. Import it in your VPN client.

## Day 2
- `./add-client.sh alice`
- `sudo ./revoke-client.sh alice`
- `./verify.sh`

## Learn it
- `docs/01-concepts.md` for the why
- `docs/02-setup-runbook.md` for the full build
- `docs/03-user-management.md` for client add/revoke
- `docs/04-troubleshooting.md` for the common breakages
- `docs/05-command-reference.md` for quick commands
- `docs/06-accessing-cloud-networks.md` for private network access

## Notes
- keep `ca.key` on the server only
- never commit `.ovpn`, `*.key`, or `*.crt`
- give each device its own certificate
