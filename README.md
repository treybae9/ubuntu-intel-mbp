# macOS + Ubuntu on a MacBook Pro 11,5

> [!WARNING]
> **Use these scripts at your own risk.** The entire suite has worked on my MacBook Pro 11,5, but that does not mean it will work on your setup.
>
> The scripts change boot files, firmware settings and kernel packages on a disk that also holds macOS. A mistake or a hardware difference could leave a system unable to start, or cost you data. **Back up anything you don't want to lose to another drive before you begin**, including macOS, any existing Linux install and the `EFI/refind` folder.

Scripts and notes for running macOS Monterey and Ubuntu 26.04 side by side on a Mid-2015 15" MacBook Pro (MacBookPro11,5), with rEFInd as the boot manager.

Setup has three stages:

1. [macOS Recovery](#stage-1-install-refind-from-macos-recovery): install rEFInd.
2. [Live USB](#stage-2-install-ubuntu-from-the-live-usb): install Ubuntu and configure its boot options.
3. [Installed Ubuntu](#stage-3-finish-the-setup-in-ubuntu): run `ubuntu-setup.sh` for the kernel, Wi-Fi, GPU, fans, video and brightness.

## Hardware problems and workarounds

| Problem | Workaround |
|---|---|
| Kernel 7.0 sends the Apple SSD writes that are too large, causing errors and a read-only filesystem | `max_sectors_kb=1280` in the live session, `libata.force=max_sec=2560` on installed 26.04 |
| `amdgpu` crashes at boot on the Radeon R9 M370X (GCN 1.0) | `radeon.si_support=1 amdgpu.si_support=0` |
| DMAR faults from the AMD GPU cause white screens | `intel_iommu=off` |
| The firmware hides the Intel GPU from anything except macOS | `spoof_osx_version` in `refind.conf` |
| Starting macOS switches the Mac back to the AMD GPU | Run step 6 of `ubuntu-setup.sh` again |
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
├── osx-setup.sh                     # run in macOS Recovery
└── refind/refind-0.14.2/            # rEFInd, ext4 driver, theme, macOS-only refind.conf

live-usb/
├── live-usb-setup.sh                # run first, in the live session
├── post-install.sh                  # started by live-usb-setup.sh, or run by hand
├── efi-before.txt                   # generated: EFI boot entries before the install
└── config/
    ├── grub.template                # becomes /etc/default/grub
    ├── refind.conf.template         # becomes EFI/refind/refind.conf
    └── refind_linux.conf.template   # becomes /boot/refind_linux.conf

ubuntu/
├── ubuntu-setup.sh                  # runs all the Ubuntu steps, and resumes after restarts
├── .setup.step                      # generated: progress of ubuntu-setup.sh
└── dgpu/
    ├── dgpu-poweroff.sh             # turns the AMD GPU off when it is idle
    ├── dgpu-poweroff.service        # runs the script above at boot
    └── dgpu-run.sh                  # runs one app on the AMD GPU
```

`efi-before.txt` and `.setup.step` are specific to each install, so keep them out of version control.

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
   bash ./osx-setup.sh <efi> <preboot> <macos>
   # example: bash ./osx-setup.sh disk0s1 disk1s2 disk1s5
   ```

4. Wait for "refind_x64.efi blessed" and "Intel GPU set as the default GPU", then restart. Check that rEFInd appears.

5. Go straight on to the live USB. Starting macOS first [switches the Mac back to the AMD GPU](#display-on-the-intel-gpu). If you do start macOS, or the GPU step gave a warning, use safe graphics for the live USB.

The script:

- finds the Preboot folder that matches the macOS volume group, keeping its exact case
- replaces an existing rEFInd, keeping the old copy as `refind.bak-<date>`
- puts the old copy back if blessing fails
- sets the Intel GPU as the default. If only this step fails, the rEFInd install is kept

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

### Add the boot options to the live USB

The live USB needs the same workarounds as the installed system. They only last for one boot, so add them each time you start it.

1. Choose the live USB from rEFInd's menu.
2. In the USB's GRUB menu, highlight **Try or Install Ubuntu** and press **e**.
3. Find the line that starts with `linux`. Add these options before the `---`, or at the end of the line if there isn't one:

   | Version | Options |
   |---|---|
   | 26.04 | `intel_iommu=off libata.force=max_sec=2560 radeon.si_support=1 amdgpu.si_support=0` |
   | 24.04 | `intel_iommu=off radeon.si_support=1 amdgpu.si_support=0` |

4. Press **Ctrl + X** or **F10** to start.
5. In the live session, check that the options are there:

   ```bash
   cat /proc/cmdline
   ```

While the Intel GPU is the default, 24.04 should start normally from rEFInd without safe graphics. `osx-setup.sh` sets this, but starting macOS or resetting the NVRAM undoes it. 26.04 needs the options or safe graphics either way.

#### Alternative: safe graphics

If you'd rather not type the options, or the screen still stays black or white, choose **Ubuntu (safe graphics)** in the USB's GRUB menu instead. This has worked on this Mac with both 24.04 and 26.04. The display may be slower or use a lower resolution, which is fine for installing.

Safe graphics doesn't limit SSD writes. On 26.04, do one of these:

- Highlight **Ubuntu (safe graphics)**, press **e**, and add `libata.force=max_sec=2560` to the `linux` line.
- Or run `live-usb-setup.sh` before opening the installer, and before mounting or changing anything on the internal SSD.

Whichever way you start it, still run `live-usb-setup.sh` as described below. It confirms the SSD limit before the installer writes anything.

### Install

1. Start the live USB **from rEFInd's menu** with the [boot options above](#add-the-boot-options-to-the-live-usb), or with safe graphics. If the Intel GPU is already set as the default, starting it from the Option key menu can give a black screen.

2. Confirm that the internal SSD is `sda`, because `live-usb-setup.sh` assumes it:

   ```bash
   lsblk -o NAME,SIZE,FSTYPE,UUID,MODEL
   ```

3. Connect to Wi-Fi if you want the installer updated, close the installer if it opened by itself, and run this from `live-usb` **without** `sudo`:

   ```bash
   ./live-usb-setup.sh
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

**`live-usb-setup.sh`** limits the SSD write size, saves the EFI boot entries, tries to update the installer, turns networking off, opens the installer and then offers to run `post-install.sh`.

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

Start Ubuntu **from rEFInd**, connect to the internet, and run this from the `ubuntu` folder **without** `sudo`:

```bash
./ubuntu-setup.sh
```

Press **Enter** to run every remaining step in order. The script asks before each restart. Afterwards, run it again and press **Enter** to carry on where it stopped. A fresh install takes about five restarts.

You can also type a step's number to run just that step, including one that is already done. Progress is saved in `.setup.step`; delete that file to start over. If a step fails, the script stops and tries that step again next time.

| # | Step | What it does | Restart |
|---|---|---|---|
| 0 | `lock_kernel` | Installs `linux-generic`, then removes the HWE kernel packages | Yes |
| 1 | `do_full_upgrade` | Upgrades all packages | Yes |
| 2 | `do_snap_updates` | Updates snap apps | Yes |
| 3 | `install_mbpfan` | Installs fan control | |
| 4 | `config_mbpfan` | Sets the fan speeds and temperatures | |
| 5 | `install_gpu_switch` | Installs [gpu-switch](https://github.com/0xbb/gpu-switch) | |
| 6 | `use_intel_gpu` | Moves the display to the Intel GPU | If it wasn't already |
| 7 | `config_gpu_switch` | Installs the AMD GPU service and `dgpu-run.sh` | |
| 8 | `config_sys_brightness` | Turns off automatic brightness | |
| 9 | `config_brcm_wifi` | Installs the Wi-Fi settings file | Yes |
| 10 | `install_intel_hw_decode` | Installs hardware video decoding | |

When it finishes, run the [health check](#health-check).

The rest of this section explains the steps that need some background.

### Kernel

`post-install.sh` puts the HWE kernel packages on hold so they can't bring in an untested kernel. That also blocks security updates, so `lock_kernel` moves to the standard kernel track. It stays on the tested series and still gets security updates.

Read apt's list before confirming the removal. It must not include `linux-generic` or the running kernel. If you decline, the packages stay on hold and the step runs again next time.

### Display on the Intel GPU

The choice is stored in the Mac's NVRAM. `osx-setup.sh` sets it from Recovery, so step 6 often only confirms it.

**Starting macOS always switches it back to the AMD GPU**, and so does an NVRAM reset. Ubuntu then uses the AMD GPU for the display, and `dgpu-poweroff.service` leaves that GPU on. After using macOS, start Ubuntu from rEFInd and run step 6 again, or:

```bash
sudo gpu-switch -i
sudo reboot
```

To check which GPU is in use, look for the `+`. It should be on the `IGD` line:

```bash
sudo cat /sys/kernel/debug/vgaswitcheroo/switch
```

If the script says that both GPUs are not visible, Ubuntu wasn't started from rEFInd.

Don't use `apple_gmux.force_igd=y`, and don't write `IGD` to `/sys/kernel/debug/vgaswitcheroo/switch` on a running system. Both gave a black screen on this Mac.

### AMD GPU

`dgpu-poweroff.service` turns the AMD GPU off at each boot, after `gpu-manager` and before the login screen. It leaves the GPU on if the display isn't on the Intel GPU, the drivers aren't ready, or a program is using it. To see what it did:

```bash
journalctl -b -u dgpu-poweroff.service
```

To skip it for one boot, add `dgpu_poweroff=off` to the kernel options in rEFInd (highlight Ubuntu and press **F2** twice).

While the AMD GPU is off:

- GNOME's "Launch using Discrete Graphics Card" can't use it.
- External monitors may not be detected.

To run one app on it, use `dgpu-run.sh`. It turns the GPU on, then off again when the app closes:

```bash
dgpu-run.sh glxinfo -B
```

`glxinfo` comes from the `mesa-utils` package. The renderer line should include `verde`. Log out and back in after step 7 if the command isn't found.

Run only one app at a time this way. The AMD GPU supports OpenGL here, but not Vulkan. Automatic power management (`DynPwr`/`DynOff`) isn't available, because the `radeon` driver doesn't support it on Macs.

### Fans

`config_mbpfan` reads the fan speed limits from the Mac and sets these values in `/etc/mbpfan.conf`:

| Setting | Value | Meaning |
|---|---|---|
| `min_fan1_speed`, `max_fan1_speed` | 2160, 6156 | Limits for fan 1 (RPM) |
| `min_fan2_speed`, `max_fan2_speed` | 2000, 5700 | Limits for fan 2 (RPM) |
| `low_temp` | 60 °C | Below this, fans run at minimum speed |
| `high_temp` | 70 °C | Above this, fan speed gradually increases |
| `max_temp` | 84 °C | Above this, fans run at maximum speed |
| `polling_interval` | 5 | Seconds between checks |

To use other temperatures, change them in `config_mbpfan` or edit `/etc/mbpfan.conf` and restart the service. Running step 4 again overwrites edits made by hand.

### Wi-Fi

The Broadcom BCM43602 works better with a settings file that Ubuntu doesn't include. `config_brcm_wifi` downloads [MikeRatcliffe's version](https://gist.github.com/MikeRatcliffe/9614c16a8ea09731a9d5e91685bd8c80), fills in this Mac's own Wi-Fi address and installs it.

The copy in `~/.local/brcm` contains that address, so don't publish it. A few `brcmfmac ... error -2` lines will remain in the log and are harmless.

### Brightness

This turns automatic brightness off. Without it, the login screen follows the light sensor and overrides the level restored at startup. To undo it:

```bash
sudo systemctl unmask iio-sensor-proxy.service
gsettings set org.gnome.settings-daemon.plugins.power ambient-enabled true
```

### Video decoding

`vainfo` should list profiles that include `VAProfileH264`. The `iHD` driver fails first, which is expected. This helps with H.264, but not VP9, AV1 or HEVC.

### Optional: stop Bluetooth power-saving errors

`ubuntu-setup.sh` doesn't do this. It's only needed if Bluetooth drops out, or if `usb 1-8: Failed to suspend device, error -110` bothers you:

```bash
echo 'options btusb enable_autosuspend=0' | sudo tee /etc/modprobe.d/btusb.conf
```

### Remove the backups

`ubuntu-setup.sh` doesn't do this yet. Once Ubuntu, GRUB and macOS all start from rEFInd, delete:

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

Make sure it was started from rEFInd, which makes the Intel GPU visible. For the live USB, also check the [boot options](#add-the-boot-options-to-the-live-usb) or use safe graphics. If nothing displays, reset the NVRAM by holding **Command + Option + P + R** at startup. This also clears the Intel GPU setting and the rEFInd bless, so both need to be set again.

**`post-install.sh`: "Expected exactly one macOS Preboot UUID"**

The current `refind.conf` has no usable macOS entry, or has two different ones. Fix it and run the script again.

**`post-install.sh`: "Unfilled placeholders in the rEFInd config"**

A template uses a placeholder that the script doesn't fill in. The lines above the message show which one.

**`post-install.sh`: "Untested Ubuntu ... kernel version"**

The install media is probably a newer point release, or the installer was online.

**No network in the live session**

`live-usb-setup.sh` turns it off. Turn it back on with:

```bash
nmcli networking on
```

## Before upgrading

Stay on Ubuntu 26.04's standard kernel track. Before moving to an HWE kernel or a newer Ubuntu release, check whether the SSD write problem and the `amdgpu` crash have been fixed, and have a current backup.
