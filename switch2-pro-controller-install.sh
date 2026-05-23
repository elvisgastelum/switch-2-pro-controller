#!/usr/bin/env bash
set -Eeuo pipefail

# switch2-pro-controller-install.sh
# Portable installer for Nintendo Switch 2 Pro Controller USB activation for Steam.
# Linux: installs pyusb tool, udev permissions, and a systemd oneshot auto-trigger.
# macOS: installs pyusb/libusb and creates a LaunchAgent polling helper, because udev/systemd are Linux-only.

APP_NAME="switch2-pro-controller"
APP_DIR="/opt/${APP_NAME}"
BIN_LINK="/usr/local/bin/${APP_NAME}"
PY_FILE="${APP_DIR}/joycon_hid.py"
VENV_DIR="${APP_DIR}/venv"
LINUX_SERVICE="/etc/systemd/system/${APP_NAME}.service"
UDEV_RULE="/etc/udev/rules.d/99-nintendo-switch2-pro-controller.rules"
MAC_APP_DIR="${HOME}/.${APP_NAME}"
MAC_PLIST="${HOME}/Library/LaunchAgents/com.elvis.${APP_NAME}.plist"
MAC_LOG_DIR="${HOME}/Library/Logs/${APP_NAME}"

usage() {
  cat <<EOF
Usage: $0 [install|start|activate|status|logs|uninstall]

Commands:
  install     Install dependencies, activation script, and auto-trigger. Default.
  start       Start/restart the auto-activation service no matter the OS.
  activate   Run activation once now.
  status     Show installed status.
  logs       Show Linux systemd logs or macOS LaunchAgent logs.
  uninstall  Remove files/rules/services installed by this script.

Notes:
  - Controller must be connected by USB.
  - Steam is currently the main supported app target for this controller path.
  - Linux auto-activation uses udev + systemd.
  - macOS auto-activation uses launchd polling every 5 seconds.
EOF
}

log() { printf '\033[1;32m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33mWARN:\033[0m %s\n' "$*" >&2; }
err() { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; }
need_cmd() { command -v "$1" >/dev/null 2>&1; }

is_linux() { [[ "${OSTYPE:-}" == linux* ]] || [[ "$(uname -s)" == "Linux" ]]; }
is_macos() { [[ "${OSTYPE:-}" == darwin* ]] || [[ "$(uname -s)" == "Darwin" ]]; }

sudo_cmd() {
  if [[ ${EUID:-$(id -u)} -eq 0 ]]; then
    "$@"
  else
    sudo "$@"
  fi
}

detect_linux_family() {
  if [[ ! -r /etc/os-release ]]; then
    echo "unknown"
    return
  fi
  # shellcheck disable=SC1091
  . /etc/os-release
  local ids=" ${ID:-} ${ID_LIKE:-} "
  case "$ids" in
    *arch*|*cachyos*|*endeavouros*|*manjaro*) echo "arch" ;;
    *debian*|*ubuntu*|*linuxmint*|*pop*) echo "debian" ;;
    *fedora*) echo "fedora" ;;
    *rhel*|*centos*|*rocky*|*almalinux*) echo "rhel" ;;
    *) echo "unknown" ;;
  esac
}

install_linux_deps() {
  local family
  family="$(detect_linux_family)"
  log "Detected Linux family: ${family}"

  case "$family" in
    arch)
      sudo_cmd pacman -Sy --needed python python-pip python-virtualenv libusb systemd
      ;;
    debian)
      sudo_cmd apt-get update
      sudo_cmd apt-get install -y python3 python3-venv python3-pip libusb-1.0-0 udev systemd
      ;;
    fedora)
      sudo_cmd dnf install -y python3 python3-pip python3-virtualenv libusb1 systemd-udev
      ;;
    rhel)
      if need_cmd dnf; then
        sudo_cmd dnf install -y python3 python3-pip python3-virtualenv libusb systemd-udev
      else
        sudo_cmd yum install -y python3 python3-pip python3-virtualenv libusb systemd-udev
      fi
      ;;
    *)
      warn "Unknown Linux family. Install these manually: python3, venv, pip, libusb, udev, systemd."
      ;;
  esac
}

