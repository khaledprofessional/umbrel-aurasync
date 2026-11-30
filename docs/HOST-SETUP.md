# Host setup for RGB hardware

AuraSync's OpenRGB container receives only the device classes it needs through a `/dev` bind mount and device-cgroup rules. The kernel interfaces themselves still belong to the **host**, so this page documents optional, advanced setup for hardware that is not exposed by default.

Normal installation does **not** require SSH. USB HID controllers work as soon as they are connected. SMBus/I2C setup is only needed if you want RAM or motherboard-header lighting on a host that does not expose those buses.

## What OpenRGB needs

| Hardware path | Kernel interface | Typical devices |
| --- | --- | --- |
| DDR4/DDR5 RGB RAM | SMBus over `/dev/i2c-*` | Corsair Vengeance, G.Skill Trident, Kingston Fury |
| Motherboard ARGB headers | SMBus / Super I/O | ASUS Aura, MSI Mystic Light, Gigabyte RGB Fusion |
| USB fan controllers, AIOs, GPU logos | `/dev/hidraw*`, `/dev/bus/usb` | Corsair Commander, NZXT, Razer, EVGA, some GPUs |
| GPU RGB | USB HID or SMBus | ASUS/MSI/Gigabyte/EVGA GPUs |

The dedicated hardware container is **not privileged**. It receives device-cgroup rules for I2C (major 89), USB device nodes (major 189), and the host's dynamic HID raw major, detected in `aura-sync/exports.sh`. The backend that parses webhooks remains fully unprivileged.

## Default path: no host changes

1. Install AuraSync from umbrelOS and open it from the home screen.
2. Connect any USB HID RGB device.
3. Open **Devices → Rescan**.

If devices appear, you are done. The dashboard shows detected devices and a degraded status with diagnostics when hardware is missing.

### If device-scoped access loses a controller

The device-cgroup rules cover I2C (major 89), USB device nodes (major 189), and the HID raw major detected in `exports.sh`. This setup was verified on an amd64 umbrelOS host (Intel SMBus plus two Crucial DRAM controllers); `/dev/i2c-*`, `/dev/hidraw*`, and USB nodes were all visible without privileged mode. If a controller that previously worked disappears on your host, check the OpenRGB container log and the detected HID major first. As a last resort, the previous working fallback was:

```yaml
openrgb:
  privileged: true
  volumes:
    - /dev:/dev
    - /sys:/sys:ro
```

Remove `device_cgroup_rules` and `cap_add` if you use that fallback. It is broader than the current setup and must be justified in an App Store PR.

## Optional advanced setup: expose SMBus

Recent umbrelOS Raspberry Pi images already load `i2c-dev`. On other hosts, RAM and motherboard controllers may stay invisible until the host exposes SMBus. This is host-specific and outside AuraSync's control; use it only if you need those devices.

Connect to the umbrelOS host over SSH:

```bash
ssh umbrel@umbrel.local
```

### 1. Load the I2C device interface

```bash
sudo modprobe i2c-dev
```

This creates `/dev/i2c-*`. Without it, USB devices can still be discovered.

### 2. Load the chipset SMBus driver

```bash
# Intel PCH (common on x86 servers and umbrel Home)
sudo modprobe i2c-i801

# AMD FCH / PCH
sudo modprobe i2c-piix4

# Some Nuvoton Super I/O motherboards
sudo modprobe i2c-nct6793
```

Only the driver matching your chipset will load. Errors for the others are harmless. To identify the chipset:

```bash
lspci -nn | grep -Ei 'ISA|SMBus|I2C'
```

### 3. Persist across reboots

```bash
echo i2c-dev | sudo tee /etc/modules-load.d/aurasync.conf
echo i2c-i801 | sudo tee -a /etc/modules-load.d/aurasync.conf
# Replace i2c-i801 with i2c-piix4 on AMD.
```

Some umbrelOS updates may replace `/etc`; re-check the file after a major OS upgrade. **Settings → SMBus diagnostics** always shows the live state.

### 4. Verify

```bash
sudo apt-get update && sudo apt-get install -y i2c-tools
i2cdetect -l
ls -l /dev/i2c-*
ls -l /dev/hidraw*
lsusb
```

A healthy Intel system looks similar to:

