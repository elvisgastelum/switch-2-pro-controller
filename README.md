# Switch 2 Pro Controller Activator

System-wide Nintendo Switch 2 Pro Controller USB activator for Linux (including Omarchy/Arch) and macOS.

## API

This project exposes the following commands via `make` and the installer script:

- `install`
- `start`
- `activate`
- `status`
- `verify`
- `logs`
- `uninstall`
- `reinstall`

## Install

```bash
sudo ./switch2-pro-controller-install.sh install
```

Or:

```bash
sudo make install
```

## Runtime layout

- `/opt/switch-2-pro-controller/app`
- `/opt/switch-2-pro-controller/venv`
- `/opt/switch-2-pro-controller/logs/daemon.log`
- `/opt/switch-2-pro-controller/run/last-activation.state`
- `/usr/local/bin/switch2-pro-controller` (symlink)

## Dependency management

Dependencies are managed with pip-tools:

```bash
python3 -m venv /tmp/pip-tools-venv
/tmp/pip-tools-venv/bin/pip install pip-tools
/tmp/pip-tools-venv/bin/pip-compile requirements.in -o requirements.txt
```

`requirements.in` is the source file and `requirements.txt` is the pinned lock file.

## Notes

- USB only: Bluetooth activation is not supported.
- Gyro initialization is attempted but optional. If unsupported, activation still proceeds.
- Steam Input mapping may still need custom profile remapping depending on game.