write_python_tool() {
  local target_dir="$1"
  mkdir -p "$target_dir"
  cat > "${target_dir}/joycon_hid.py" <<'PYEOF'
#!/usr/bin/env python3
import errno
import sys
import time

try:
    import usb.core
    import usb.util
except ImportError as exc:
    print(f"Missing Python dependency: {exc}", file=sys.stderr)
    print("Install with: python3 -m pip install pyusb", file=sys.stderr)
    sys.exit(2)

VENDOR_ID = 0x057E
PRODUCT_IDS = {
    0x2066: "Joy-Con (L)",
    0x2067: "Joy-Con (R)",
    0x2069: "Switch 2 Pro Controller",
    0x2073: "GCN Controller",
}
USB_INTERFACE_NUMBER = 1

INIT_COMMAND_0x03 = bytes([0x03, 0x91, 0x00, 0x0d, 0x00, 0x08, 0x00, 0x00, 0x01, 0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF])
UNKNOWN_COMMAND_0x07 = bytes([0x07, 0x91, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00])
UNKNOWN_COMMAND_0x16 = bytes([0x16, 0x91, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00])
REQUEST_CONTROLLER_MAC = bytes([0x15, 0x91, 0x00, 0x01, 0x00, 0x0e, 0x00, 0x00, 0x00, 0x02, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF])
LTK_REQUEST = bytes([0x15, 0x91, 0x00, 0x02, 0x00, 0x11, 0x00, 0x00, 0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF])
UNKNOWN_COMMAND_0x15_ARG_0x03 = bytes([0x15, 0x91, 0x00, 0x03, 0x00, 0x01, 0x00, 0x00, 0x00])
UNKNOWN_COMMAND_0x09 = bytes([0x09, 0x91, 0x00, 0x07, 0x00, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00])
IMU_COMMAND_0x02 = bytes([0x0c, 0x91, 0x00, 0x02, 0x00, 0x04, 0x00, 0x00, 0x27, 0x00, 0x00, 0x00])
OUT_UNKNOWN_COMMAND_0x11 = bytes([0x11, 0x91, 0x00, 0x03, 0x00, 0x00, 0x00, 0x00])
UNKNOWN_COMMAND_0x0A = bytes([0x0a, 0x91, 0x00, 0x08, 0x00, 0x14, 0x00, 0x00, 0x01, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0x35, 0x00, 0x46, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00])
IMU_COMMAND_0x04 = bytes([0x0c, 0x91, 0x00, 0x04, 0x00, 0x04, 0x00, 0x00, 0x27, 0x00, 0x00, 0x00])
ENABLE_HAPTICS = bytes([0x03, 0x91, 0x00, 0x0a, 0x00, 0x04, 0x00, 0x00, 0x09, 0x00, 0x00, 0x00])
OUT_UNKNOWN_COMMAND_0x10 = bytes([0x10, 0x91, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00])
OUT_UNKNOWN_COMMAND_0x01 = bytes([0x01, 0x91, 0x00, 0x0c, 0x00, 0x00, 0x00, 0x00])
OUT_UNKNOWN_COMMAND_0x03 = bytes([0x03, 0x91, 0x00, 0x01, 0x00, 0x00, 0x00])
OUT_UNKNOWN_COMMAND_0x0A_ALT = bytes([0x0a, 0x91, 0x00, 0x02, 0x00, 0x04, 0x00, 0x00, 0x03, 0x00, 0x00])

COMMANDS = [
    (INIT_COMMAND_0x03, "Init 0x03"),
    (UNKNOWN_COMMAND_0x07, "Unknown 0x07"),
    (UNKNOWN_COMMAND_0x16, "Unknown 0x16"),
    (REQUEST_CONTROLLER_MAC, "Req MAC"),
    (LTK_REQUEST, "Req LTK"),
    (UNKNOWN_COMMAND_0x15_ARG_0x03, "Unknown 0x15"),
    (UNKNOWN_COMMAND_0x09, "Unknown 0x09"),
    (IMU_COMMAND_0x02, "IMU 0x02"),
    (OUT_UNKNOWN_COMMAND_0x11, "OUT Unknown 0x11"),
    (UNKNOWN_COMMAND_0x0A, "Unknown 0x0A"),
    (IMU_COMMAND_0x04, "IMU 0x04"),
    (ENABLE_HAPTICS, "Enable Haptics"),
    (OUT_UNKNOWN_COMMAND_0x10, "OUT Unknown 0x10"),
    (OUT_UNKNOWN_COMMAND_0x01, "OUT Unknown 0x01"),
    (OUT_UNKNOWN_COMMAND_0x03, "OUT Unknown 0x03"),
    (OUT_UNKNOWN_COMMAND_0x0A_ALT, "OUT Unknown 0x0A Alt"),
]

def send_usb_data(ep_out, ep_in, data, description=""):
    ep_out.write(data)
    time.sleep(0.01)
    if ep_in is None:
        print(f"[{description}] Sent; no IN endpoint available")
        return
    try:
        response = ep_in.read(32, timeout=100)
        hex_resp = " ".join([f"{x:02x}" for x in response])
        print(f"[{description}] Response: {hex_resp}")
    except usb.core.USBError as e:
        if getattr(e, "errno", None) in (errno.ETIMEDOUT, 110, None):
            print(f"[{description}] No response (timeout)")
        else:
            print(f"[{description}] Read error: {e}")

def set_player_leds(ep_out, ep_in, led_mask):
    command = bytes([
        0x09, 0x91, 0x00, 0x07, 0x00, 0x08, 0x00, 0x00,
        led_mask, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
    ])
    send_usb_data(ep_out, ep_in, command, f"Set LED Mask: 0x{led_mask:02x}")

def find_controller(retries=10, delay=0.5):
    def match_device(dev):
        return dev.idVendor == VENDOR_ID and dev.idProduct in PRODUCT_IDS
    for _ in range(retries):
        dev = usb.core.find(custom_match=match_device)
        if dev is not None:
            return dev
        time.sleep(delay)
    return None

def maybe_detach_kernel_driver(dev):
    try:
        active = dev.is_kernel_driver_active(USB_INTERFACE_NUMBER)
    except (NotImplementedError, usb.core.USBError, AttributeError):
        return
    if active:
        print("Detaching kernel driver...")
        dev.detach_kernel_driver(USB_INTERFACE_NUMBER)

def connect_usb():
    print("Searching for Nintendo Switch controllers over USB...")
    dev = find_controller()
    if dev is None:
        raise RuntimeError("Device not found. Plug the controller via USB-C, then try again.")

    product_name = PRODUCT_IDS.get(dev.idProduct, "Unknown Device")
    print(f"Found {product_name} (vendor=0x{dev.idVendor:04x}, product=0x{dev.idProduct:04x})")

    maybe_detach_kernel_driver(dev)

    try:
        dev.set_configuration()
        print("Configuration set.")
    except usb.core.USBError as e:
        print(f"Continuing after set_configuration warning: {e}")

    try:
        usb.util.claim_interface(dev, USB_INTERFACE_NUMBER)
        print(f"Interface {USB_INTERFACE_NUMBER} claimed.")
    except usb.core.USBError as e:
        raise RuntimeError(f"Could not claim interface {USB_INTERFACE_NUMBER}: {e}") from e

    cfg = dev.get_active_configuration()
    intf = cfg[(USB_INTERFACE_NUMBER, 0)]
    ep_out = usb.util.find_descriptor(
        intf,
        custom_match=lambda e: usb.util.endpoint_direction(e.bEndpointAddress) == usb.util.ENDPOINT_OUT,
    )
    ep_in = usb.util.find_descriptor(
        intf,
        custom_match=lambda e: usb.util.endpoint_direction(e.bEndpointAddress) == usb.util.ENDPOINT_IN,
    )
    if ep_out is None:
        raise RuntimeError("Could not find OUT endpoint")

    print(f"Found Endpoint OUT: 0x{ep_out.bEndpointAddress:02x}")
    if ep_in is not None:
        print(f"Found Endpoint IN: 0x{ep_in.bEndpointAddress:02x}")

    print("Starting initialization sequence...")
    for data, description in COMMANDS:
        send_usb_data(ep_out, ep_in, data, description)
    set_player_leds(ep_out, ep_in, 0x0F)
    print("Controller initialization complete. All player LEDs should be on. Open Steam and check Controller settings.")

if __name__ == "__main__":
    try:
        connect_usb()
    except Exception as e:
        print(f"Activation failed: {e}", file=sys.stderr)
        sys.exit(1)
PYEOF
  chmod +x "${target_dir}/joycon_hid.py"
}

