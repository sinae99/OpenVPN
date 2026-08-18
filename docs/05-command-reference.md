# 05 — Command Reference (cheat sheet)

Every command from this setup, grouped by task. Copy-paste friendly. Adjust
`ens3`, `10.8.0.0/24`, and `YOUR_SERVER_IP_OR_DOMAIN` to your environment.

> **Scripts:** see [`../run/`](../run/) — `sudo ./setup.sh`, `./add-client.sh`, `sudo ./revoke-client.sh`, `./verify.sh`

---

## Install

```bash
sudo apt update
sudo apt upgrade -y
sudo apt install openvpn easy-rsa -y
```

## PKI / certificates (in ~/openvpn-ca)

```bash
mkdir ~/openvpn-ca && cd ~/openvpn-ca
cp -r /usr/share/easy-rsa/* .

./easyrsa init-pki                         # empty PKI structure
./easyrsa build-ca nopass                  # CA: ca.crt + private/ca.key
./easyrsa build-server-full server nopass  # server cert + key
./easyrsa build-client-full client1 nopass  # client cert + key
./easyrsa gen-dh                           # dh.pem
openvpn --genkey secret ta.key             # tls-auth key
```

## Install runtime keys

```bash
sudo mkdir -p /etc/openvpn/server /var/log/openvpn
sudo cp ~/openvpn-ca/pki/ca.crt             /etc/openvpn/server/
sudo cp ~/openvpn-ca/pki/issued/server.crt  /etc/openvpn/server/
sudo cp ~/openvpn-ca/pki/private/server.key /etc/openvpn/server/
sudo cp ~/openvpn-ca/pki/dh.pem             /etc/openvpn/server/
sudo cp ~/openvpn-ca/ta.key                 /etc/openvpn/server/
```

## Kernel routing (IP forwarding)

```bash
cat /proc/sys/net/ipv4/ip_forward                          # check (want 1)
echo 'net.ipv4.ip_forward = 1' | sudo tee /etc/sysctl.d/99-openvpn.conf
sudo sysctl --system                                       # apply now + on boot
```

## NAT / firewall

```bash
ip route                                                   # find internet iface (ens3)
sudo iptables -t nat -A POSTROUTING -s 10.8.0.0/24 -o ens3 -j MASQUERADE
sudo ufw allow 1194/udp                                    # if UFW active
sudo apt install iptables-persistent -y
sudo netfilter-persistent save                             # persist across reboot
```

## Service control (systemd)

```bash
sudo systemctl enable  openvpn-server@server               # start on boot
sudo systemctl start   openvpn-server@server               # start now
sudo systemctl status  openvpn-server@server               # health
sudo systemctl restart openvpn-server@server               # after config change
sudo systemctl stop    openvpn-server@server               # stop
```

## Verify

```bash
sudo ss -lunp | grep 1194                                  # listening on UDP 1194
ip addr show tun0                                          # tun0 = 10.8.0.1/24
sudo iptables -t nat -L POSTROUTING -n -v | grep MASQUERADE
sudo tail -f /var/log/openvpn/openvpn.log                  # live logs
sudo cat /var/log/openvpn/status.log                       # connected clients
```

## Add a user

```bash
cd ~/openvpn-ca
./easyrsa build-client-full alice nopass
# then build alice.ovpn (see 03-user-management.md) and deliver via scp
```

## Revoke a user

```bash
cd ~/openvpn-ca
./easyrsa revoke alice
./easyrsa gen-crl
sudo cp ~/openvpn-ca/pki/crl.pem /etc/openvpn/server/crl.pem
# ensure 'crl-verify crl.pem' is in server.conf, then:
sudo systemctl restart openvpn-server@server
```

## Inspect the PKI

```bash
cat ~/openvpn-ca/pki/index.txt      # V = valid, R = revoked, E = expired
```

## Diagnostics

```bash
sudo journalctl -u openvpn-server@server -n 50 --no-pager
sudo conntrack -L | grep 10.8.0.    # live NAT translations (needs conntrack-tools)
ping -c 3 1.1.1.1                    # server's own internet
```
