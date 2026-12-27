"""Packs netdash_agent.py into one install script to copy to the server."""
import pathlib
here = pathlib.Path(__file__).parent
agent = (here / "netdash_agent.py").read_text()
(here / "install-netdash-agent.sh").write_text(f"""#!/bin/sh
# Installs the NetDash stats agent as a service. Run with: sudo sh install-netdash-agent.sh
set -e
IP=$(tailscale ip -4 | head -n 1)
[ -n "$IP" ] || {{ echo "Tailscale is not connected"; exit 1; }}
mkdir -p /opt/netdash
cat > /opt/netdash/agent.py <<'NETDASH_AGENT'
{agent}NETDASH_AGENT
cat > /etc/systemd/system/netdash-agent.service <<UNIT
[Unit]
Description=NetDash stats agent
After=network-online.target tailscaled.service

[Service]
ExecStart=$(command -v python3) /opt/netdash/agent.py $IP
DynamicUser=yes
ProtectSystem=strict
NoNewPrivileges=yes
Restart=always
RestartSec=10

[Install]
WantedBy=multi-user.target
UNIT
# A root timer records container states (and gluetun's health, for Mullvad), so the
# network-facing agent never needs access to Docker.
DOCKER=$(command -v docker || true)
if [ -n "$DOCKER" ]; then
rm -f /opt/netdash/has-gluetun
if "$DOCKER" inspect gluetun >/dev/null 2>&1; then touch /opt/netdash/has-gluetun; fi
cat > /opt/netdash/vpn.sh <<'VPN'
#!/bin/sh
mkdir -p /run/netdash
chmod 755 /run/netdash
if list=$(docker ps -a --format '{{{{.State}}}}|{{{{.Status}}}}|{{{{.Names}}}}' 2>/dev/null); then
  echo "$list" > /run/netdash/docker
  chmod 644 /run/netdash/docker
fi
if [ -f /opt/netdash/has-gluetun ]; then
  s=$(docker inspect -f '{{{{if .State.Running}}}}{{{{.State.Health.Status}}}}{{{{else}}}}stopped{{{{end}}}}' gluetun 2>/dev/null)
  echo "${{s:-missing}}" > /run/netdash/vpn
  chmod 644 /run/netdash/vpn
fi
VPN
cat > /etc/systemd/system/netdash-vpn.service <<UNIT
[Unit]
Description=Record Docker container states for NetDash

[Service]
Type=oneshot
Environment=PATH=$(dirname "$DOCKER"):/usr/bin:/bin
ExecStart=/bin/sh /opt/netdash/vpn.sh
UNIT
cat > /etc/systemd/system/netdash-vpn.timer <<UNIT
[Unit]
Description=Check Docker containers for NetDash every minute

[Timer]
OnBootSec=30
OnUnitActiveSec=60
AccuracySec=5

[Install]
WantedBy=timers.target
UNIT
systemctl daemon-reload
systemctl enable --now netdash-vpn.timer >/dev/null
systemctl start netdash-vpn.service
fi
systemctl daemon-reload
systemctl enable netdash-agent >/dev/null
systemctl restart netdash-agent
sleep 2
echo "Testing http://$IP:9785/stats"
python3 -c "import urllib.request;print(urllib.request.urlopen('http://$IP:9785/stats',timeout=5).read().decode())"
""")
