> **Warning:** These scripts are not 100% complete. You may have to edit the scripts or manually do some steps. I was able to successfully install Ubuntu using only these scripts but that was specific to my computer. The pre and post install scripts are the most important scripts and they work exactly as intended. The OSX script is really just a rEFInd installer with the configuration tailored towards this OSX Ubuntu dual boot setup.

Note: All the README files were AI generated and contain some inaccuracies.
    All code was handwritten by me, though AI was sourced in solving some of the problems encountered.

# macOS + Ubuntu on a MacBook Pro 11,5

Scripts and notes for running macOS Monterey and Ubuntu 26.04 side by side on a Mid-2015 15" MacBook Pro (MacBookPro11,5), with rEFInd as the boot manager.

Setup has three stages:

1. [macOS Recovery](#stage-1-install-refind-from-macos-recovery): install rEFInd.
2. [Live USB](#stage-2-install-ubuntu-from-the-live-usb): install Ubuntu and configure its boot options.
3. [Installed Ubuntu](#stage-3-finish-the-setup-in-ubuntu): kernel track, Wi-Fi, GPU, fans, video and brightness.

> **Warning:** These scripts change boot configuration on a disk that also holds macOS. Back up both systems and `EFI/refind` to another drive first.

## Hardware problems and workarounds

| Problem | Workaround |
|---|---|
| Kernel 7.0 sends the Apple SSD writes that are too large, causing errors and a read-only filesystem | `max_sectors_kb=1280` in the live session, `libata.force=max_sec=2560` on installed 26.04 |
| `amdgpu` crashes at boot on the Radeon R9 M370X (GCN 1.0) | `radeon.si_support=1 amdgpu.si_support=0` |
| DMAR faults from the AMD GPU cause white screens | `intel_iommu=off` |
| The firmware hides the Intel GPU from anything except macOS | `spoof_osx_version` in `refind.conf` |
| The AMD GPU stays powered while unused | `dgpu-poweroff.service` |
| The Broadcom `wl` driver breaks Wi-Fi | Use the built-in `brcmfmac` driver. Never install `bcmwl-kernel-source` or `broadcom-sta-dkms` |
| The light sensor changes the restored display brightness | Mask `iio-sensor-proxy` |

**Never boot 26.04 without `libata.force=max_sec=2560`.** It protects the filesystem from the SSD problem.

## Disk layout

| Partition | Contents |
|---|---|
| `sda1` | EFI: rEFInd, GRUB and Apple files. **Never format this** |
| `sda2` | macOS Monterey (APFS) |
| `sda3` | Ubuntu 26.04 (ext4) |

## Files

```
osx/
├── osx-install-refind.sh             # run in macOS Recovery
└── refind/refind-0.14.2/             # rEFInd, ext4 driver, theme, macOS-only refind.conf

live-usb/
├── pre-install.sh                    # run first, in the live session
├── post-install.sh                   # started by pre-install.sh, or run by hand
├── efi-before.txt                    # generated: EFI boot entries before the install
└── config/
    ├── grub.template                 # becomes /etc/default/grub
    ├── refind.conf.template          # becomes EFI/refind/refind.conf
    └── refind_linux.conf.template    # becomes /boot/refind_linux.conf

ubuntu/
├── dgpu-poweroff.sh                  # turns the AMD GPU off when it is idle
├── dgpu-poweroff.service             # runs the script above at boot
└── dgpu-run                          # runs one app on the AMD GPU
```

`efi-before.txt` is specific to each install, so keep it out of version control.

---

## Stage 1: Install rEFInd from macOS Recovery

Before starting, check that `refind/refind-0.14.2` contains `refind_x64.efi`, `refind.conf`, `drivers_x64/ext4_x64.efi`, and the icons, banner and font used by **both** `refind.conf` files. The Ubuntu stage doesn't copy theme files.

1. Start up holding **Command + R** and open Terminal from the Utilities menu.

2. Find the internal disk numbers. They can differ from the ones in normal macOS:

   ```bash
   diskutil list internal
   ```

   You need the `EFI` partition, the `Preboot` volume and the macOS system volume, usually named `Macintosh HD` (not the one ending in `- Data`).

3. Run the script with those three, in that order:

   ```bash
   cd "/Volumes/<USB name>/<folder>/osx"
   bash ./osx-install-refind.sh <efi> <preboot> <macos>
   # example: bash ./osx-install-refind.sh disk0s1 disk1s2 disk1s5
   ```

4. Wait for "rEFInd installed and blessed", then restart and check that macOS starts from rEFInd.

The script:

- finds the Preboot folder that matches the macOS volume group, keeping its exact case
- replaces an existing rEFInd, keeping the old copy as `refind.bak-<date>`
- puts the old copy back if blessing fails

Don't use `bless --info` to check the result. rEFInd's author warns that it can corrupt data on some disks.

---

## Stage 2: Install Ubuntu from the live USB

`post-install.sh` only accepts these versions:

| Ubuntu | Kernel |
|---|---|
| 24.04 | 6.8 |
| 26.04 | 7.0 |

### Before the install

1. Check that `refind.conf` has exactly one macOS entry with a real UUID. `post-install.sh` reads it from there:

   ```bash
   sudo grep -nE '^[[:space:]]*loader.*boot\.efi' /boot/efi/EFI/refind/refind.conf
   ```

2. Check that the template doesn't hide any menu entries. This should print nothing, or only `disabled no`:

   ```bash
   grep -nE '^[[:space:]]*disabled' config/refind.conf.template
   ```

3. Delete any old `efi-before.txt`. An existing one is kept, not overwritten.

4. If a second Ubuntu should stay bootable from rEFInd, add `internal` to `scanfor` in `refind.conf.template`.

### Install

1. Start the live USB **from rEFInd's menu**. If the Intel GPU is already set as the default, starting it from the Option key menu can give a black screen.

2. Confirm that the internal SSD is `sda`, because `pre-install.sh` assumes it:

   ```bash
   lsblk -o NAME,SIZE,FSTYPE,UUID,MODEL
   ```

3. Connect to Wi-Fi if you want the installer updated, close the installer if it opened by itself, and run this from `live-usb` **without** `sudo`:

   ```bash
   ./pre-install.sh
   ```

4. In the installer:
   - Choose manual partitioning.
   - Format **only** the Ubuntu partition.
   - Use `sda1` as the EFI partition, and **do not format it**.
   - Leave the proprietary drivers box **unchecked**.
   - At the end, choose **Continue Testing** and return to the terminal.

5. Type `yes` to start `post-install.sh`. Check the partitions it shows before confirming.

6. If it warns that the boot order changed, run the `efibootmgr -o` command it prints.

7. Restart, and test Ubuntu, GRUB and macOS from rEFInd.

If `post-install.sh` can't find the new install, pass the partitions yourself:

```bash
./post-install.sh <ubuntu partition> <efi partition>
# example: ./post-install.sh /dev/sda3 /dev/sda1
```

### What the scripts do

**`pre-install.sh`** limits the SSD write size, saves the EFI boot entries, tries to update the installer, turns networking off, opens the installer and then offers to run `post-install.sh`.

**`post-install.sh`** finds and mounts the new install, checks its versions, writes the GRUB and rEFInd configuration, holds the HWE kernel packages and compares the EFI boot order. If a step fails, it restores the GRUB and rEFInd files it changed. A kernel hold that was already set is not undone.

### Template placeholders

| Placeholder | Value |
|---|---|
| `$UBUNTU_VER` | Installed Ubuntu version |
| `$INSTALL_FS_UUID` | Ubuntu **filesystem** UUID, used in `root=UUID=` |
| `$INSTALL_PART_UUID` | Ubuntu **partition** UUID, used in rEFInd's `volume` |
| `$EFI_PART_UUID` | EFI partition UUID |
| `$PREBOOT_UUID` | macOS Preboot folder name (case-sensitive) |
| `$GRUB_LINUX_OPTIONS` | Kernel options for every boot, including recovery |
| `$GRUB_LINUX_DEFAULT_OPTIONS` | Kernel options for normal boots |

The kernel options are set in `update_grub()` in `post-install.sh`. rEFInd only uses `refind_linux.conf` for kernels it finds by scanning, so it has no effect unless `scanfor` includes `internal`.

---

## Stage 3: Finish the setup in Ubuntu

### Move to the standard kernel track

The hold set by `post-install.sh` also blocks kernel security updates. Install the standard kernel package:

```bash
sudo apt update && sudo apt install linux-generic
apt-mark showhold
```

Restart and check `uname -r`. Then release and remove the held packages. On 26.04 these were:

```bash
sudo apt-mark unhold linux-headers-generic-hwe-26.04 linux-image-generic-hwe-26.04
sudo apt remove linux-headers-generic-hwe-26.04 linux-image-generic-hwe-26.04
```

Read apt's removal list before confirming. It must not include `linux-generic` or the running kernel.

### Add the Wi-Fi settings file

The Broadcom BCM43602 works better with a settings file that Ubuntu doesn't include. This setup uses [MikeRatcliffe's version](https://gist.github.com/MikeRatcliffe/9614c16a8ea09731a9d5e91685bd8c80).

1. Note this Mac's own Wi-Fi address **before** installing the file:

   ```bash
   ip -br link | grep wl
   ethtool -P <wifi interface>
   ```

2. Download the file as `brcmfmac43602-pcie.txt`, and set its `macaddr=` line to that address.

3. Install it and restart:

   ```bash
   sudo install -m 644 brcmfmac43602-pcie.txt /lib/firmware/brcm/
   sudo update-initramfs -u
   ```

4. Check that the right driver is in use. It should be `brcmfmac`:

   ```bash
   lspci -k -s 04:00.0 | grep driver
   ```

Don't commit a copy that contains your real `macaddr`. A few `brcmfmac ... error -2` lines will remain in the log and are harmless.

### Use the Intel GPU for the display

[gpu-switch](https://github.com/0xbb/gpu-switch) stores the choice in the Mac's NVRAM, so it survives a reinstall but not an NVRAM reset:

```bash
sudo gpu-switch -i
```

Restart, then check that `IGD` has the `+`:

```bash
sudo cat /sys/kernel/debug/vgaswitcheroo/switch
```

Don't use `apple_gmux.force_igd=y`, and don't write `IGD` to the switch file on a running system. Both gave a black screen on this Mac.

### Turn the AMD GPU off at boot

From the `ubuntu` folder:

```bash
sudo install -m 755 dgpu-poweroff.sh /usr/local/sbin/
sudo install -m 644 dgpu-poweroff.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable dgpu-poweroff.service
```

The service runs after `gpu-manager` and before the login screen. It leaves the GPU on if the display isn't on the Intel GPU, the drivers aren't ready, or a program is using the AMD GPU. After a restart, `DIS` should show `Off`:

```bash
journalctl -b -u dgpu-poweroff.service
sudo cat /sys/kernel/debug/vgaswitcheroo/switch
```

To skip it for one boot, add `dgpu_poweroff=off` to the kernel options in rEFInd (highlight Ubuntu and press **F2** twice).

While the AMD GPU is off:

- GNOME's "Launch using Discrete Graphics Card" can't use it.
- External monitors may not be detected.

To run one app on it, use `dgpu-run`. It turns the GPU on, then off again when the app closes:

```bash
install -D -m 755 dgpu-run ~/.local/scripts/dgpu-run
~/.local/scripts/dgpu-run glxinfo -B
```

`glxinfo` comes from the `mesa-utils` package. The renderer line should include `verde`.

Run only one app at a time this way. The AMD GPU supports OpenGL here, but not Vulkan. Automatic power management (`DynPwr`/`DynOff`) isn't available, because the `radeon` driver doesn't support it on Macs.

### Set up fan control

`mbpfan` controls the fans based on temperature:

```bash
sudo apt install mbpfan
sudo nano /etc/mbpfan.conf
```

Settings for this model:

```ini
[general]
min_fan1_speed = 2160
max_fan1_speed = 6156
min_fan2_speed = 2000
max_fan2_speed = 5700
low_temp = 60           # below this, fans run at minimum speed
high_temp = 70          # above this, fan speed gradually increases
max_temp = 84           # above this, fans run at maximum speed
polling_interval = 5    # seconds between checks
```

Temperatures are in °C. The fan limits come from the Mac itself:

```bash
grep . /sys/devices/platform/applesmc.768/fan*_{min,max}
```

Apply the settings and check that the service is running:

```bash
sudo systemctl enable mbpfan
sudo systemctl restart mbpfan
systemctl status mbpfan
```

### Enable hardware video decoding

```bash
sudo apt install i965-va-driver vainfo
ls -l /dev/dri/by-path/ | grep 00:02.0-render
vainfo --display drm --device /dev/dri/renderD129
```

Use the device shown by the second command. The `iHD` driver fails first, which is expected. This helps with H.264, but not VP9, AV1 or HEVC.

### Keep brightness across restarts

```bash
gsettings set org.gnome.settings-daemon.plugins.power ambient-enabled false
sudo systemctl mask --now iio-sensor-proxy.service
```

Run the first command as your normal user. This turns automatic brightness off. Without it, the login screen follows the light sensor and overrides the restored level.

### Optional: stop Bluetooth power-saving errors

Only needed if Bluetooth drops out, or if `usb 1-8: Failed to suspend device, error -110` bothers you:

```bash
echo 'options btusb enable_autosuspend=0' | sudo tee /etc/modprobe.d/btusb.conf
```

### Remove the backups

Once Ubuntu, GRUB and macOS all start from rEFInd, delete:

- `/etc/default/grub.bak`
- `/boot/grub/grub.cfg.bak`
- `/boot/efi/EFI/refind/refind.conf.bak`
- any `refind.bak-*`, `refind.failed-*` or `refind.new-*` folder in `/boot/efi/EFI`

---

## Health check

```bash
uname -r
cat /proc/cmdline
cat /sys/block/sda/queue/max_sectors_kb
findmnt -no OPTIONS /
sudo cat /sys/kernel/debug/vgaswitcheroo/switch
systemctl --failed
systemctl is-active mbpfan
sudo journalctl -k -b | grep -iE 'host bus|ata[0-9.]+: (exception|failed)|I/O error|EXT4-fs (error|warning)|DMAR.*fault|lockup'
```

| Check | Expected |
|---|---|
| Kernel | 7.0 |
| Boot options | `intel_iommu=off libata.force=max_sec=2560 radeon.si_support=1 amdgpu.si_support=0` |
| `max_sectors_kb` | 1280 or lower |
| Root filesystem | Starts with `rw` |
| GPU switch | `IGD:+:Pwr` and `DIS: :Off` |
| Failed services | None |
| `mbpfan` | `active` |
| Last command | No output |

These log messages are harmless on this setup:

- `brcmfmac ... failed with error -2` (optional Wi-Fi files)
- `Failed to open gpu '/dev/dri/card1'` and Vulkan errors for `renderD128` (the AMD GPU is off)

---

## Troubleshooting

**The Mac starts Ubuntu, GRUB or macOS directly instead of rEFInd**

GRUB or macOS updates can cause this. From Ubuntu, put rEFInd first, keeping the other entries after it:

```bash
sudo efibootmgr -v
sudo efibootmgr -o XXXX,YYYY
```

If that doesn't work, bless rEFInd again from Terminal in macOS Recovery. Check with `diskutil list internal` that `disk0s1` is the EFI partition:

```bash
diskutil mount disk0s1
bless --mount /Volumes/EFI --setBoot --file /Volumes/EFI/EFI/refind/refind_x64.efi --shortform
```

**rEFInd doesn't work at all**

Hold **Option** at startup to choose macOS.

**macOS shows "Not Found" or crashes when started from rEFInd**

The Preboot UUID in `refind.conf` is wrong, or its case is. In Recovery, compare the volume group with the folder names on Preboot, and use the folder name exactly as shown:

```bash
diskutil info <macos volume> | grep "Volume Group"
diskutil mount <preboot volume>
diskutil info <preboot volume> | grep "Mount Point"
ls <mount point>
```

**Black screen in Ubuntu or the live USB**

Make sure it was started from rEFInd, which makes the Intel GPU visible. If nothing displays, reset the NVRAM by holding **Command + Option + P + R** at startup. This also clears the Intel GPU setting and the rEFInd bless, so both need to be set again.

**`post-install.sh`: "Expected exactly one macOS Preboot UUID"**

The current `refind.conf` has no usable macOS entry, or has two different ones. Fix it and run the script again.

**`post-install.sh`: "Unfilled placeholders in the rEFInd config"**

A template uses a placeholder that the script doesn't fill in. The lines above the message show which one.

**`post-install.sh`: "Untested Ubuntu ... kernel version"**

The install media is probably a newer point release, or the installer was online.

**No network in the live session**

`pre-install.sh` turns it off. Turn it back on with:

```bash
nmcli networking on
```

## Before upgrading

Stay on Ubuntu 26.04's standard kernel track. Before moving to an HWE kernel or a newer Ubuntu release, check whether the SSD write problem and the `amdgpu` crash have been fixed, and have a current backup.
