# NetDash for iPhone

A SwiftUI + WidgetKit app with dot-matrix widgets for network status, a home server and today's weather.

## Credit
The original script and the inspiration for this iOS app come from **Nagarjun04's**
[NetDash](https://github.com/Nagarjun04/NetDash). This port is based on that work and uses it with the
creator's permission.

## Set up
1. Create `Local.xcconfig` next to `Config.xcconfig` with your own values (it is not committed):
   ```
   DEVELOPMENT_TEAM = YOURTEAMID
   BUNDLE_PREFIX = com.yourname
   SERVER_ID = home
   SERVER_NAME = My Server
   SERVER_LABEL = SRV
   SERVER_HOST = myserver.your-tailnet.ts.net
   SERVER_IP = 100.x.y.z
   ```
2. `brew install xcodegen`, then `xcodegen generate` and open `NetDash.xcodeproj`.
3. Choose your iPhone and Run, then add the widgets from the Home Screen.
4. In the app: Settings → Allow notifications. At home with VPN off: Status → Set home baseline.

Tests: `cd Packages/NetDashCore && swift test`

## Widgets
- **NetDash** (small, medium, large): network status. Large combines your server, today and status.
- **Server** (medium, shown under your server's name): addresses, temperature, uptime, CPU, memory, drives, Mullvad, Docker containers.
- **Today** (medium): time, date, location, weather, last speed test (tap to run one).

The shield (Tailscale) and signal icon (Personal Hotspot) run Shortcuts named `NetDash Tailscale` and
`NetDash Hotspot`. Settings in the app explains how to make them, and has the theme and accent color.

## Server stats agent
Copy `Server/install-netdash-agent.sh` to a Linux server with Tailscale and run
`sudo sh install-netdash-agent.sh`. It is read-only, listens only on the Tailscale address, port 9785,
and has **no password**, so any device on your tailnet can read it.
Remove with `sudo systemctl disable --now netdash-agent`.

If Docker is installed, the installer also adds `netdash-vpn.timer`, which records container states once a
minute (remove the same way). A container named `gluetun` also provides the Mullvad reading. Container names
are included in the stats. Containers without a health check count as healthy while they run.
After editing `netdash_agent.py`, run `python3 Server/build_installer.py`.

## Notes
- iOS decides when widgets refresh, typically every 15 minutes or more.
- Weather comes from open-meteo.com; location is rounded to about 1 km before it is sent.
- The app also contacts Cloudflare, ip-api.com, ipify.org, ipinfo.io and Apple's captive portal probe.
- Loss is inferred from saved history; it is not a packet loss measurement.
- Per-widget layout, theme and check choices did not apply in the simulator and are unverified on a device.
- Notifications and the Wi-Fi name Shortcut action are unverified on a device.
