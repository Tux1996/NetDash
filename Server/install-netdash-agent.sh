#!/bin/sh
# Installs the NetDash stats agent as a service. Run with: sudo sh install-netdash-agent.sh
set -e
IP=$(tailscale ip -4 | head -n 1)
[ -n "$IP" ] || { echo "Tailscale is not connected"; exit 1; }
mkdir -p /opt/netdash
cat > /opt/netdash/agent.py <<'NETDASH_AGENT'
#!/usr/bin/env python3
"""Read-only server stats for NetDash. Listens only on the address given (use the Tailscale IP)."""
import json, os, re, shutil, socket, subprocess, sys, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT = 9785
# Both are written by netdash-vpn.timer, so this process never needs access to Docker.
VPN_FILE = "/run/netdash/vpn"
DOCKER_FILE = "/run/netdash/docker"
REAL_FS = {"ext2", "ext3", "ext4", "xfs", "btrfs", "zfs", "f2fs", "ntfs", "ntfs3", "fuseblk", "exfat", "fuse.mergerfs"}


def read(path):
    try:
        with open(path) as f:
            return f.read().strip()
    except OSError:
        return ""


def run(*cmd):
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=2).stdout
    except Exception:
        return ""


def temperature():
    """CPU temperature in Celsius, or None."""
    base = "/sys/class/hwmon"
    for h in sorted(os.listdir(base)) if os.path.isdir(base) else []:
        if read(f"{base}/{h}/name") in ("coretemp", "k10temp", "zenpower", "cpu_thermal"):
            values = [int(v) for i in range(1, 33) if (v := read(f"{base}/{h}/temp{i}_input")).isdigit()]
            if values:
                return round(max(values) / 1000, 1)
    zones = "/sys/class/thermal"
    values = [int(v) for z in (os.listdir(zones) if os.path.isdir(zones) else [])
              if z.startswith("thermal_zone") and (v := read(f"{zones}/{z}/temp")).isdigit()]
    return round(max(values) / 1000, 1) if values else None


def cpu_percent():
    def sample():
        f = [int(x) for x in read("/proc/stat").split("\n")[0].split()[1:9]]
        return sum(f), f[3] + f[4]
    try:
        total1, idle1 = sample()
        time.sleep(0.3)
        total2, idle2 = sample()
        return round(100 * (1 - (idle2 - idle1) / max(1, total2 - total1)))
    except Exception:
        return None


def memory():
    info = dict(re.findall(r"^(\w+):\s+(\d+)", read("/proc/meminfo"), re.M))
    total = int(info.get("MemTotal", 0)) * 1024
    free = int(info.get("MemAvailable", 0)) * 1024
    return {"used": total - free, "total": total}


def disks():
    found, seen = [], set()
    for line in read("/proc/mounts").split("\n"):
        parts = line.split()
        if len(parts) < 3 or parts[2] not in REAL_FS or parts[0] in seen:
            continue
        seen.add(parts[0])
        mount = parts[1].replace("\\040", " ")
        if mount.startswith("/boot"):
            continue
        try:
            u = shutil.disk_usage(mount)
        except OSError:
            continue
        if u.total > 2 * 10**9:
            found.append({"mount": mount, "used": u.used, "total": u.total})
    found.sort(key=lambda d: (d["mount"] != "/", -d["total"]))
    return found[:4]


def lan_address():
    for line in run("ip", "-4", "-o", "addr").split("\n"):
        m = re.match(r"\d+:\s+(\S+)\s+inet\s+([\d.]+)", line)
        if m and not re.match(r"(lo|docker|br-|veth|tailscale|wg|tun)", m[1]):
            return m[2]
    return ""


def vpn():
    """Mullvad's state: "on", "off", or None when it is not installed."""
    container = read(VPN_FILE)
    if container:
        fresh = time.time() - os.path.getmtime(VPN_FILE) < 180
        return "on" if fresh and container == "healthy" else "off"
    status = run("mullvad", "status")
    if not status:
        return None
    return "on" if status.startswith("Connected") else "off"


def docker():
    """Container counts, with the names of any that need attention; None without fresh data."""
    try:
        if time.time() - os.path.getmtime(DOCKER_FILE) >= 180:
            return None
    except OSError:
        return None
    rows = [r for r in (line.split("|", 2) for line in read(DOCKER_FILE).split("\n")) if len(r) == 3]
    return {
        "total": len(rows),
        "running": sum(state == "running" for state, _, _ in rows),
        "unhealthy": [name for state, status, name in rows
                      if state in ("restarting", "dead") or "(unhealthy)" in status],
        "stopped": [name for state, _, name in rows if state in ("exited", "created", "paused")],
    }


def stats(tailscale_ip):
    up = read("/proc/uptime").split()
    return {
        "host": socket.gethostname(),
        "lan": lan_address(),
        "tailscale": tailscale_ip,
        "tempC": temperature(),
        "cpu": cpu_percent(),
        "uptime": int(float(up[0])) if up else None,
        "memory": memory(),
        "disks": disks(),
        "vpn": vpn(),
        "docker": docker(),
    }


def main():
    address = sys.argv[1] if len(sys.argv) > 1 else "127.0.0.1"

    class Handler(BaseHTTPRequestHandler):
        def do_GET(self):
            if self.path != "/stats":
                self.send_error(404)
                return
            body = json.dumps(stats(address)).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, *args):
            pass

    ThreadingHTTPServer((address, PORT), Handler).serve_forever()


if __name__ == "__main__":
    main()
NETDASH_AGENT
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
if list=$(docker ps -a --format '{{.State}}|{{.Status}}|{{.Names}}' 2>/dev/null); then
  echo "$list" > /run/netdash/docker
  chmod 644 /run/netdash/docker
fi
if [ -f /opt/netdash/has-gluetun ]; then
  s=$(docker inspect -f '{{if .State.Running}}{{.State.Health.Status}}{{else}}stopped{{end}}' gluetun 2>/dev/null)
  echo "${s:-missing}" > /run/netdash/vpn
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
