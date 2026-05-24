import sys
import time
from dataclasses import dataclass

import usb.core
import usb.util

USE_COLOR = sys.stdout.isatty()
COLOR_RESET = "\033[0m" if USE_COLOR else ""
COLOR_BLUE = "\033[34m" if USE_COLOR else ""
COLOR_GREEN = "\033[32m" if USE_COLOR else ""
COLOR_YELLOW = "\033[33m" if USE_COLOR else ""
COLOR_RED = "\033[31m" if USE_COLOR else ""

VENDOR_ID = 0x057E
PRODUCT_IDS = {
    0x2066: "Joy-Con (L)",
    0x2067: "Joy-Con (R)",
    0x2069: "Pro Controller",
    0x2073: "GCN Controller",
}
USB_INTERFACE_NUMBER = 1

COMMANDS = [
    (bytes([0x03, 0x91, 0x00, 0x0D, 0x00, 0x08, 0x00, 0x00, 0x01, 0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF]), "Init 0x03"),
    (bytes([0x07, 0x91, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00]), "Unknown 0x07"),
    (bytes([0x16, 0x91, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00]), "Unknown 0x16"),
    (bytes([0x15, 0x91, 0x00, 0x01, 0x00, 0x0E, 0x00, 0x00, 0x00, 0x02, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF]), "Req MAC"),
    (bytes([0x15, 0x91, 0x00, 0x02, 0x00, 0x11, 0x00, 0x00, 0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF]), "Req LTK"),
    (bytes([0x15, 0x91, 0x00, 0x03, 0x00, 0x01, 0x00, 0x00, 0x00]), "Unknown 0x15"),
    (bytes([0x09, 0x91, 0x00, 0x07, 0x00, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]), "Unknown 0x09"),
    (bytes([0x0C, 0x91, 0x00, 0x02, 0x00, 0x04, 0x00, 0x00, 0x27, 0x00, 0x00, 0x00]), "IMU 0x02"),
    (bytes([0x11, 0x91, 0x00, 0x03, 0x00, 0x00, 0x00, 0x00]), "OUT Unknown 0x11"),
    (bytes([0x0A, 0x91, 0x00, 0x08, 0x00, 0x14, 0x00, 0x00, 0x01, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x35, 0x00, 0x46, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]), "Unknown 0x0A"),
    (bytes([0x0C, 0x91, 0x00, 0x04, 0x00, 0x04, 0x00, 0x00, 0x27, 0x00, 0x00, 0x00]), "IMU 0x04"),
    (bytes([0x03, 0x91, 0x00, 0x0A, 0x00, 0x04, 0x00, 0x00, 0x09, 0x00, 0x00, 0x00]), "Enable Haptics"),
    (bytes([0x10, 0x91, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00]), "OUT Unknown 0x10"),
    (bytes([0x01, 0x91, 0x00, 0x0C, 0x00, 0x00, 0x00, 0x00]), "OUT Unknown 0x01"),
    (bytes([0x03, 0x91, 0x00, 0x01, 0x00, 0x00, 0x00]), "OUT Unknown 0x03"),
    (bytes([0x0A, 0x91, 0x00, 0x02, 0x00, 0x04, 0x00, 0x00, 0x03, 0x00, 0x00]), "OUT Unknown 0x0A Alt"),
]


@dataclass
class ActivationResult:
    success: bool
    message: str
    product_id: int | None = None


def _log(msg: str) -> None:
    print(msg, flush=True)


def _log_info(msg: str) -> None:
    _log(f"{COLOR_BLUE}[INFO]{COLOR_RESET} {msg}")


def _log_ok(msg: str) -> None:
    _log(f"{COLOR_GREEN}[OK]{COLOR_RESET} {msg}")


def _log_warn(msg: str) -> None:
    _log(f"{COLOR_YELLOW}[WARN]{COLOR_RESET} {msg}")


def _log_err(msg: str) -> None:
    _log(f"{COLOR_RED}[ERROR]{COLOR_RESET} {msg}")


def _send_usb_data(ep_out, ep_in, data: bytes, description: str) -> None:
    ep_out.write(data)
    time.sleep(0.01)
    try:
        response = ep_in.read(32, timeout=100)
        _log_info(f"[{description}] Response: {' '.join(f'{x:02x}' for x in response)}")
    except usb.core.USBError as err:
        if getattr(err, "errno", None) == 110:
            _log_warn(f"[{description}] No response (timeout)")
        else:
            _log_err(f"[{description}] Read error: {err}")


def _set_player_leds(ep_out, ep_in, led_mask: int) -> None:
    command = bytes([
        0x09, 0x91, 0x00, 0x07, 0x00, 0x08, 0x00, 0x00,
        led_mask,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    ])
    _send_usb_data(ep_out, ep_in, command, f"Set LED Mask: 0x{led_mask:02x}")


def _find_device():
    return usb.core.find(custom_match=lambda dev: dev.idVendor == VENDOR_ID and dev.idProduct in PRODUCT_IDS)


def has_supported_device() -> bool:
    return _find_device() is not None


def activate_once() -> ActivationResult:
    dev = _find_device()
    if dev is None:
        return ActivationResult(False, "Device not found")

    product_name = PRODUCT_IDS.get(dev.idProduct, "Unknown Device")
    _log_info(f"Found {product_name} (ID: {dev.idProduct:04x})")

    if dev.is_kernel_driver_active(USB_INTERFACE_NUMBER):
        try:
            dev.detach_kernel_driver(USB_INTERFACE_NUMBER)
            _log_info("Detached kernel driver")
        except usb.core.USBError as err:
            return ActivationResult(False, f"Could not detach kernel driver: {err}", dev.idProduct)

    try:
        dev.set_configuration()
        usb.util.claim_interface(dev, USB_INTERFACE_NUMBER)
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
        if not ep_out or not ep_in:
            return ActivationResult(False, "Could not find endpoints", dev.idProduct)

        for packet, label in COMMANDS:
            _send_usb_data(ep_out, ep_in, packet, label)

        _set_player_leds(ep_out, ep_in, 0x0F)
        _log_ok("Controller initialization sequence complete")
        return ActivationResult(True, "Controller activated", dev.idProduct)
    except usb.core.USBError as err:
        return ActivationResult(False, f"USB error: {err}", dev.idProduct)
    except Exception as err:
        return ActivationResult(False, f"Unexpected error: {err}", dev.idProduct)
    finally:
        try:
            usb.util.release_interface(dev, USB_INTERFACE_NUMBER)
        except Exception:
            pass
        usb.util.dispose_resources(dev)


def main() -> int:
    result = activate_once()
    if result.success:
        _log_ok(result.message)
    else:
        _log_err(result.message)
    return 0 if result.success else 1


if __name__ == "__main__":
    sys.exit(main())
