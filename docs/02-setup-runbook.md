# 02 — Setup Runbook (build from scratch)

Rebuild the whole VPN on a blank Ubuntu 22.04 server. Every command has a one-line
explanation. Run everything as root or with `sudo`.

**Assumptions:** fresh Ubuntu 22.04, public IP `YOUR_SERVER_IP_OR_DOMAIN`, internet interface
`ens3`. Adjust values to match your box (find the interface with `ip route`).

> **Prefer scripts?** The same steps are automated in [`../run/setup.sh`](../run/setup.sh).
> This doc is the manual walkthrough with explanations.

---

## Step 1 — Install packages

```bash
sudo apt update
```

Refreshes the package index only. No software is installed; Linux just updates its
metadata about what versions are available.

```bash
sudo apt upgrade -y
```

Upgrades already-installed packages to current versions.

```bash
sudo apt install openvpn easy-rsa -y
```

Installs two things:

- **openvpn** — the VPN daemon.
- **easy-rsa** — a "certificate factory" of scripts that build the CA, server, and
  client certificates.

---

## Step 2 — Create the CA workspace

```bash
mkdir ~/openvpn-ca
cd ~/openvpn-ca
cp -r /usr/share/easy-rsa/* .
```

Creates a local workspace and copies the Easy-RSA scripts into it. Easy-RSA never
touches system directories — all certificate work happens here, isolated and easy to
back up. Nothing here belongs to OpenVPN itself yet.

---

## Step 3 — Initialize the PKI

```bash
./easyrsa init-pki
```

Creates an empty `pki/` directory (with `private/`, `reqs/`, etc.). No certificates
exist yet — this just lays out the structure.

---

## Step 4 — Build the Certificate Authority

```bash
./easyrsa build-ca nopass
```

Creates:

- `pki/ca.crt` — the CA public certificate (safe to distribute)
- `pki/private/ca.key` — the CA private key

> **`ca.key` must never leave the server.** It signs every future certificate.
> Use `nopass` for an unattended lab; drop it to protect the CA key with a passphrase.

---

## Step 5 — Build the server certificate

```bash
./easyrsa build-server-full server nopass
```

Creates `pki/issued/server.crt` and `pki/private/server.key`. The server proves its
identity to clients with these. `nopass` means no passphrase, so the daemon can start
unattended on boot.

---

## Step 6 — Build the first client certificate

```bash
./easyrsa build-client-full client1 nopass
```

Creates `pki/issued/client1.crt` and `pki/private/client1.key`. **Each client device needs
its own certificate** — never reuse one. (See [`03-user-management.md`](03-user-management.md)
to add more.)

---

## Step 7 — Diffie-Hellman parameters

```bash
./easyrsa gen-dh
```

Creates `pki/dh.pem`, used during the TLS key exchange to negotiate a fresh shared
secret (forward secrecy). This can take a minute or two.

---

## Step 8 — TLS authentication key

```bash
openvpn --genkey secret ta.key
```

Creates `ta.key`. It HMAC-signs every control-channel packet, blocking scanners, DoS,
and unauthorized TLS attempts before any certificate work happens.

---

## Step 9 — Install the runtime keys

```bash
sudo mkdir -p /etc/openvpn/server
```

OpenVPN reads its runtime files from here.

```bash
sudo cp ~/openvpn-ca/pki/ca.crt                 /etc/openvpn/server/
sudo cp ~/openvpn-ca/pki/issued/server.crt      /etc/openvpn/server/
sudo cp ~/openvpn-ca/pki/private/server.key     /etc/openvpn/server/
sudo cp ~/openvpn-ca/pki/dh.pem                 /etc/openvpn/server/
sudo cp ~/openvpn-ca/ta.key                     /etc/openvpn/server/
```

Copies the five files OpenVPN needs at startup: CA cert, server cert, server key,
DH params, and the TLS-auth key.

---

## Step 10 — Server configuration

Write `/etc/openvpn/server/server.conf`:

