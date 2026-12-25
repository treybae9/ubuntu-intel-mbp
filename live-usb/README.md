# Live USB install scripts: MacBook Pro 11,5

Scripts for installing Ubuntu from a live USB on a Mid-2015 15" MacBook Pro (MacBookPro11,5) alongside macOS, with rEFInd as the boot manager.

They work around problems specific to this machine:

| Problem | Workaround |
|---|---|
| Kernel 7.0 sends the Apple SSD writes that are too large, causing errors and a read-only filesystem | `max_sectors_kb=1280` in the live session, `libata.force=max_sec=2560` on the installed 26.04 |
| `amdgpu` crashes on the Radeon R9 M370X (GCN 1.0) | `radeon.si_support=1 amdgpu.si_support=0` |
| DMAR faults from the AMD GPU cause white screens | `intel_iommu=off` |
| A kernel update can move the install to an untested version | HWE kernel packages are held |

> **Warning:** These scripts change boot configuration on a disk that also holds macOS. Back up first, and read [Before you start](#before-you-start).

## Supported versions

`post-install.sh` stops if it finds anything else.

| Ubuntu | Kernel |
|---|---|
| 24.04 | 6.8 |
| 26.04 | 7.0 |

## Files

```
live-usb/
├── pre-install.sh                    # run first, in the live session
├── post-install.sh                   # started by pre-install.sh, or run by hand
├── efi-before.txt                    # generated: EFI boot entries before the install
└── config/
    ├── grub.template                 # becomes /etc/default/grub
    ├── refind.conf.template          # becomes EFI/refind/refind.conf
    └── refind_linux.conf.template    # becomes /boot/refind_linux.conf
```

## Requirements

- rEFInd already installed in `EFI/refind` on the EFI partition, with its ext4 driver and the icons, banner and font named in `refind.conf.template`. The scripts don't install these.
- A working macOS entry in the current `refind.conf`. The macOS Preboot UUID is read from it.
- The internal SSD is `/dev/sda` in the live session. `pre-install.sh` assumes this.

## Before you start

1. Back up `EFI/refind` and any files you need to another drive.

2. Check that the current `refind.conf` has exactly one macOS Preboot UUID:

   ```bash
   sudo grep -nE '^[[:space:]]*loader.*boot\.efi' /boot/efi/EFI/refind/refind.conf
   ```

3. Check that the template doesn't hide any menu entries. This should print nothing, or only `disabled no`:

   ```bash
   grep -nE '^[[:space:]]*disabled' config/refind.conf.template
   ```

4. If another Ubuntu should stay bootable from rEFInd, add `internal` to `scanfor` in `refind.conf.template`. The template only lists the new install, GRUB and macOS.

5. Delete any old `efi-before.txt`. An existing one is kept, not overwritten.

## Usage

### 1. Prepare and install

Boot the live USB and choose to try Ubuntu. Confirm that the internal SSD is `sda`:

```bash
lsblk -o NAME,SIZE,FSTYPE,UUID,MODEL
```

Connect to Wi-Fi if you want the installer to be updated, and close the installer if it opened by itself. Then, from the `live-usb` folder:

```bash
./pre-install.sh
```

Don't run it with `sudo`. It asks for elevated rights where it needs them.

In the installer:

- Choose manual partitioning.
- Format **only** the partition meant for Ubuntu.
- Use the existing EFI partition, and **do not format it**. It holds rEFInd.
- Leave the proprietary drivers box **unchecked**. It installs the Broadcom `wl` driver, which breaks Wi-Fi on this Mac.
- At the end, choose **Continue Testing** and return to the terminal.

### 2. Configure the new install

Type `yes` when `pre-install.sh` asks whether the installation finished. It then starts `post-install.sh`, which shows the partitions it found and asks again before changing anything.

To run it separately:

```bash
./post-install.sh
```

If it can't find the new install at `/target`, pass the partitions yourself:

```bash
./post-install.sh <ubuntu partition> <efi partition>
# example: ./post-install.sh /dev/sda4 /dev/sda1
```

### 3. Check the boot order

The installer can move Ubuntu ahead of rEFInd. If the script warns that the boot order changed, run the `efibootmgr -o` command it prints before rebooting.

### 4. Reboot and test

Test Ubuntu, GRUB and macOS from the rEFInd menu before deleting any backups or partitions.

## What the scripts do

**`pre-install.sh`**

1. Limits `max_sectors_kb` to 1280 on `sda`, and stops if that fails.
2. Saves the EFI boot entries to `efi-before.txt`.
3. Tries to update the installer, and continues with the USB version if it can't.
4. Turns networking off, so no updates are pulled in during the install.
5. Opens the installer, then offers to run `post-install.sh`.

**`post-install.sh`**

1. Finds the new Ubuntu and EFI partitions, and asks for confirmation.
2. Mounts them at `/mnt/install` and reads their UUIDs.
3. Checks the Ubuntu and kernel versions.
4. Reads the macOS Preboot UUID from the current `refind.conf`.
5. Writes `/etc/default/grub` and runs `update-grub` in the new install.
6. Holds the installed HWE kernel packages.
7. Writes `refind.conf` and `/boot/refind_linux.conf`.
8. Compares the EFI boot order with `efi-before.txt`.
9. Unmounts everything.

If a step fails, it restores the GRUB and rEFInd files it changed. A kernel hold that was already set is not undone.

## After the first boot

### Move to the standard kernel track

The hold also blocks kernel security updates. Once online, install the standard kernel package and list what is held:

```bash
sudo apt update && sudo apt install linux-generic
apt-mark showhold
```

Reboot and check `uname -r`. Then release and remove the HWE packages that were listed, checking apt's removal list before confirming:

```bash
sudo apt-mark unhold <packages>
sudo apt remove <packages>
```

### Remove the backups

Successful runs leave these behind. Delete them once everything boots correctly:

- `/etc/default/grub.bak`
- `/boot/grub/grub.cfg.bak`
- `/boot/efi/EFI/refind/refind.conf.bak`

Each run of `post-install.sh` overwrites them, so after a second run they no longer hold the original files.

## Template placeholders

| Placeholder | Value |
|---|---|
| `$UBUNTU_VER` | Installed Ubuntu version |
| `$INSTALL_FS_UUID` | Ubuntu **filesystem** UUID, used in `root=UUID=` |
| `$INSTALL_PART_UUID` | Ubuntu **partition** UUID, used in rEFInd's `volume` |
| `$EFI_PART_UUID` | EFI partition UUID |
| `$PREBOOT_UUID` | macOS Preboot folder name (case-sensitive) |
| `$GRUB_LINUX_OPTIONS` | Kernel options for every boot, including recovery |
| `$GRUB_LINUX_DEFAULT_OPTIONS` | Kernel options for normal boots |

The kernel options are set in `update_grub()` in `post-install.sh`.

rEFInd only uses `refind_linux.conf` for kernels it finds by scanning, so it has no effect unless `scanfor` includes `internal`.

## Troubleshooting

**The Mac boots straight to Ubuntu or GRUB instead of rEFInd**

Restore the boot order from Linux, using the order saved in `efi-before.txt`:

```bash
sudo efibootmgr -v
sudo efibootmgr -o XXXX,YYYY
```

If that doesn't work, start up holding Command + R and bless rEFInd again from Terminal. Check with `diskutil list` that `disk0s1` is the EFI partition:

```bash
diskutil mount disk0s1
bless --mount /Volumes/EFI --setBoot --file /Volumes/EFI/EFI/refind/refind_x64.efi --shortform
```

**rEFInd doesn't work at all**

Hold Option at startup to choose macOS from Apple's boot menu.

**"Expected exactly one macOS Preboot UUID"**

The current `refind.conf` has no usable macOS entry, or has two different ones. Fix the entry, or restore `refind.conf` from your backup, and run the script again. Keep the exact case of the UUID.

**"Unfilled placeholders in the rEFInd config"**

A template uses a placeholder the script doesn't fill in. The lines printed above the message show which one.

**"Untested Ubuntu ... kernel version"**

The installed kernel isn't one of the supported versions, often because the install media is a newer point release or the installer was online.

**No network after leaving the installer**

`pre-install.sh` turns networking off for the live session. Turn it back on with:

```bash
nmcli networking on
```
