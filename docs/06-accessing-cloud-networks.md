# 06 — Access cloud private networks over VPN

If the VPN connects but private cloud hosts are unreachable, it is almost always a routing problem.

---

## The rule

Do not reuse the same subnet on `tun0` and on any cloud NIC.

Example layout:

| Interface | Subnet        | Role                    |
| --------- | ------------- | ----------------------- |
| `ens3`    | `10.20.10.0/24` | Cloud private network 1 |
| `ens7`    | `10.20.20.0/24` | Cloud private network 2 |
| `tun0`    | `10.20.20.0/24` | VPN clients, but wrong  |

If the VPN subnet overlaps a cloud subnet, Linux will pick the tunnel route first and the server will never reach the real cloud host.

---

## Fix it

### 1. Move the VPN to a safe subnet

Use something like `10.8.0.0/24` for the VPN network.

```conf
server 10.8.0.0 255.255.255.0
```

### 2. Push the cloud routes to clients

```conf
push "route 10.20.10.0 255.255.255.0"
push "route 10.20.20.0 255.255.255.0"
push "route 10.30.0.0 255.255.0.0"
```

If you only want cloud access, remove the full-tunnel line:

```conf
# push "redirect-gateway def1 bypass-dhcp"
```

### 3. Allow forwarding on the server

```bash
sudo iptables -A FORWARD -i tun0 -o ens3 -j ACCEPT
sudo iptables -A FORWARD -i tun0 -o ens7 -j ACCEPT
sudo iptables -A FORWARD -i ens3 -o tun0 -m state --state RELATED,ESTABLISHED -j ACCEPT
sudo iptables -A FORWARD -i ens7 -o tun0 -m state --state RELATED,ESTABLISHED -j ACCEPT
sudo netfilter-persistent save
```

### 4. Keep NAT on the VPN subnet only

```bash
sudo iptables -t nat -A POSTROUTING -s 10.8.0.0/24 -o ens3 -j MASQUERADE
sudo netfilter-persistent save
```

---

## Quick check

On the server:

```bash
ip route | grep -E 'tun0|10.20|10.30|10.8'
ip addr show tun0
```

On a connected client:

```bash
ip route | grep -E '10.20|10.30'
ping -c 3 10.20.20.66
ping -c 3 10.20.10.40
```

---

## Rule of thumb

The VPN subnet must never overlap any network you want to reach.
