#!/bin/bash
set -Eeuo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"

# device paths for ubuntu install partition and efi partition
LIVE_INSTALL_MNT_PATH="/target"
INSTALL_DEV=""
EFI_DEV=""
# mount paths
INSTALL_MNT_PATH="/mnt/install"
EFI_MNT_PATH="$INSTALL_MNT_PATH/boot/efi"
# GRUB paths
GRUB_DEFAULT_PATH="$INSTALL_MNT_PATH/etc/default/grub"
GRUB_CFG_PATH="$INSTALL_MNT_PATH/boot/grub/grub.cfg"
GRUB_DEFAULT_TEMPLATE_PATH="./config/grub.template"
# rEFInd paths
REFIND_PATH="$EFI_MNT_PATH/EFI/refind"
REFIND_CFG_PATH="$REFIND_PATH/refind.conf"
REFIND_CFG_TEMPLATE_PATH="./config/refind.conf.template"
REFIND_LINUX_CFG_PATH="$INSTALL_MNT_PATH/boot/refind_linux.conf"
REFIND_LINUX_CFG_TEMPLATE_PATH="./config/refind_linux.conf.template"

GRUB_CHANGED=0
REFIND_CFG_CHANGED=0
REFIND_LINUX_CFG_CREATED=0


cleanup() {
    echo "[ INFO ]  Cleaning up..."
    # unmount partitions
    if mountpoint -q "$INSTALL_MNT_PATH"; then
        echo "[ INFO ] Recursively unmounting $INSTALL_MNT_PATH..."
        sudo umount -R "$INSTALL_MNT_PATH"
    fi
    echo "[  OK  ]  Cleanup complete"
}

restore() {
    echo "[ INFO ]  Restoring any modified files..."
    # restore /etc/default/grub and /boot/grub/grub.cfg if changes were attempted
    if [[ "$GRUB_CHANGED" == "1" ]]; then
        echo "[ INFO ]  Restoring \"$GRUB_DEFAULT_PATH\" and \"$GRUB_CFG_PATH\"..."
        sudo mv "$GRUB_DEFAULT_PATH.bak" "$GRUB_DEFAULT_PATH"
        sudo mv "$GRUB_CFG_PATH.bak" "$GRUB_CFG_PATH"
        echo "[  OK  ]  Restored \"$GRUB_DEFAULT_PATH\" and \"$GRUB_CFG_PATH\""
    fi
    # restore /boot/efi/refind/themes/raccoon/refind.conf if changes were attempted
    if [[ "$REFIND_CFG_CHANGED" == "1" ]]; then
        echo "[ INFO ]  Restoring \"$REFIND_CFG_PATH\"..."
        sudo mv "$REFIND_CFG_PATH.bak" "$REFIND_CFG_PATH"
        echo "[  OK  ]  Restored \"$REFIND_CFG_PATH\""
    fi
    # remove generated /boot/linux_refind.conf if it exists
    if [[ "$REFIND_LINUX_CFG_CREATED" == "1" ]]; then
        echo "[ INFO ]  Removing \"$REFIND_LINUX_CFG_PATH\"..."
        sudo rm -f "$REFIND_LINUX_CFG_PATH"
        echo "[  OK  ]  Removed \"$REFIND_LINUX_CFG_PATH\""
    fi
    echo "[  OK  ]  Restore done"
}

on_exit() {
    local code=$?
    trap - ERR EXIT
    set +e
    if (( code != 0 )); then
        restore
    fi
    cleanup
    exit "$code"
}
trap 'echo "[ FAIL ]  Error $? on line $LINENO: $BASH_COMMAND" >&2' ERR
trap on_exit EXIT


