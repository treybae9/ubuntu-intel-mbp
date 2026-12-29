#!/bin/bash
set -Eeuo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"

# Needed to prevent drive from going read-only due to 
# overloading drive with too many sectors.
MAX_SECTORS_KB=1280

set_max_sec() {
    echo "[ INFO ]  Checking /sys/block/sda/queue/max_sectors_kb...";
    max_sec=$(cat /sys/block/sda/queue/max_sectors_kb);
    echo "          "
    if [[ max_sec -ne MAX_SECTORS_KB ]]; then
        echo "[ WARN ]  max_sectors_kb=$max_sec";
        echo "          Setting max_sectors_kb=$MAX_SECTORS_KB..."
        echo $MAX_SECTORS_KB | sudo tee /sys/block/sda/queue/max_sectors_kb > /dev/null
        max_sec=$(cat /sys/block/sda/queue/max_sectors_kb);
        if [[ $max_sec -ne MAX_SECTORS_KB ]]; then
            echo "[ FAIL ]  Failed to set max_sectors_kb=$MAX_SECTORS_KB"
            echo "[ STOP ]  Continuing installation will result in SSD errors and a corrupted partition"
            exit 1
        else
            echo "[  OK  ]  Successfully set max_sectors_kb=$max_sec"
        fi
    else
        echo "[  OK  ]  max_sectors_kb=$max_sec"
    fi
}

get_efi_boot_order() {
    if [[ ! -s efi-before.txt ]]; then
        echo "[ INFO ]  Saving current boot order to efi-before.txt"
        sudo efibootmgr -v | sudo tee efi-before.txt >/dev/null
    else
        echo "[ INFO ]  Keeping the boot order already saved in efi-before.txt"
    fi
}

update_installer() {
    echo "[ INFO ]  Updating Ubuntu installer..."
    if ! sudo snap refresh ubuntu-desktop-bootstrap; then
        echo "[ WARN ]  Installer update failed. Continuing with the version on the USB"
    else
        echo "[  OK  ]  Ubuntu installer updated"
    fi
}

disable_network() {
    echo "[ INFO ]  Disabling networking to ensure no updates are installed..."
    nmcli networking off
    echo "[  OK  ]  Networking is disabled"
}

install_ubuntu() {
    echo
    echo "[  OK  ]  Install preparation complete"
    echo "          Opening installer..."
    printf "\n\n"
    echo "[ INFO ]  After installation completes, select 'Continue Testing' and return to this terminal"
    sleep 5
    read -rp "          Press Enter to open the installer (Ctrl+C to stop) "
    printf "\n\n\n"
    if ! /snap/bin/ubuntu-desktop-bootstrap --try-or-install; then
        echo "[ WARN ]  The installer closed with an error code. Check that the install finished"
    fi
    printf "\n\n\n"
    read -rp "          Did the installation finish successfully? Type 'yes' to run post-install: " answer
    if [[ "$answer" != "yes" ]]; then
        echo "[ STOP ]  Skipping post-install. Run ./post-install.sh once the install has finished"
        exit 1
    fi
}

set_max_sec
get_efi_boot_order
update_installer
disable_network
install_ubuntu
# run post-install with script args
./post-install.sh "$@"