install_linux() {
  if ! need_cmd systemctl || ! need_cmd udevadm; then
    err "This Linux installer requires systemd and udevadm."
    exit 1
  fi

  install_linux_deps

  log "Installing activation tool to ${APP_DIR}"
  sudo_cmd mkdir -p "$APP_DIR"
  local tmpdir
  tmpdir="$(mktemp -d)"
  write_python_tool "$tmpdir"
  sudo_cmd cp "${tmpdir}/joycon_hid.py" "$PY_FILE"
  rm -rf "$tmpdir"

  sudo_cmd python3 -m venv "$VENV_DIR"
  sudo_cmd "${VENV_DIR}/bin/python" -m pip install --upgrade pip
  sudo_cmd "${VENV_DIR}/bin/pip" install --upgrade pyusb
  sudo_cmd ln -sf "$PY_FILE" "$BIN_LINK"

  log "Writing systemd service"
  sudo_cmd tee "$LINUX_SERVICE" >/dev/null <<EOF
[Unit]
Description=Nintendo Switch 2 Pro Controller USB activation for Steam
After=systemd-udevd.service

[Service]
Type=oneshot
ExecStart=${VENV_DIR}/bin/python ${PY_FILE}
TimeoutStartSec=20
EOF

  log "Writing udev rules"
  sudo_cmd tee "$UDEV_RULE" >/dev/null <<'EOF'
# Nintendo Switch 2 Pro Controller and related Nintendo HID devices.
# Grants user-space USB access and asks systemd to run activation when attached.
ACTION=="add", SUBSYSTEM=="usb", ATTR{idVendor}=="057e", ATTR{idProduct}=="2069", MODE="0666", TAG+="systemd", ENV{SYSTEMD_WANTS}+="switch2-pro-controller.service"
ACTION=="add", SUBSYSTEM=="usb", ATTR{idVendor}=="057e", ATTR{idProduct}=="2066", MODE="0666", TAG+="systemd", ENV{SYSTEMD_WANTS}+="switch2-pro-controller.service"
ACTION=="add", SUBSYSTEM=="usb", ATTR{idVendor}=="057e", ATTR{idProduct}=="2067", MODE="0666", TAG+="systemd", ENV{SYSTEMD_WANTS}+="switch2-pro-controller.service"
ACTION=="add", SUBSYSTEM=="usb", ATTR{idVendor}=="057e", ATTR{idProduct}=="2073", MODE="0666", TAG+="systemd", ENV{SYSTEMD_WANTS}+="switch2-pro-controller.service"
EOF

  sudo_cmd systemctl daemon-reload
  sudo_cmd udevadm control --reload-rules
  sudo_cmd udevadm trigger

  log "Install complete. Plug the controller by USB-C."
  log "Start/restart auto-activation with: $0 start"
  log "Run activation once manually with: $0 activate"
}