find_volumes() {
    # use devices given on the command line, otherwise ask where the installer mounted them
    INSTALL_DEV="${1:-$(findmnt -no SOURCE "$LIVE_INSTALL_MNT_PATH" || true)}"
    EFI_DEV="${2:-$(findmnt -no SOURCE "$LIVE_INSTALL_MNT_PATH/boot/efi" || true)}"
    if [[ -z "$INSTALL_DEV" || -z "$EFI_DEV" ]]; then
        echo "[ FAIL ]  Could not find the new install at $LIVE_INSTALL_MNT_PATH"
        echo "[ INFO ]  Re-run with: $0 <ubuntu partition> <efi partition>"
        exit 1
    fi
    echo "[ INFO ]  Ubuntu install device: $INSTALL_DEV"
    echo "[ INFO ]  EFI device: $EFI_DEV"
    lsblk -o NAME,SIZE,FSTYPE,UUID "$INSTALL_DEV" "$EFI_DEV"
    read -rp "          Continue with these partitions? Type 'yes': " answer
    [[ "$answer" == "yes" ]] || exit 1
}

mount_volumes() {
    # mount ubuntu install volume
    if [[ ! -d "$INSTALL_MNT_PATH" ]]; then
        sudo mkdir -p "$INSTALL_MNT_PATH"
    fi
    sudo mount "$INSTALL_DEV" "$INSTALL_MNT_PATH"
    echo "[  OK  ]  $INSTALL_DEV mounted to $INSTALL_MNT_PATH"
    
    # mount efi volume
    if [[ ! -d "$EFI_MNT_PATH" ]]; then
        sudo mkdir -p "$EFI_MNT_PATH"
    fi
    sudo mount "$EFI_DEV" "$EFI_MNT_PATH"
    echo "[  OK  ]  $EFI_DEV mounted to $EFI_MNT_PATH"
    
    # get volume and partition UUIDs
    INSTALL_FS_UUID="$(lsblk -no UUID $INSTALL_DEV)"
    INSTALL_PART_UUID="$(lsblk -no PARTUUID $INSTALL_DEV)"
    EFI_PART_UUID="$(lsblk -no PARTUUID $EFI_DEV)"
    echo "[ INFO ]  $INSTALL_DEV filesystem UUID: $INSTALL_FS_UUID"
    echo "[ INFO ]  $INSTALL_DEV partition UUID: $INSTALL_PART_UUID"
    echo "[ INFO ]  $EFI_DEV partition UUID: $EFI_PART_UUID"
    if [[ -z "$INSTALL_FS_UUID" || -z "$INSTALL_PART_UUID" || -z "$EFI_PART_UUID" ]]; then
        if [[ -z "$INSTALL_FS_UUID" ]]; then
            echo "[ FAIL ]  Could not read $INSTALL_DEV filesystem UUID"
        fi
        if [[ -z "$INSTALL_PART_UUID" ]]; then
            echo "[ FAIL ]  Could not read $INSTALL_DEV partition UUID"
        fi
        if [[ -z "$EFI_PART_UUID" ]]; then 
            echo "[ FAIL ]  Could not read $EFI_DEV partition UUID"
        fi
        exit 1
    fi
}

# 24.04 with kernel 6.8 and 26.04 with kernel 7.0 are the only versions I have tested
validate_versions() {
    echo "[ INFO ]  Validating Ubuntu and kernel versions..."
    # get installed kernel and ubuntu versions
    UBUNTU_VER="$(. "$INSTALL_MNT_PATH/etc/os-release"; echo $VERSION_ID)"
    KERNEL_VER=$(sudo readlink "$INSTALL_MNT_PATH/boot/vmlinuz" | sed 's/.*vmlinuz-//')
    KERNEL_MINOR="$(echo $KERNEL_VER | sed -E 's/([0-9]+\.[0-9]+).*/\1/')"
    
    if [[ "$UBUNTU_VER" != "24.04" && "$UBUNTU_VER" != "26.04" ]]; then
        echo "[ FAIL ]  Untested Ubuntu version $UBUNTU_VER installed. Cleaning up and exiting post install"
        exit 1
    elif [[ "$UBUNTU_VER" == "24.04" && "$KERNEL_MINOR" != "6.8" ]]; then
        echo "[ FAIL ]  Untested Ubuntu 24.04 kernel version $KERNEL_VER installed. Cleaning up and exiting post install"
        exit 1
    elif [[ "$UBUNTU_VER" == "26.04" && "$KERNEL_MINOR" != "7.0" ]]; then
        echo "[ FAIL ]  Untested Ubuntu 26.04 kernel version $KERNEL_VER installed. Cleaning up and exiting post install"
        exit 1
    fi
    echo "[  OK  ]  Installed Ubuntu version: $UBUNTU_VER"
    echo "[  OK  ]  Installed kernel version: $KERNEL_VER"
}

