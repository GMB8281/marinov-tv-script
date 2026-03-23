# 🎮 BPR3S Remote Control Automation — Waydroid Android TV

Full automation for the **BoxInput BPR3S Plus** remote control on **Fedora Linux**, integrating:
- Launching **Waydroid (Android TV)** via the Home button
- Automatic **monitor, Sony TV and HDMI** switching
- Hiding the **GNOME Shell** interface for a true fullscreen experience
- Window detection and **triple-click** gesture to close

---

## 📦 Project Structure

```
.
├── README.md
├── udev/
│   ├── 99-bpr3s-remote.rules       # udev rule — fixed device symlink
│   └── 99-bpr3s-remap.hwdb         # Key remapping: KEY_SELECT → KEY_ENTER
├── systemd/
│   └── bpr3s-remote.service        # systemd --user service
├── bin/
│   ├── bpr3s-listener.py           # Main evdev event listener
│   └── bpr3s-dispatch.sh           # Dispatcher — calls WaydroidAuto
└── WaydroidAuto.sh                 # Main automation script
```

---

## 🔧 Dependencies

```bash
sudo dnf install python3-evdev evtest wol netcat gnome-monitor-config waydroid android-tools
```

---

## 🗺️ Architecture

```
BPR3S Plus remote (USB RF dongle)
        │
        ▼
   kernel evdev (/dev/input/bpr3s-remote)
        │
        ▼
  bpr3s-listener.py  (systemd --user)
        │
        ├─ KEY_HOMEPAGE (single press)
        │       ├─ Waydroid closed → wait 5s → bpr3s-dispatch.sh → WaydroidAuto.sh
        │       └─ Waydroid open   → send KEYCODE_HOME via ADB immediately
        │
        └─ KEY_HOMEPAGE (3x within 5s)
                └─ Stop Waydroid (waydroid session stop)

WaydroidAuto.sh
        ├─ Stop any previous Waydroid session
        ├─ Wake-on-LAN to Sony TV
        ├─ Select HDMI 4 on TV (SSIP protocol)
        ├─ Switch video output to HDMI-1 (TV)
        ├─ Hide top bar (Just Perfection) and dock (Dash to Dock)
        ├─ Launch Waydroid (show-full-ui)
        ├─ Connect ADB (with automatic retry)
        └─ Background monitor:
                └─ When Waydroid closes:
                        ├─ Restore top bar and dock
                        ├─ Switch back to DP-3 monitor
                        └─ Switch TV to HDMI 1 and power off
```

---

## ⚙️ Installation

### 1. udev rules

```bash
sudo cp udev/99-bpr3s-remote.rules /etc/udev/rules.d/
sudo cp udev/99-bpr3s-remap.hwdb /etc/udev/hwdb.d/
sudo udevadm control --reload-rules
sudo systemd-hwdb update
sudo udevadm trigger --subsystem-match=input
```

Confirm the symlink:

```bash
ls -la /dev/input/bpr3s-remote  # should point to an eventX node with EV_KEY
```

### 2. Listener and dispatcher

```bash
cp bin/bpr3s-listener.py ~/.local/bin/
cp bin/bpr3s-dispatch.sh ~/.local/bin/
chmod +x ~/.local/bin/bpr3s-listener.py
chmod +x ~/.local/bin/bpr3s-dispatch.sh
```

### 3. Main script

```bash
cp WaydroidAuto.sh ~/.WaydroidAuto.sh
chmod +x ~/.WaydroidAuto.sh
```

### 4. systemd service

```bash
cp systemd/bpr3s-remote.service ~/.config/systemd/user/
systemctl --user daemon-reload
systemctl --user enable --now bpr3s-remote.service
```

### 5. logind — KEY_POWER behavior

Make sure `/etc/systemd/logind.conf.d/bpr3s-power.conf` does **not** exist (or that `HandlePowerKey` is not set to `ignore`). The power button should suspend the PC via the default system behavior.

---

## 🖥️ Configuration

Edit the variables at the top of `WaydroidAuto.sh`:

| Variable | Description | Example |
|---|---|---|
| `TV_IP` | Sony TV local IP address | `192.168.0.15` |
| `TV_PORT` | Sony TV SSIP control port | `20060` |
| `TV_MAC` | Sony TV MAC address for WoL | `YOUR_TV_MAC_HERE` |
| `MONITOR_PC` | PC monitor video output | `DP-3` |
| `MONITOR_TV` | TV video output | `HDMI-1` |
| `MONITOR_PC_MODE` | PC monitor resolution/refresh | `1920x1080@179.961` |
| `MONITOR_TV_MODE` | TV resolution/refresh | `1920x1080@60.000` |
| `ADB_HOST` | Waydroid ADB IP:port | `192.168.240.112:5555` |
| `CMD_LIGA_HDMI4` | SSIP command to switch to HDMI 4 | `*SCINPT0000000100000004` |
| `CMD_VOLTA_HDMI1` | SSIP command to switch back to HDMI 1 | `*SCINPT0000000100000001` |
| `CMD_DESLIGA_TV` | SSIP command to power off TV | `*SCPOWR0000000000000000` |

Also verify the Just Perfection schema path if needed:

```bash
JUST_PERFECTION_SCHEMADIR="$HOME/.local/share/gnome-shell/extensions/just-perfection-desktop@just-perfection/schemas"
```

---

## 🕹️ Usage

| Action | Result |
|---|---|
| **HOME** (Waydroid closed) | Waits 5s → launches Waydroid + configures TV and monitor |
| **HOME** (Waydroid open) | Sends Home key to Android TV via ADB immediately |
| **HOME × 3** within 5 seconds | Stops Waydroid → reverts monitor, TV and GNOME shell |
| **POWER** | Suspends the PC (default system behavior) |
| **OK** | Acts as Enter (remapped via hwdb) |

---

## 🔍 Troubleshooting

```bash
# Service status
systemctl --user status bpr3s-remote.service

# Live log
journalctl --user -u bpr3s-remote.service -f

# Automation script log
cat /tmp/waydroid_tv_monitor.log

# Check device symlink
ls -la /dev/input/bpr3s-remote

# Test remote control events
sudo evtest /dev/input/bpr3s-remote

# Stop everything manually
systemctl --user stop bpr3s-remote.service
waydroid session stop
sudo systemctl stop waydroid-container
pkill -f WaydroidAuto.sh
```

---

## 📱 Waydroid Android TV

This system uses the **Android TV (LineageOS)** image from the [waydroid-androidtv-builds](https://github.com/supechicken/waydroid-androidtv-builds) project.

### Image installation

```bash
sudo waydroid init -f \
  -c https://waydroid-atv.github.io/ota/system \
  -v https://waydroid-atv.github.io/ota/vendor \
  -r lineage \
  -s GAPPS

sudo waydroid upgrade
```

### ADB

Waydroid exposes ADB at `192.168.240.112:5555`. Always disconnect before reconnecting to avoid stale connections:

```bash
adb disconnect 192.168.240.112:5555
adb connect 192.168.240.112:5555
```

---

## 📝 Notes

- The listener does **not** use `device.grab()` — the remote works normally inside Waydroid and other apps
- `KEY_POWER` is handled by `systemd-logind` (standard suspend behavior)
- Waydroid window detection uses `pgrep -f android.hardware.graphics.composer`
- ADB reconnects automatically with retry every 2s for up to 40s after Waydroid launches
- The 5s timer on HOME (Waydroid closed) prevents accidental triggers
- The udev rule uses `ENV{ID_INPUT_KEYBOARD}=="1"` to ensure the symlink always points to the correct event node (the keyboard interface, not the generic HID device)