install_macos() {
  log "Detected macOS. Installing a launchd polling helper."
  if ! need_cmd brew; then
    err "Homebrew is required on macOS for libusb. Install Homebrew first, then rerun this script."
    exit 1
  fi

  brew install python libusb || true

  mkdir -p "$MAC_APP_DIR" "$MAC_LOG_DIR" "${HOME}/Library/LaunchAgents"
  write_python_tool "$MAC_APP_DIR"
  python3 -m venv "${MAC_APP_DIR}/venv"
  "${MAC_APP_DIR}/venv/bin/python" -m pip install --upgrade pip
  "${MAC_APP_DIR}/venv/bin/pip" install --upgrade pyusb

  cat > "${MAC_APP_DIR}/watch.sh" <<EOF
#!/usr/bin/env bash
set -u
STATE_FILE="${MAC_APP_DIR}/last-ok"
while true; do
  if "${MAC_APP_DIR}/venv/bin/python" "${MAC_APP_DIR}/joycon_hid.py" >>"${MAC_LOG_DIR}/daemon.log" 2>&1; then
    date > "\${STATE_FILE}"
    sleep 30
  else
    sleep 5
  fi
done
EOF
  chmod +x "${MAC_APP_DIR}/watch.sh"

  cat > "$MAC_PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>com.elvis.${APP_NAME}</string>
  <key>ProgramArguments</key>
  <array>
    <string>${MAC_APP_DIR}/watch.sh</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <true/>
  <key>StandardOutPath</key>
  <string>${MAC_LOG_DIR}/launchd.log</string>
  <key>StandardErrorPath</key>
  <string>${MAC_LOG_DIR}/launchd.err</string>
</dict>
</plist>
EOF

  launchctl unload "$MAC_PLIST" >/dev/null 2>&1 || true
  launchctl load "$MAC_PLIST"

  log "macOS install complete. Plug the controller by USB-C."
  log "Start/restart auto-activation with: $0 start"
  log "Run activation once manually with: $0 activate"
  log "Logs: tail -f ${MAC_LOG_DIR}/daemon.log"
}

