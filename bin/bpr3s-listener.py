#!/usr/bin/env python3
import evdev
import subprocess
import os
import sys
import time
import threading

DEVICE_PATH      = "/dev/input/bpr3s-remote"
DISPATCH         = os.path.expanduser("~/.local/bin/bpr3s-dispatch.sh")
TAP_WAIT         = 5.0
TRIPLE_TAP_COUNT = 3
ADB_HOST         = "192.168.240.112:5555"

home_taps = []
tap_timer = None
tap_lock  = threading.Lock()

def is_waydroid_active():
    result = subprocess.run(
        ["pgrep", "-f", "android.hardware.graphics.composer"],
        capture_output=True
    )
    return result.returncode == 0

def launch():
    print("Chamando dispatcher...", flush=True)
    subprocess.Popen([DISPATCH])

def stop_waydroid():
    print("Triplo HOME — parando Waydroid...", flush=True)
    subprocess.Popen(["waydroid", "session", "stop"])

def send_android_home():
    print("Enviando HOME para Android via adb", flush=True)
    subprocess.Popen([
        "adb", "-s", ADB_HOST, "shell",
        "am", "start", "-a", "android.intent.action.MAIN",
        "-c", "android.intent.category.HOME"
    ])

def on_tap_timeout():
    with tap_lock:
        count = len(home_taps)
        home_taps.clear()

    print(f"Resolvendo {count} toque(s) (timer expirou)...", flush=True)

    if count >= TRIPLE_TAP_COUNT:
        stop_waydroid()
    elif not is_waydroid_active():
        launch()

def handle_home():
    global tap_timer

    if is_waydroid_active():
        send_android_home()

    with tap_lock:
        now = time.monotonic()
        home_taps.append(now)
        count = len(home_taps)

    waydroid_state = "ativo" if is_waydroid_active() else "fechado"
    print(f"HOME toque #{count} (Waydroid {waydroid_state})", flush=True)

    if tap_timer is not None:
        tap_timer.cancel()
    tap_timer = threading.Timer(TAP_WAIT, on_tap_timeout)
    tap_timer.daemon = True
    tap_timer.start()

if __name__ == "__main__":
    try:
        device = evdev.InputDevice(DEVICE_PATH)
    except FileNotFoundError:
        print(f"Dispositivo não encontrado: {DEVICE_PATH}", file=sys.stderr)
        sys.exit(1)

    print(f"Escutando: {device.name}", flush=True)

    for event in device.read_loop():
        if event.type != evdev.ecodes.EV_KEY:
            continue
        key = evdev.categorize(event)
        if key.keystate != evdev.events.KeyEvent.key_down:
            continue
        if key.keycode == "KEY_HOMEPAGE":
            print("KEY_HOMEPAGE detectado", flush=True)
            handle_home()