get_preboot_uuid() {
    # read the macOS Preboot UUID from the current refind.conf, keeping its exact case
    PREBOOT_UUID="$(sudo sed -nE 's/^[[:space:]]*loader[[:space:]]+"?[\\/]([0-9A-Fa-f-]{36})[\\/]System[\\/].*boot\.efi.*/\1/p' "$REFIND_CFG_PATH" | sort -u)"
    if [[ ! "$PREBOOT_UUID" =~ ^[0-9A-Fa-f]{8}(-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}$ ]]; then
        echo "[ FAIL ]  Expected exactly one macOS Preboot UUID in $REFIND_CFG_PATH, found: \"${PREBOOT_UUID:-none}\""
        exit 1
    fi
    echo "[  OK  ]  macOS Preboot UUID: $PREBOOT_UUID"
}

update_grub() {
    echo "[ INFO ]  Updating \"$GRUB_DEFAULT_PATH\" and generating new \"$GRUB_CFG_PATH\"..."
    # create GRUB boot options based on Ubuntu version
    GRUB_LINUX_DEFAULT_OPTIONS="radeon.si_support=1 amdgpu.si_support=0"
    GRUB_LINUX_OPTIONS="intel_iommu=off"
    if [[ "$UBUNTU_VER" == "26.04" ]]; then
        GRUB_LINUX_OPTIONS+=" libata.force=max_sec=2560"
    fi
    echo "[ INFO ]  Setting $GRUB_DEFAULT_PATH::LINUX_DEFAULT_OPTIONS=\"$GRUB_LINUX_DEFAULT_OPTIONS\""
    echo "[ INFO ]  Setting $GRUB_DEFAULT_PATH::LINUX_OPTIONS=\"$GRUB_LINUX_OPTIONS\""

    # backup original default grub and grub.cfg
    sudo cp "$GRUB_DEFAULT_PATH" "$GRUB_DEFAULT_PATH.bak"
    echo "[ INFO ]  $GRUB_DEFAULT_PATH back up at $GRUB_DEFAULT_PATH.bak"
    sudo cp "$GRUB_CFG_PATH" "$GRUB_CFG_PATH.bak"
    echo "[ INFO ]  $GRUB_CFG_PATH back up at $GRUB_CFG_PATH.bak"
    # copy template to default grub
    GRUB_CHANGED=1
    sudo cp "$GRUB_DEFAULT_TEMPLATE_PATH" "$GRUB_DEFAULT_PATH"
    echo "[ INFO ]  $GRUB_DEFAULT_TEMPLATE_PATH copied to $GRUB_DEFAULT_PATH"
    # fill template in with paths, UUIDs and boot options
    sudo sed -i \
        -e "s/\$GRUB_LINUX_DEFAULT_OPTIONS/$GRUB_LINUX_DEFAULT_OPTIONS/" \
        -e "s/\$GRUB_LINUX_OPTIONS/$GRUB_LINUX_OPTIONS/" \
        "$GRUB_DEFAULT_PATH"
    echo "[  OK  ]  \"$GRUB_DEFAULT_PATH\" updated"

    echo "[ INFO ]  Generating \"$GRUB_CFG_PATH\" from \"$GRUB_DEFAULT_PATH\"..."
    # use chroot to run update-grub
    for d in dev proc sys run; do sudo mount --bind /$d "$INSTALL_MNT_PATH/$d"; done
    sudo chroot "$INSTALL_MNT_PATH" update-grub
    lock_kernel
    for d in run sys proc dev; do sudo umount "$INSTALL_MNT_PATH/$d"; done

    if [[ "$(sudo grep -c "$GRUB_LINUX_OPTIONS" "$GRUB_CFG_PATH")" == "0" ]]; then
        echo "[ FAIL ]  update-grub failed to generate new configuration. Cleaning up and exiting post install."
        exit 1
    fi
    echo "[  OK  ]  New \"$GRUB_CFG_PATH\" generated"
}

