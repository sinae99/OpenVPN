# 03 — User Management (add / revoke clients)

Day-2 operations. Every command runs **on the server**, in the CA workspace unless
noted. Each device gets its **own** certificate so it can be revoked independently.

> **Scripts:** `./run/add-client.sh <name>` and `sudo ./run/revoke-client.sh <name>`

```bash
cd ~/openvpn-ca
```

> **Scripts:** [`../run/add-client.sh`](../run/add-client.sh) and
> [`../run/revoke-client.sh`](../run/revoke-client.sh) wrap the steps below.

---

## Add a new user

### 1. Build the client certificate

```bash
./easyrsa build-client-full alice nopass
```

Replace `alice` with the client name. This creates:

- `pki/issued/alice.crt`
- `pki/private/alice.key`

`nopass` = no passphrase on the key (convenient for a phone/laptop profile). Drop it
if you want the user to type a password to use the profile.

### 2. Build the `.ovpn` profile

A `.ovpn` is a single file that bundles the server address, connection options, and
the client's crypto material (CA cert, client cert, client key, TLS-auth key) inline.
The user imports this one file into their VPN app.

Create it with this template (fill in the four `cat` sections from the files on disk):

```conf
client
dev tun
proto udp
remote YOUR_SERVER_IP_OR_DOMAIN 1194
resolv-retry infinite
nobind
persist-key
persist-tun
remote-cert-tls server
cipher AES-256-GCM
verb 3
key-direction 1

<ca>
# paste contents of ~/openvpn-ca/pki/ca.crt
</ca>
<cert>
# paste contents of ~/openvpn-ca/pki/issued/alice.crt
</cert>
<key>
# paste contents of ~/openvpn-ca/pki/private/alice.key
</key>
<tls-auth>
# paste contents of ~/openvpn-ca/ta.key
</tls-auth>
```

Notes:

- `remote YOUR_SERVER_IP_OR_DOMAIN 1194` — your server's public IP and port.
- `remote-cert-tls server` — client refuses to connect to anything that isn't the
  real server certificate (prevents a rogue server from impersonating yours).
- `key-direction 1` — required companion to inline `<tls-auth>` (the server uses
  direction `0`, the client uses `1`).

### 3. Optional helper to build the profile automatically

Instead of pasting by hand, this snippet assembles `alice.ovpn` from the files on disk.
Run it from `~/openvpn-ca`:

```bash
CLIENT="alice"
SERVER_IP="YOUR_SERVER_IP_OR_DOMAIN"
PORT="1194"

{
  cat <<EOF
client
dev tun
proto udp
remote ${SERVER_IP} ${PORT}
resolv-retry infinite
nobind
persist-key
persist-tun
remote-cert-tls server
cipher AES-256-GCM
verb 3
key-direction 1
EOF
  echo "<ca>";       cat pki/ca.crt;                 echo "</ca>"
  echo "<cert>";     cat pki/issued/${CLIENT}.crt;   echo "</cert>"
  echo "<key>";      cat pki/private/${CLIENT}.key;  echo "</key>"
  echo "<tls-auth>"; cat ta.key;                     echo "</tls-auth>"
} > ${CLIENT}.ovpn

echo "Created ${CLIENT}.ovpn"
```

### 4. Deliver the profile to the user

Copy it to the device securely — **never email it or commit it to git** (it contains
a private key). From your laptop:

```bash
scp user@YOUR_SERVER_IP_OR_DOMAIN:~/openvpn-ca/alice.ovpn ./alice.ovpn
```

Then import `alice.ovpn` into the client app:

- **Windows** — OpenVPN GUI
- **macOS** — Tunnelblick or OpenVPN Connect
- **iOS / Android** — OpenVPN Connect
- **Linux** — `sudo openvpn --config alice.ovpn`, or import into NetworkManager

Delete the `.ovpn` from the server after delivery.

---

## Revoke a user

When a device is lost or a person leaves, revoke their certificate. Revocation works
because each client has a unique cert.

### 1. Revoke and rebuild the CRL

```bash
cd ~/openvpn-ca
./easyrsa revoke alice          # type "yes" to confirm
./easyrsa gen-crl               # regenerate the Certificate Revocation List
```

This produces `pki/crl.pem` — the list of certificates the server must reject.

### 2. Install the CRL where OpenVPN reads it

```bash
sudo cp ~/openvpn-ca/pki/crl.pem /etc/openvpn/server/crl.pem
```

### 3. Tell the server to check it (one-time config change)

Add this line to `/etc/openvpn/server/server.conf` if it isn't there yet:

```conf
crl-verify crl.pem
```

### 4. Reload OpenVPN

```bash
sudo systemctl restart openvpn-server@server
```

The revoked client can no longer connect, even though its certificate has not expired.
Every time you revoke another user, repeat steps 1–2 and restart — the server reads
the updated CRL.

---

## List existing certificates

The PKI database records every issued and revoked certificate:

```bash
cat ~/openvpn-ca/pki/index.txt
```

- Lines starting with `V` = valid
- Lines starting with `R` = revoked
- Lines starting with `E` = expired

---

## Rules of thumb

- **One certificate per device.** A phone and a laptop for the same person = two certs.
- **Never reuse or share** a client certificate — you lose the ability to revoke cleanly.
- **`.ovpn` files are secrets.** Treat them like passwords.
- **Back up `pki/`** (especially `ca.key`) somewhere safe and offline. Lose it and you
  must rebuild the entire PKI and re-issue every client.
