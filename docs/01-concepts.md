# 01 — Network Concepts Behind the VPN

This is the "why". Read it once and the setup runbook will make sense line by line.

---

## What is OpenVPN?

OpenVPN is a VPN **daemon**. It creates an encrypted tunnel between two endpoints
(a client and the server). Internally it creates a **virtual network interface**,
usually called `tun0`.

That interface behaves like a real network card: the Linux kernel routes packets
through it. The difference is that anything written to `tun0` is encrypted by
OpenVPN and shipped to the other side over UDP, then decrypted and re-injected into
the network stack there.

---

## TUN vs TAP

OpenVPN can create two kinds of virtual interface.

| | **TUN** (what we use) | **TAP** |
| --- | --- | --- |
| OSI layer | Layer 3 | Layer 2 |
| Carries | IP packets | Ethernet frames |
| Behaves like | A router / routed network | A switch |
| Typical use | Remote access, internet tunneling | Bridging, legacy LAN games |
| Example | `10.8.0.0/24` routed subnet | One flat broadcast domain |

Almost everyone uses **TUN**. It is lighter (no Ethernet framing/broadcast noise)
and it is all you need to route IP traffic to the internet.

---

## Why PKI (and not passwords)?

By default OpenVPN does **not** authenticate with usernames and passwords. It uses
**certificates**. A certificate proves identity — think of it as a passport that a
trusted authority has stamped.

Every participant holds a key pair:

- **Server**: a certificate + private key
- **Each client**: its own certificate + private key

Both sides trust the same **Certificate Authority (CA)**. When a client connects,
each side presents its certificate; because both were signed by the same CA, they
can verify each other without ever sharing a password.

### The three roles

1. **CA (Certificate Authority)** — the root of trust. Its private key (`ca.key`)
   signs every other certificate. If someone steals `ca.key`, they can mint
   certificates and impersonate anyone. It must never leave the server.
2. **Server certificate** — proves "I am the real VPN server" to clients.
3. **Client certificate** — proves "I am an authorized client" to the server.
   One per device, so a single device can be revoked without affecting others.

### PKI directory layout

Easy-RSA manages all of this inside a `pki/` folder:

```
openvpn-ca/
└── pki/
    ├── ca.crt              # CA public certificate (safe to share)
    ├── private/
    │   ├── ca.key          # CA private key — NEVER leaves the server
    │   ├── server.key      # server private key
    │   └── <client>.key    # each client's private key
    ├── issued/
    │   ├── server.crt      # signed server certificate
    │   └── <client>.crt    # signed client certificates
    ├── reqs/               # certificate signing requests (CSRs)
    ├── index.txt           # database of every issued/revoked cert
    └── serial              # next serial number to assign
```

---

## Diffie-Hellman (DH) parameters

`dh.pem` holds Diffie-Hellman parameters. DH is the math that lets two sides agree
on a **shared secret over an insecure channel** without ever transmitting the secret
itself. It is what gives the TLS handshake **forward secrecy**: even if a long-term
key leaks later, past sessions stay private because each session negotiated a fresh
ephemeral key.

> Modern OpenVPN with elliptic-curve certs can skip a static `dh.pem`, but generating
> it (`./easyrsa gen-dh`) keeps the classic RSA setup fully compatible.

---

## TLS authentication key (`ta.key`)

`ta.key` is a shared static key added with `tls-auth`. It puts an **HMAC signature**
on every control-channel packet. The server silently drops any packet that is not
signed correctly.

What it buys you:

- **Blocks random scanners** — port scanners and unauthenticated probes never even
  start a TLS handshake.
- **DoS protection** — the server spends no CPU on TLS for unsigned packets.
- **Hides the service** — to anyone without `ta.key`, the port looks dead.

It is a pre-authentication gate that sits *in front of* the certificate handshake.

---

## Cipher: `AES-256-GCM`