lock_kernel() {
    local -a pkgs
    mapfile -t pkgs < <(
        sudo chroot "$INSTALL_MNT_PATH" dpkg-query -W \
            -f='${db:Status-Abbrev} ${Package}\n' 'linux-*hwe*' 2>/dev/null |
        awk '$1 == "ii" && $2 !~ /[0-9]+\.[0-9]+\.[0-9]+/ {print $2}' || true
    )
    if (( ${#pkgs[@]} )); then
        sudo chroot "$INSTALL_MNT_PATH" apt-mark hold "${pkgs[@]}"
    fi
}

setup_refind() {
    # update /boot/efi/EFI/refind/themes/raccoon/refind.conf
    sudo cp "$REFIND_CFG_PATH" "$REFIND_CFG_PATH.bak"
    REFIND_CFG_CHANGED=1
    sudo cp "$REFIND_CFG_TEMPLATE_PATH" "$REFIND_CFG_PATH"
    sudo sed -i \
        -e "s|\$REFIND_PATH|$REFIND_PATH|g" \
        -e "s/\$UBUNTU_VER/$UBUNTU_VER/g" \
        -e "s/\$INSTALL_FS_UUID/$INSTALL_FS_UUID/g" \
        -e "s/\$INSTALL_PART_UUID/$INSTALL_PART_UUID/g" \
        -e "s/\$GRUB_LINUX_OPTIONS/$GRUB_LINUX_OPTIONS/g" \
        -e "s/\$GRUB_LINUX_DEFAULT_OPTIONS/$GRUB_LINUX_DEFAULT_OPTIONS/g" \
        -e "s/\$EFI_PART_UUID/$EFI_PART_UUID/g" \
        -e "s/\$PREBOOT_UUID/$PREBOOT_UUID/g" \
        "$REFIND_CFG_PATH"
    # generate /boot/refind_linux.conf for rEFInd direct booting
    REFIND_LINUX_CFG_CREATED=1
    sudo cp "$REFIND_LINUX_CFG_TEMPLATE_PATH" "$REFIND_LINUX_CFG_PATH"
    sudo sed -i \
        -e "s/\$INSTALL_FS_UUID/$INSTALL_FS_UUID/g" \
        -e "s/\$GRUB_LINUX_OPTIONS/$GRUB_LINUX_OPTIONS/g" \
        -e "s/\$GRUB_LINUX_DEFAULT_OPTIONS/$GRUB_LINUX_DEFAULT_OPTIONS/g" \
        "$REFIND_LINUX_CFG_PATH"
    if sudo grep -nE '\$[A-Z_]+_(UUID|VER|OPTIONS)' "$REFIND_CFG_PATH" "$REFIND_LINUX_CFG_PATH"; then
        echo "[ FAIL ]  Unfilled placeholders in the rEFInd config"
        exit 1
    fi
}

check_boot_order() {
    # only a warning: a problem here must not undo the finished setup
    local prev_efi_order new_efi_order
    prev_efi_order="$(grep '^BootOrder' efi-before.txt || true)"
    new_efi_order="$(sudo efibootmgr | grep '^BootOrder' || true)"
    if [[ -z "$prev_efi_order" || -z "$new_efi_order" ]]; then
        echo "[ WARN ]  Could not compare the EFI boot order. Check it with: sudo efibootmgr -v"
    elif [[ "$new_efi_order" != "$prev_efi_order" ]]; then
        echo "[ WARN ]  EFI boot order has changed:"
        echo "          Before install: $prev_efi_order"
        echo "          After install:  $new_efi_order"
        echo "          To put it back: sudo efibootmgr -o ${prev_efi_order#BootOrder: }"
    else
        echo "[  OK  ]  EFI boot order is unchanged"
    fi
}


find_volumes "$@"
mount_volumes
validate_versions
get_preboot_uuid
update_grub
setup_refind
check_boot_order

exit 0
