# 04 — Verify & Troubleshoot

How to confirm the server is healthy, and how to fix the failures you'll actually hit.

---

## Health checks (run these first)

```bash
# 1. Is the service running?
sudo systemctl status openvpn-server@server

# 2. Is it listening on UDP 1194?
sudo ss -lunp | grep 1194

# 3. Does the tun0 interface exist with the right IP?
ip addr show tun0            # expect 10.8.0.1/24

# 4. Is IP forwarding on?
cat /proc/sys/net/ipv4/ip_forward     # expect 1

# 5. Is the NAT rule present?
sudo iptables -t nat -L POSTROUTING -n -v | grep 10.8.0.0

# 6. Live logs
sudo tail -f /var/log/openvpn/openvpn.log
```

A healthy server shows `active (running)`, a listening UDP socket, `tun0` at
`10.8.0.1`, forwarding = `1`, and a MASQUERADE rule for `10.8.0.0/24`.

---

## Symptom → cause → fix

### Client connects but has no internet

The classic one. Almost always NAT or forwarding.

```bash
# Check forwarding
cat /proc/sys/net/ipv4/ip_forward         # must be 1

# Check the NAT rule exists
sudo iptables -t nat -L POSTROUTING -n -v | grep MASQUERADE
```

Fixes:

```bash
# Re-enable forwarding
echo 'net.ipv4.ip_forward = 1' | sudo tee /etc/sysctl.d/99-openvpn.conf
sudo sysctl --system

# Re-add NAT (use YOUR internet interface from `ip route`)
sudo iptables -t nat -A POSTROUTING -s 10.8.0.0/24 -o ens3 -j MASQUERADE
sudo netfilter-persistent save
```

> If the interface name is wrong (not `ens3`), the rule matches nothing. Confirm with
> `ip route | grep default`.

### Internet worked, then broke after a reboot

The MASQUERADE rule was never persisted, so it vanished on reboot.

```bash
sudo apt install iptables-persistent -y
sudo iptables -t nat -A POSTROUTING -s 10.8.0.0/24 -o ens3 -j MASQUERADE
sudo netfilter-persistent save
```

### Client can't connect at all (times out)

The port isn't reachable. Check, in order:

1. **Cloud firewall / security group** — UDP 1194 must be allowed. This is the most
   common cause and is invisible from inside the server.
2. **Host firewall:** `sudo ufw status` → allow if active: `sudo ufw allow 1194/udp`.
3. **Server actually listening:** `sudo ss -lunp | grep 1194`.
4. **Client config `remote`** points at the right IP and port.
5. **proto mismatch** — server `proto udp`, client must also be `udp`.

### `TLS handshake failed` / `TLS key negotiation failed`

Usually the `tls-auth` / `ta.key` direction or a cert mismatch.

- Server config: `tls-auth ta.key 0`. Client (inline): `key-direction 1`. They must
  be opposite.
- The client's `<ca>` block must be the **same** `ca.crt` that signed its certificate.
- Server time and client time must be sane (certs are time-validated). Check `date`.

### `VERIFY ERROR: ... certificate has expired` or `... revoked`

- **Expired:** re-issue the client cert (`./easyrsa build-client-full <name> nopass`)
  and rebuild the `.ovpn`.
- **Revoked:** intended — the cert is in the CRL. If it should work, you revoked the
  wrong one; issue a new cert.

### DNS not working (browsing by IP works, by name doesn't)

DNS isn't being pushed or is being overridden.

- Confirm `push "dhcp-option DNS 1.1.1.1"` is in `server.conf`.
- On Linux clients, the resolver may ignore pushed DNS; ensure `update-resolv-conf`
  / `systemd-resolved` integration is active, or set DNS manually.

### Service won't start

```bash
sudo systemctl status openvpn-server@server
sudo journalctl -u openvpn-server@server -n 50 --no-pager
```

Common causes:

- A path in `server.conf` is wrong or a file (`ca.crt`, `server.key`, `dh.pem`,
  `ta.key`) is missing from `/etc/openvpn/server/`.
- The log directory doesn't exist: `sudo mkdir -p /var/log/openvpn`.
- Syntax error in `server.conf` — the journal names the offending line.

---

## Useful one-off diagnostics

```bash
# Which clients are currently connected
sudo cat /var/log/openvpn/status.log

# Watch NAT translations happen in real time (install conntrack-tools)
sudo conntrack -L | grep 10.8.0.

# Confirm the server can itself reach the internet
ping -c 3 1.1.1.1

# Restart cleanly after any config change
sudo systemctl restart openvpn-server@server
```