```text
i2c-0   i2c   SMBus I801 adapter at f040   I2C adapter
crw-rw---- 1 root i2c 89, 0 ... /dev/i2c-0
```

You do **not** need to add your user to the `i2c` group. The container receives device access through the device cgroup, not through host user groups.

### 5. Rescan AuraSync

In umbrelOS, open the app → **…** → **Restart**, or use the dashboard's **Devices → Rescan**. AuraSync never loads host kernel modules itself, so it cannot change host settings without your approval.

## Reading the diagnostics

**Settings → SMBus diagnostics** shows:

| Field | Meaning |
| --- | --- |
| i2c-dev module | Whether `i2c_dev` appears in `/proc/modules` (or a built-in interface exists) |
| SMBus driver | Whether `i2c-i801`, `i2c-piix4`, or `i2c-nct6793` is loaded |
| I2C adapters | Count of `/sys/bus/i2c/devices/i2c-*` entries |
| hidraw nodes | Count of `/sys/class/hidraw/hidraw*` entries |
| Recommendations | Host-specific next steps based on the observed state |

The app deliberately treats a missing bus as a warning rather than a hard failure: some kernels build the driver in, and USB-only setups do not need SMBus at all.

## Common problems

### RAM sticks are missing

1. Confirm the host exposes SMBus (optional advanced setup above).
2. Restart the app, then **Rescan**.
3. Confirm the sticks are in OpenRGB's supported list; RGB control differs by model and firmware.
4. Some boards require enabling "SPD write" or disabling a BIOS "DRAM RGB" lock. Consult the OpenRGB wiki for your board.

### Motherboard headers are missing

- The controller may be a Super I/O device rather than SMBus; `i2c-nct6793` may help.
- ASUS boards sometimes need the `acpi_enforce_resources=lax` kernel parameter. This is a host bootloader change and is outside AuraSync's control.
- Only the ARGB header controller appears; individual strips are not separate devices.

### GPU is missing

- Many GPUs expose lighting over USB HID, not SMBus.
- Check `lsusb` and whether OpenRGB supports the exact model.
- Laptop GPUs and some OEM cards have no addressable lighting controller.

### USB devices are missing

- Confirm the device is connected and powered.
- Check `lsusb` on the host.
- Check the OpenRGB supported-devices list.
- Inspect the OpenRGB container log for HID visibility warnings.
- Ensure no other vendor RGB service on the host is holding the device.

### OpenRGB container exits repeatedly

Check logs from umbrelOS Docker or:

```bash
sudo docker ps --filter name=aura-sync_openrgb
sudo docker logs --tail 100 aura-sync_openrgb_1
```

The entrypoint logs the visible `/dev` nodes. An OpenRGB crash is a real failure; missing device nodes are warnings.

### OpenRGB logs "udev rules are not installed"

This warning is expected inside the container: the image does not run udev, and OpenRGB runs as root with device-cgroup rules instead. It is informational unless a specific USB device still fails to appear.

### `i2cdetect` shows nothing

- The SMBus driver may not match the chipset.
- Some kernels hide SMBus behind `i2c-i801` even on AMD-branded systems; check `lspci`.
- Virtual machines generally do not expose the host SMBus. AuraSync must run on the physical umbrelOS host, not inside a VM without PCI passthrough.

### Webhooks work but lights do not change

- Confirm a mapping exists for the target zone.
- Check **Mappings → Test**; this bypasses the webhook path.
- Confirm the OpenRGB connection pill is green.
- Some devices need to be switched to Direct mode; AuraSync does this once per connection automatically.
- If a webhook targets `managed` and no mapping exists, AuraSync falls back to all zones for that overlay.

### Storage path rejected

Paths are resolved inside the host root, read-only. Use a path that exists on the host, such as `/`, `/mnt/data`, or a mounted external drive. The dashboard suggests visible mounts; typed paths are checked with `statvfs` before saving.

## Uninstall / rollback

Removing the app removes its containers and app data. Host modules you loaded manually remain loaded until reboot; remove `/etc/modules-load.d/aurasync.conf` if you want to stop loading them automatically:

```bash
sudo rm /etc/modules-load.d/aurasync.conf
```

Modules already loaded can be unloaded only if nothing is using them; usually a reboot is simpler.
