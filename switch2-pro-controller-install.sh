#!/usr/bin/env bash
set -euo pipefail

APP_NAME="switch2-pro-controller"
BASE_DIR="/opt/switch-2-pro-controller"
APP_DIR="$BASE_DIR/app"
VENV_DIR="$BASE_DIR/venv"
LOG_DIR="$BASE_DIR/logs"
RUN_DIR="$BASE_DIR/run"
LOG_FILE="$LOG_DIR/daemon.log"
SYMLINK_PATH="/usr/local/bin/switch2-pro-controller"
LINUX_SERVICE_NAME="switch2-pro-controller.service"
LINUX_SERVICE_PATH="/etc/systemd/system/$LINUX_SERVICE_NAME"
UDEV_RULE_PATH="/etc/udev/rules.d/99-nintendo-pro-controller.rules"
MACOS_PLIST_NAME="com.elvis.switch2pro.autoload.plist"
MACOS_PLIST_PATH="/Library/LaunchDaemons/$MACOS_PLIST_NAME"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

require_root() {
  if [[ "${EUID}" -ne 0 ]]; then
    printf '%s\n' "This command needs root. Re-run with sudo." >&2
    exit 1
  fi
}

detect_platform() {
  case "$(uname -s)" in
    Linux) echo "linux" ;;
    Darwin) echo "macos" ;;
    *) echo "unsupported" ;;
  esac
}

install_tree() {
  rm -rf "$APP_DIR"
  mkdir -p "$APP_DIR" "$LOG_DIR" "$RUN_DIR"
  cp -R "$SCRIPT_DIR/src" "$APP_DIR/"
  cp -R "$SCRIPT_DIR/deploy" "$BASE_DIR/"
  cp "$SCRIPT_DIR/requirements.txt" "$APP_DIR/requirements.txt"
  cp "$SCRIPT_DIR/requirements.in" "$APP_DIR/requirements.in"
  install -m 0755 "$SCRIPT_DIR/switch2-pro-controller-install.sh" "$BASE_DIR/switch2-pro-controller-install.sh"
}

setup_venv() {
  python3 -m venv "$VENV_DIR"
  "$VENV_DIR/bin/python" -m pip install --upgrade pip
  "$VENV_DIR/bin/pip" install -r "$APP_DIR/requirements.txt"
}

install_symlink() {
  ln -sf "$BASE_DIR/switch2-pro-controller-install.sh" "$SYMLINK_PATH"
}

install_linux_files() {
  cp "$BASE_DIR/deploy/systemd/$LINUX_SERVICE_NAME" "$LINUX_SERVICE_PATH"
  cp "$BASE_DIR/deploy/linux/99-nintendo-pro-controller.rules" "$UDEV_RULE_PATH"
  udevadm control --reload-rules
  udevadm trigger
  systemctl daemon-reload
}

install_macos_files() {
  cp "$BASE_DIR/deploy/macos/$MACOS_PLIST_NAME" "$MACOS_PLIST_PATH"
  chown root:wheel "$MACOS_PLIST_PATH"
  chmod 0644 "$MACOS_PLIST_PATH"
}

start_linux() {
  systemctl enable --now "$LINUX_SERVICE_NAME"
}

start_macos() {
  launchctl bootout system "$MACOS_PLIST_PATH" >/dev/null 2>&1 || true
  launchctl bootstrap system "$MACOS_PLIST_PATH"
  launchctl kickstart -k "system/com.elvis.switch2pro.autoload"
}

cmd_install() {
  require_root
  platform="$(detect_platform)"
  if [[ "$platform" == "unsupported" ]]; then
    printf '%s\n' "Unsupported platform" >&2
    exit 1
  fi
  install_tree
  setup_venv
  install_symlink
  if [[ "$platform" == "linux" ]]; then
    install_linux_files
    start_linux
  else
    install_macos_files
    start_macos
  fi
  printf '%s\n' "Installed successfully"
}

cmd_start() {
  require_root
  if [[ "$(detect_platform)" == "linux" ]]; then
    start_linux
  else
    start_macos
  fi
}

cmd_activate() {
  require_root
  PYTHONPATH="$APP_DIR/src" "$VENV_DIR/bin/python" -m switch2proctl.activator
}

cmd_status() {
  platform="$(detect_platform)"
  if [[ "$platform" == "linux" ]]; then
    systemctl status "$LINUX_SERVICE_NAME" --no-pager || true
  elif [[ "$platform" == "macos" ]]; then
    launchctl print "system/com.elvis.switch2pro.autoload" || true
  fi
  if [[ -f "$RUN_DIR/last-activation.state" ]]; then
    printf 'Last activation: %s\n' "$(cat "$RUN_DIR/last-activation.state")"
  else
    printf '%s\n' "No activation state yet"
  fi
}

cmd_verify() {
  if [[ ! -x "$VENV_DIR/bin/python" ]]; then
    printf '%s\n' "Missing venv python at $VENV_DIR/bin/python" >&2
    exit 1
  fi
  PYTHONPATH="$APP_DIR/src" "$VENV_DIR/bin/python" -c "import usb.core, switch2proctl.activator; print('python deps ok')"
  if [[ "$(detect_platform)" == "linux" ]]; then
    systemctl is-enabled "$LINUX_SERVICE_NAME"
    systemctl is-active "$LINUX_SERVICE_NAME"
  fi
  printf '%s\n' "Verify complete"
}

cmd_logs() {
  if [[ -f "$LOG_FILE" ]]; then
    tail -f "$LOG_FILE"
  else
    printf '%s\n' "No log file yet: $LOG_FILE"
  fi
}

cmd_uninstall() {
  require_root
  platform="$(detect_platform)"
  if [[ "$platform" == "linux" ]]; then
    systemctl disable --now "$LINUX_SERVICE_NAME" >/dev/null 2>&1 || true
    rm -f "$LINUX_SERVICE_PATH"
    rm -f "$UDEV_RULE_PATH"
    systemctl daemon-reload
    udevadm control --reload-rules
    udevadm trigger
  elif [[ "$platform" == "macos" ]]; then
    launchctl bootout system "$MACOS_PLIST_PATH" >/dev/null 2>&1 || true
    rm -f "$MACOS_PLIST_PATH"
  fi
  rm -f "$SYMLINK_PATH"
  rm -rf "$BASE_DIR"
  printf '%s\n' "Uninstalled"
}

usage() {
  printf '%s\n' "Usage: $0 {install|start|activate|status|verify|logs|uninstall}"
}

main() {
  if [[ $# -lt 1 ]]; then
    usage
    exit 1
  fi
  case "$1" in
    install) cmd_install ;;
    start) cmd_start ;;
    activate) cmd_activate ;;
    status) cmd_status ;;
    verify) cmd_verify ;;
    logs) cmd_logs ;;
    uninstall) cmd_uninstall ;;
    *) usage; exit 1 ;;
  esac
}

main "$@"
