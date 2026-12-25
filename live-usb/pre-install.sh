#!/bin/bash
set -Eeuo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"


# Needed to prevent drive from going read-only due to 
# overloading drive with too many sectors.
MAX_SECTORS_KB=1280

echo "[ INFO ]  checking /sys/block/sda/queue/max_sectors_kb...";
max_sec=$(cat /sys/block/sda/queue/max_sectors_kb);
echo "          "
if [[ max_sec -ne MAX_SECTORS_KB ]]; then
    echo "[ WARN ]  max_sectors_kb=$max_sec";
    echo "          setting max_sectors_kb=$MAX_SECTORS_KB..."
    echo $MAX_SECTORS_KB | sudo tee /sys/block/sda/queue/max_sectors_kb > /dev/null
    max_sec=$(cat /sys/block/sda/queue/max_sectors_kb);
    if [[ $max_sec -ne MAX_SECTORS_KB ]]; then
        echo "[ FAIL ]  failed to set max_sectors_kb=$MAX_SECTORS_KB"
        echo "[ STOP ]  continuing installation will result in SSD errors and a corrupted partition"
        exit 1
    else
        echo "[  OK  ]  successfully set max_sectors_kb=$max_sec"
    fi
else
    echo "[  OK  ]  max_sectors_kb=$max_sec. no action required"
fi

if [[ ! -s efi-before.txt ]]; then
    sudo efibootmgr -v | tee efi-before.txt
else
    echo "[ INFO ]  Keeping the boot order already saved in efi-before.txt"
fi

snap list ubuntu-desktop-bootstrap          # current version and channel
if ! sudo snap refresh ubuntu-desktop-bootstrap; then
    echo "[ WARN ]  Installer update failed. Continuing with the version on the USB"
fi
snap list ubuntu-desktop-bootstrap   

echo "[ INFO ]  Turning off networking to avoid updates during install..."
nmcli networking off
echo "[  OK  ]  Networking is off."

echo "[ INFO ]  Proceed with installation"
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
./post-install.sh "$@"