The symmetric cipher that encrypts the actual data once the handshake is done.
GCM (Galois/Counter Mode) is an **AEAD** cipher: it encrypts **and** authenticates
in one step, so a tampered packet is detected and dropped. It is fast (hardware
AES on modern CPUs) and is the current recommended default.

---

## IP forwarding — turning Linux into a router

By default a Linux box will **not** forward packets between interfaces; it only
handles traffic addressed to itself. Check it with:

```bash
cat /proc/sys/net/ipv4/ip_forward
```

- `0` → do not forward (default). VPN clients could reach the server but nothing beyond it.
- `1` → Linux forwards packets between interfaces, i.e. it becomes a **router**.

We need `1` so packets arriving on `tun0` (from VPN clients) can be forwarded out
`ens3` (to the internet). This is set persistently in `/etc/sysctl.d/`.

---

## NAT / MASQUERADE — the most important piece

A VPN client has an address like `10.8.0.2`. That is a **private** address (RFC 1918);
it cannot exist on the public internet. If the server forwarded that packet as-is,
no reply could ever find its way back.

**NAT (Network Address Translation)** fixes this. The `MASQUERADE` target rewrites
the source address of outbound client packets to the server's public IP:

```
client packet:   src 10.8.0.2  →  dst 1.1.1.1
after MASQUERADE: src YOUR_SERVER_IP_OR_DOMAIN → dst 1.1.1.1
```

The kernel remembers this translation in its **connection tracking** table. When the
reply comes back to `YOUR_SERVER_IP_OR_DOMAIN`, the kernel reverses the translation and sends
it back down the tunnel to `10.8.0.2`. This is exactly how a home router shares one
public IP among many devices.

Without this one rule, **VPN clients cannot reach the internet.**

---

## Full-tunnel routing (`redirect-gateway`)

`push "redirect-gateway def1"` tells each client to change its **default route** when
it connects. After that, *all* the client's internet traffic flows:

```
Laptop → VPN tunnel → Server → Internet
```

This is "full tunnel". It also means DNS should be pushed
(`push "dhcp-option DNS 1.1.1.1"`) so the client doesn't leak DNS queries to its
local network.

---

## The Linux components involved

| Component | Role in this setup |
| --------- | ------------------ |
| **Kernel routing table** | Decides which interface a packet leaves by (`ip route`). |
| **TUN driver** | Provides the `tun0` virtual interface. |
| **Netfilter / iptables** | Performs NAT (MASQUERADE) and filtering. |
| **conntrack** | Remembers NAT translations so replies return correctly. |
| **OpenVPN daemon** | Encrypts/decrypts, manages the TLS control channel. |
| **systemd** | Starts OpenVPN on boot and supervises it. |
| **OpenSSL / Easy-RSA** | Build and sign the certificates (the PKI). |

---

## End-to-end packet flow

```
Client opens a browser
        │
        ▼
Packet enters tun0 on the client
        │
        ▼
OpenVPN encrypts the packet (AES-256-GCM)
        │
        ▼
Encrypted UDP packet leaves the client, crosses the internet
        │
        ▼
Arrives on ens3 at YOUR_SERVER_IP_OR_DOMAIN:1194
        │
        ▼
OpenVPN verifies tls-auth HMAC, then decrypts
        │
        ▼
Kernel routing: packet is for the internet → forward
        │
        ▼
iptables NAT (MASQUERADE): src becomes YOUR_SERVER_IP_OR_DOMAIN
        │
        ▼
Packet goes out ens3 to the internet
        │
        ▼
Response returns to YOUR_SERVER_IP_OR_DOMAIN
        │
        ▼
Reverse NAT (conntrack) → dst becomes 10.8.0.2
        │
        ▼
OpenVPN encrypts, sends back down the tunnel
        │
        ▼
Client decrypts and receives the packet
```

Next: [`02-setup-runbook.md`](02-setup-runbook.md) turns all of this into commands.
