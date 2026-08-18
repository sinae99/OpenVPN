# Run scripts

Edit [`config.env`](config.env) first, then run the scripts from this folder.

## Fast install
```bash
scp -r run user@YOUR_SERVER_IP:~/run
ssh user@YOUR_SERVER_IP
cd ~/run
chmod +x *.sh
sudo ./setup.sh
```

## What `setup.sh` does
| Step | Script | What it handles |
| ---- | ------ | ---------------- |
| 0 | `00-configure-apt-iran.sh` | Apt mirror and blocked repos |
| 1 | `01-install-packages.sh` | OpenVPN and Easy-RSA |
| 2 | `02-build-pki.sh` | CA, server cert, first client, DH, `ta.key` |
| 3 | `03-configure-server.sh` | Keys, server config, NAT, service |
| 4 | `04-fix-cloud-routing.sh` | Routes and forwarding for private networks |
| 5 | `make-client.sh` | Build the first `.ovpn` file |
| 6 | `verify.sh` | Basic health checks |

## Daily use
```bash
./add-client.sh alice
sudo ./revoke-client.sh alice
./verify.sh
```

## Main files
- `config.env` — your values
- `setup.sh` — full install
- `uninstall.sh` — remove the server
- `add-client.sh` — issue another client profile
- `revoke-client.sh` — revoke a client
- `verify.sh` — check the server

## Uninstall
```bash
sudo ./uninstall.sh
sudo ./uninstall.sh --purge
```
