# 06 — Cloud private network routing

This is the same routing problem as `06-accessing-cloud-networks.md`, just written as a shorter note.

---

## What to do

- keep the VPN subnet off your cloud ranges
- push cloud routes to the client
- allow forwarding between `tun0` and the cloud NICs
- persist the NAT rule for the VPN subnet

---

## Safe example

```conf
server 10.8.0.0 255.255.255.0
push "route 10.20.10.0 255.255.255.0"
push "route 10.20.20.0 255.255.255.0"
push "route 10.30.0.0 255.255.0.0"
```

```bash
sudo iptables -A FORWARD -i tun0 -o ens3 -j ACCEPT
sudo iptables -A FORWARD -i tun0 -o ens7 -j ACCEPT
sudo iptables -A FORWARD -i ens3 -o tun0 -m state --state RELATED,ESTABLISHED -j ACCEPT
sudo iptables -A FORWARD -i ens7 -o tun0 -m state --state RELATED,ESTABLISHED -j ACCEPT
sudo iptables -t nat -A POSTROUTING -s 10.8.0.0/24 -o ens3 -j MASQUERADE
```

If a route still fails, check the cloud firewall / security groups next.