activate_once() {
  if is_linux; then
    if [[ -x "${VENV_DIR}/bin/python" && -f "$PY_FILE" ]]; then
      sudo_cmd "${VENV_DIR}/bin/python" "$PY_FILE"
    else
      err "Not installed yet. Run: $0 install"
      exit 1
    fi
  elif is_macos; then
    if [[ -x "${MAC_APP_DIR}/venv/bin/python" && -f "${MAC_APP_DIR}/joycon_hid.py" ]]; then
      "${MAC_APP_DIR}/venv/bin/python" "${MAC_APP_DIR}/joycon_hid.py"
    else
      err "Not installed yet. Run: $0 install"
      exit 1
    fi
  else
    err "Unsupported OS: $(uname -s)"
    exit 1
  fi
}

start_service() {
  if is_linux; then
    if [[ ! -f "$LINUX_SERVICE" ]]; then
      err "Service is not installed yet. Run: $0 install"
      exit 1
    fi
    sudo_cmd systemctl daemon-reload
    sudo_cmd systemctl restart "$APP_NAME.service"
    log "Started Linux systemd service: $APP_NAME.service"
  elif is_macos; then
    if [[ ! -f "$MAC_PLIST" ]]; then
      err "LaunchAgent is not installed yet. Run: $0 install"
      exit 1
    fi
    launchctl unload "$MAC_PLIST" >/dev/null 2>&1 || true
    launchctl load "$MAC_PLIST"
    log "Started macOS LaunchAgent: com.elvis.${APP_NAME}"
  else
    err "Unsupported OS: $(uname -s)"
    exit 1
  fi
}

show_status() {
  if is_linux; then
    echo "OS: Linux ($(detect_linux_family))"
    [[ -f "$PY_FILE" ]] && echo "Tool: installed at $PY_FILE" || echo "Tool: missing"
    [[ -f "$UDEV_RULE" ]] && echo "udev: installed at $UDEV_RULE" || echo "udev: missing"
    systemctl status "$APP_NAME.service" --no-pager || true
  elif is_macos; then
    echo "OS: macOS"
    [[ -f "${MAC_APP_DIR}/joycon_hid.py" ]] && echo "Tool: installed at ${MAC_APP_DIR}" || echo "Tool: missing"
    launchctl list | grep "com.elvis.${APP_NAME}" || true
  else
    echo "OS: $(uname -s), unsupported"
  fi
}

show_logs() {
  if is_linux; then
    journalctl -u "$APP_NAME.service" -n 100 --no-pager
  elif is_macos; then
    tail -n 100 "${MAC_LOG_DIR}/daemon.log" 2>/dev/null || true
  fi
}

uninstall_all() {
  if is_linux; then
    sudo_cmd rm -f "$UDEV_RULE" "$LINUX_SERVICE" "$BIN_LINK"
    sudo_cmd rm -rf "$APP_DIR"
    sudo_cmd systemctl daemon-reload || true
    sudo_cmd udevadm control --reload-rules || true
    log "Linux uninstall complete."
  elif is_macos; then
    launchctl unload "$MAC_PLIST" >/dev/null 2>&1 || true
    rm -f "$MAC_PLIST"
    rm -rf "$MAC_APP_DIR" "$MAC_LOG_DIR"
    log "macOS uninstall complete."
  else
    err "Unsupported OS: $(uname -s)"
    exit 1
  fi
}

main() {
  local cmd="${1:-install}"
  case "$cmd" in
    install)
      if is_linux; then install_linux
      elif is_macos; then install_macos
      else err "Unsupported OS: $(uname -s)"; exit 1
      fi
      ;;
    start) start_service ;;
    activate) activate_once ;;
    status) show_status ;;
    logs) show_logs ;;
    uninstall) uninstall_all ;;
    -h|--help|help) usage ;;
    *) err "Unknown command: $cmd"; usage; exit 1 ;;
  esac
}

main "$@"

