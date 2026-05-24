import argparse
import os
import sys
import time
from datetime import datetime

from switch2proctl.activator import activate_once, has_supported_device

USE_COLOR = sys.stdout.isatty()
COLOR_RESET = "\033[0m" if USE_COLOR else ""
COLOR_BLUE = "\033[34m" if USE_COLOR else ""
COLOR_GREEN = "\033[32m" if USE_COLOR else ""
COLOR_YELLOW = "\033[33m" if USE_COLOR else ""


def stamp() -> str:
    return datetime.utcnow().strftime("%Y-%m-%dT%H:%M:%SZ")


def log(msg: str) -> None:
    print(f"[{stamp()}] {msg}", flush=True)


def log_info(msg: str) -> None:
    log(f"{COLOR_BLUE}[INFO]{COLOR_RESET} {msg}")


def log_ok(msg: str) -> None:
    log(f"{COLOR_GREEN}[OK]{COLOR_RESET} {msg}")


def log_warn(msg: str) -> None:
    log(f"{COLOR_YELLOW}[WARN]{COLOR_RESET} {msg}")


def read_state(path: str) -> str:
    if not os.path.exists(path):
        return ""
    with open(path, "r", encoding="utf-8") as handle:
        return handle.read().strip()


def write_state(path: str, value: str) -> None:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as handle:
        handle.write(value)


def run_loop(state_file: str, interval: int) -> int:
    log_info("Switch 2 Pro Controller daemon started")
    active = False
    while True:
        present = has_supported_device()
        if not present:
            if active:
                log("Controller disconnected")
            active = False
            time.sleep(interval)
            continue

        if active:
            time.sleep(interval)
            continue

        result = activate_once()
        if result.success:
            key = f"{result.product_id}:{stamp()}"
            write_state(state_file, key)
            log_ok("Activation succeeded")
            active = True
        else:
            log_warn(f"Activation attempt failed: {result.message}")
        time.sleep(interval)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--interval", type=int, default=3)
    parser.add_argument("--state-file", default="/opt/switch-2-pro-controller/run/last-activation.state")
    args = parser.parse_args()
    try:
        return run_loop(args.state_file, args.interval)
    except KeyboardInterrupt:
        log_info("Stopping daemon")
        return 0


if __name__ == "__main__":
    sys.exit(main())