```conf
# --- Network ---
port 1194
proto udp
dev tun

# --- VPN subnet: server takes 10.8.0.1, clients get 10.8.0.2+ ---
server 10.8.0.0 255.255.255.0
topology subnet

# --- PKI / crypto material ---
ca   ca.crt
cert server.crt
key  server.key
dh   dh.pem
tls-auth ta.key 0

# --- Cipher (AEAD) ---
cipher AES-256-GCM
data-ciphers AES-256-GCM:AES-128-GCM

# --- Full tunnel: send all client traffic through the VPN ---
push "redirect-gateway def1 bypass-dhcp"
push "dhcp-option DNS 1.1.1.1"

# --- Health / stability ---
keepalive 10 120
persist-key
persist-tun
explicit-exit-notify 1

# --- Drop root privileges after startup ---
user nobody
group nogroup

# --- Logging ---
status /var/log/openvpn/status.log
log-append /var/log/openvpn/openvpn.log
verb 3
```

Key directives explained:

| Directive | Meaning |
| --------- | ------- |
| `port 1194` / `proto udp` | Listen on UDP 1194 (default; UDP has lower overhead than TCP). |
| `dev tun` | Create the `tun0` layer-3 interface. |
| `server 10.8.0.0 255.255.255.0` | Define the VPN subnet; clients get `10.8.0.x`. |
| `push "redirect-gateway def1"` | Client changes its default route → full-tunnel. |
| `push "dhcp-option DNS 1.1.1.1"` | Client uses this DNS → avoids DNS leaks. |
| `cipher AES-256-GCM` | Data-channel encryption. |
| `user nobody` / `group nogroup` | Drop root after startup for safety. |

Make sure the log directory exists:

```bash
sudo mkdir -p /var/log/openvpn
```

---

## Step 11 — Enable IP forwarding

```bash
cat /proc/sys/net/ipv4/ip_forward
```

Shows current state: `0` = not forwarding, `1` = acting as a router. We need `1`.
Set it persistently:

```bash
echo 'net.ipv4.ip_forward = 1' | sudo tee /etc/sysctl.d/99-openvpn.conf
sudo sysctl --system
```

`sysctl --system` reloads all kernel networking config so the change applies now and
on every boot.

---

## Step 12 — Find the internet interface

```bash
ip route
```

Look for the `default via ... dev ens3` line. `ens3` is the internet-facing NIC —
you need its name for the NAT rule below.

---

## Step 13 — Configure NAT (MASQUERADE)

```bash
sudo iptables -t nat -A POSTROUTING -s 10.8.0.0/24 -o ens3 -j MASQUERADE
```

The single most important command. It rewrites the source of client packets
(`10.8.0.x`) to the server's public IP so replies can find their way back.
Without it, clients connect but have **no internet**. (Full explanation in
[`01-concepts.md`](01-concepts.md#nat--masquerade--the-most-important-piece).)

---

## Step 14 — Start OpenVPN

```bash
sudo systemctl enable openvpn-server@server     # start on boot
sudo systemctl start  openvpn-server@server     # start now
sudo systemctl status openvpn-server@server     # check
```

In the status output, look for:

```
Initialization Sequence Completed
```

That line means everything loaded successfully.

---

## Step 15 — Verify it is listening

```bash
sudo ss -lunp | grep 1194
```

Should show OpenVPN listening on `UDP 1194`.

---

## Step 16 — Firewall

```bash
sudo ufw allow 1194/udp
```

Allows VPN traffic if UFW is active. On this box UFW was inactive, so iptables handles
filtering directly — but run this anyway so it is correct if UFW is ever enabled.

> Also open **UDP 1194** in your cloud provider's firewall / security group, or nothing
> reaches the server.

---

## Step 17 — Persist iptables across reboots

The MASQUERADE rule lives only in memory and disappears on reboot. Make it permanent:

```bash
sudo apt install iptables-persistent -y
sudo netfilter-persistent save
```

`iptables-persistent` loads saved rules on boot; `netfilter-persistent save` writes
the current rules to disk. Without this: reboot → MASQUERADE gone → VPN loses internet.

---

## Step 18 — Generate the client profile

Build a single `.ovpn` file that bundles the server address and all the client's
crypto material. See [`03-user-management.md`](03-user-management.md) for the exact
procedure — it is the same process you'll use for every future user.

---

## Files created by this runbook

```
# On the server, under /etc/openvpn/server/
ca.crt  server.crt  server.key  dh.pem  ta.key  server.conf

# In the CA workspace ~/openvpn-ca/pki/
ca.crt  private/ca.key  issued/server.crt  private/server.key
issued/client1.crt  private/client1.key  dh.pem

# Client profile
client1.ovpn
```

Next: [`03-user-management.md`](03-user-management.md) — add and revoke users.
